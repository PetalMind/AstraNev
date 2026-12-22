#!/usr/bin/env python3
"""Optional self-hosted TomTom Traffic proxy. Python standard library only.
The key stays on this machine; the iOS app sends requests without any credential.
Run behind an HTTPS reverse proxy. Coordinates and addresses are never logged.
"""
import http.server
import ipaddress
import json
import os
import re
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

UPSTREAM = "https://api.tomtom.com"
KEY = os.environ.get("TOMTOM_API_KEY", "").strip()
RATE_LIMIT = int(os.environ.get("TOMTOM_PROXY_RATE_LIMIT", "600"))
DAILY_LIMIT = int(os.environ.get("TOMTOM_PROXY_DAILY_LIMIT", "20000"))
TRUSTED_PROXIES = [ipaddress.ip_network(item.strip()) for item in
                   os.environ.get("TOMTOM_PROXY_TRUSTED_PROXIES", "").split(",") if item.strip()]
MAX_BYTES = 5_000_000
CACHE_BYTES = 64_000_000

NUMBER = r"-?\d{1,3}(?:\.\d{1,20})?"
TILE = r"/maps/orbis/traffic/(?:flow|incidents)/raster/tile/\d{1,2}/\d{1,8}/\d{1,8}"
# Only the requests which the app really makes; this is not an open relay.
ROUTES = [
    (re.compile(r"/traffic/services/4/flowSegmentData/absolute/16/json"), 30, "query",
     {"point": NUMBER + "," + NUMBER, "unit": "kmph"}),
    (re.compile(r"/maps/orbis/traffic/incidents/details"), 60, "header",
     {"apiVersion": "2", "bbox": ",".join([NUMBER] * 4), "timeValidity": "present"}),
    (re.compile(TILE), 60, "query",
     {"apiVersion": "2", "style": "light|dark", "tileSize": "256"}),
]
FORWARDED_HEADERS = ("Accept", "Accept-Language", "Attributes", "TomTom-Api-Version")

LOCK = threading.Lock()
RATE = {}
CACHE = {}
DAY = [0, 0]


def client_address(peer, forwarded, trusted):
    """Address to count requests by. X-Forwarded-For matters only behind a trusted
    proxy, read from the right: entries further left are supplied by the caller."""
    def is_trusted(value):
        try:
            address = ipaddress.ip_address(value)
        except ValueError:
            return False
        return any(address in network for network in trusted)

    if not is_trusted(peer):
        return peer
    for value in reversed([item.strip() for item in forwarded.split(",") if item.strip()]):
        if is_trusted(value):
            continue
        try:
            return str(ipaddress.ip_address(value))
        except ValueError:
            return peer
    return peer


def match(target):
    """Returns (path, query, lifetime, credential) of an allowed request, else None."""
    parsed = urllib.parse.urlsplit(target)
    try:
        pairs = urllib.parse.parse_qsl(parsed.query, keep_blank_values=True, strict_parsing=True)
    except ValueError:
        return None
    query = dict(pairs)
    if len(query) != len(pairs):
        return None
    for path, lifetime, credential, parameters in ROUTES:
        if not path.fullmatch(parsed.path):
            continue
        if set(query) != set(parameters) or not all(
                re.fullmatch(parameters[name], value) for name, value in query.items()):
            return None
        return parsed.path, sorted(query.items()), lifetime, credential
    return None


def allowed(address):
    now = time.monotonic()
    with LOCK:
        for item in [item for item, visits in RATE.items() if now - visits[-1] >= 60]:
            del RATE[item]
        visits = [visit for visit in RATE.get(address, []) if now - visit < 60]
        if len(visits) >= RATE_LIMIT or (address not in RATE and len(RATE) >= 10_000):
            return False
        RATE[address] = visits + [now]
    return True


def within_daily_limit():
    today = int(time.time() // 86_400)
    with LOCK:
        if DAY[0] != today:
            DAY[:] = [today, 0]
        if DAY[1] >= DAILY_LIMIT:
            return False
        DAY[1] += 1
    return True


def cached(key):
    with LOCK:
        item = CACHE.get(key)
        return item[1:] if item and item[0] > time.monotonic() else None


def remember(key, lifetime, content_type, data):
    now = time.monotonic()
    with LOCK:
        for old in [old for old, item in CACHE.items() if item[0] <= now]:
            del CACHE[old]
        if sum(len(item[2]) for item in CACHE.values()) + len(data) > CACHE_BYTES:
            CACHE.clear()
        CACHE[key] = (now + lifetime, content_type, data)


class Handler(http.server.BaseHTTPRequestHandler):
    server_version = "TrafficProxy/1"

    def setup(self):
        super().setup()
        self.connection.settimeout(20)

    def log_message(self, *_args):
        pass

    def answer(self, status, content_type, data, retry=None):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        if retry:
            self.send_header("Retry-After", retry)
        self.end_headers()
        self.wfile.write(data)

    def fail(self, status, message, retry=None):
        data = json.dumps({"error": message}, ensure_ascii=False).encode("utf-8")
        self.answer(status, "application/json; charset=utf-8", data, retry)

    def do_GET(self):
        request = match(self.path)
        if request is None:
            return self.fail(404, "Nie znaleziono zasobu.")
        forwarded = ",".join(self.headers.get_all("X-Forwarded-For") or [])
        if not allowed(client_address(self.client_address[0], forwarded, TRUSTED_PROXIES)):
            return self.fail(429, "Odczekaj przed kolejnym zapytaniem.", "60")
        path, query, lifetime, credential = request
        headers = {name: self.headers[name][:1_000] for name in FORWARDED_HEADERS if self.headers[name]}
        key = (path, tuple(query), tuple(sorted(headers.items())))
        hit = cached(key)
        if hit:
            return self.answer(200, *hit)
        if not within_daily_limit():
            return self.fail(429, "Dzienny limit zapytań został wykorzystany.", "3600")
        if credential == "header":
            headers["TomTom-Api-Key"] = KEY
        else:
            query = query + [("key", KEY)]
        url = UPSTREAM + path + "?" + urllib.parse.urlencode(query, safe=",")
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=12) as response:
                data = response.read(MAX_BYTES + 1)
                content_type = response.headers.get("Content-Type", "application/octet-stream")
        except urllib.error.HTTPError as error:
            # The upstream body may repeat the URL together with the key.
            with error:
                status = error.code if error.code in (400, 404, 429, 503) else 502
                retry = error.headers.get("Retry-After") if status in (429, 503) else None
            return self.fail(status, "Usługa ruchu odrzuciła zapytanie.", retry)
        except (OSError, ValueError):
            return self.fail(502, "Usługa ruchu jest chwilowo niedostępna.")
        if len(data) > MAX_BYTES:
            return self.fail(502, "Odpowiedź usługi ruchu jest za duża.")
        remember(key, lifetime, content_type, data)
        self.answer(200, content_type, data)


class ProxyServer(http.server.ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, request, client_address):
        # No addresses, coordinates or URLs in diagnostic logs.
        pass


def main():
    if not KEY:
        sys.exit("Ustaw zmienną TOMTOM_API_KEY.")
    host = os.environ.get("TOMTOM_PROXY_BIND", "127.0.0.1")
    ProxyServer((host, int(os.environ.get("TOMTOM_PROXY_PORT", "8788"))), Handler).serve_forever()


if __name__ == "__main__":
    main()
