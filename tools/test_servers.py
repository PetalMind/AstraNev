"""Critical checks of the optional servers: the key never leaks, the relay stays closed
and nobody can bypass a request limit with a forged header."""
import http.server
import importlib.util
import ipaddress
import pathlib
import threading
import unittest
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).parent


def load(name, folder):
    spec = importlib.util.spec_from_file_location(name, ROOT / folder / "server.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


reports, proxy = load("reports", "road-reports"), load("proxy", "tomtom-proxy")
FLOW = "/traffic/services/4/flowSegmentData/absolute/16/json?point=52.1,21.0&unit=kmph"
INCIDENTS = "/maps/orbis/traffic/incidents/details?apiVersion=2&bbox=20.9,52.0,21.1,52.2&timeValidity=present"
TILE = "/maps/orbis/traffic/flow/raster/tile/12/2280/1348?apiVersion=2&style=dark&tileSize=256"


class ClientAddress(unittest.TestCase):
    def test_forwarded_header_counts_only_from_the_configured_proxy(self):
        trusted = [ipaddress.ip_network("127.0.0.0/8")]
        for module in (reports, proxy):
            address = module.client_address
            self.assertEqual(address("203.0.113.5", "198.51.100.1", trusted), "203.0.113.5")
            self.assertEqual(address("127.0.0.1", "198.51.100.1", []), "127.0.0.1")
            self.assertEqual(address("127.0.0.1", "1.2.3.4, 198.51.100.1", trusted), "198.51.100.1")
            self.assertEqual(address("127.0.0.1", "198.51.100.1, 127.0.0.2", trusted), "198.51.100.1")
            self.assertEqual(address("127.0.0.1", "smiecie", trusted), "127.0.0.1")
            self.assertEqual(address("127.0.0.1", "", trusted), "127.0.0.1")


class Proxy(unittest.TestCase):
    def setUp(self):
        seen = self.seen = []

        class Upstream(http.server.BaseHTTPRequestHandler):
            def log_message(self, *_args):
                pass

            def do_GET(self):
                seen.append((self.path, self.headers))
                refused = "point=1.0" in self.path
                body = self.path.encode() if refused else b"{}"
                self.send_response(403 if refused else 200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        self.upstream = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Upstream)
        self.server = proxy.ProxyServer(("127.0.0.1", 0), proxy.Handler)
        for server in (self.upstream, self.server):
            threading.Thread(target=server.serve_forever, daemon=True).start()
        proxy.UPSTREAM = f"http://127.0.0.1:{self.upstream.server_port}"
        proxy.KEY, proxy.RATE_LIMIT, proxy.DAILY_LIMIT = "tajny", 600, 20_000
        proxy.RATE.clear(), proxy.CACHE.clear()
        self.opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        urllib.request.install_opener(self.opener)

    def tearDown(self):
        for server in (self.upstream, self.server):
            server.shutdown()
            server.server_close()

    def get(self, path, **headers):
        request = urllib.request.Request(f"http://127.0.0.1:{self.server.server_port}{path}", headers=headers)
        try:
            with self.opener.open(request) as response:
                return response.status, response.read()
        except urllib.error.HTTPError as error:
            with error:
                return error.code, error.read()

    def test_key_is_added_on_the_server_and_answers_are_cached(self):
        for path in (FLOW, INCIDENTS, TILE):
            self.assertEqual(self.get(path)[0], 200)
            self.assertEqual(self.get(path)[0], 200)
        self.assertEqual(len(self.seen), 3)
        self.assertIn("key=tajny", self.seen[0][0])
        self.assertEqual(self.seen[1][1]["TomTom-Api-Key"], "tajny")
        self.assertNotIn("tajny", self.seen[1][0])
        self.assertIn("key=tajny", self.seen[2][0])

    def test_other_requests_are_not_relayed(self):
        for path in ("/", "/search/2/search/kawa.json?limit=1", FLOW + "&key=obcy", FLOW + "&point=1,1",
                     FLOW.replace("kmph", "mph"), TILE.replace("/12/", "/../"), INCIDENTS.replace("=2&", "=1&")):
            self.assertEqual(self.get(path)[0], 404, path)
        self.assertEqual(self.seen, [])

    def test_upstream_error_does_not_reveal_the_key(self):
        status, body = self.get(FLOW.replace("52.1,", "1.0,"))
        self.assertEqual(status, 502)
        self.assertNotIn(b"tajny", body)

    def test_limits_stop_requests(self):
        proxy.RATE_LIMIT = 2
        self.assertEqual([self.get(FLOW)[0] for _ in range(3)], [200, 200, 429])
        proxy.RATE.clear(), proxy.CACHE.clear()
        proxy.DAILY_LIMIT = 0
        self.assertEqual(self.get(FLOW)[0], 429)


if __name__ == "__main__":
    unittest.main()
