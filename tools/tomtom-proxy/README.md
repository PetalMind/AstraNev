# Pośrednik TomTom dla aplikacji iOS

Klucz wbudowany w aplikację można odczytać z jej pakietu i wykorzystać poza nią. Ten opcjonalny serwer trzyma klucz u operatora: aplikacja wysyła zapytania bez klucza, a serwer dopisuje go przed przekazaniem do TomTom. Kod nie został nigdzie wdrożony. Wymaga tylko Pythona 3.

```sh
TOMTOM_API_KEY=… python3 tools/tomtom-proxy/server.py
```

Serwer nasłuchuje domyślnie na `127.0.0.1:8788`. Aplikacja przyjmuje wyłącznie HTTPS, więc przed nim musi stać własne reverse proxy z certyfikatem. W `Config/Secrets.local.xcconfig` pozostaw pusty `TOMTOM_API_KEY` i ustaw adres:

```
TOMTOM_API_KEY =
TOMTOM_PROXY_URL = https:/$()/ruch.example.org
```

Po ustawieniu poprawnego adresu aplikacja nie używa klucza, nawet jeśli jest wpisany. Sam klucz trafiłby jednak do pakietu, dlatego trzeba go usunąć z konfiguracji. Klucz z wcześniej wydanych wersji należy wymienić w panelu TomTom dopiero wtedy, gdy użytkownicy zaktualizują aplikację: starsze wersje stracą dane o ruchu.

| Zmienna | Domyślnie | Znaczenie |
|---|---|---|
| `TOMTOM_API_KEY` | brak, wymagana | Klucz TomTom |
| `TOMTOM_PROXY_BIND`, `TOMTOM_PROXY_PORT` | `127.0.0.1`, `8788` | Adres nasłuchu |
| `TOMTOM_PROXY_TRUSTED_PROXIES` | puste | Adresy lub zakresy CIDR własnego reverse proxy; tylko od nich czytany jest `X-Forwarded-For` |
| `TOMTOM_PROXY_RATE_LIMIT` | `600` | Zapytania na minutę z jednego adresu |
| `TOMTOM_PROXY_DAILY_LIMIT` | `20000` | Łączna liczba zapytań do TomTom na dobę UTC; licznik zeruje się przy restarcie |

- Dozwolone są tylko cztery rodzaje zapytań używane przez aplikację (przepływ, zdarzenia i dwa rodzaje kafli), z dokładnie określonymi parametrami. Pozostałe dostają 404.
- Identyczne zapytania korzystają z pamięci podręcznej: 30 s dla przepływu, 60 s dla zdarzeń i kafli.
- Serwer nie zapisuje adresów, współrzędnych ani klucza w logach. Reverse proxy trzeba skonfigurować tak samo.
- Adres pośrednika jest jawny i nie wymaga logowania, więc obcy program nadal może wysyłać dozwolone zapytania. Limity ograniczają koszt takiego użycia. Mocniejsza ochrona wymaga np. App Attest.
- Przed publicznym uruchomieniem sprawdź, czy umowa z TomTom pozwala na pośrednika i pamięć podręczną.
