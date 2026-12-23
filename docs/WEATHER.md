# Pogoda na mapie

Źródło: Open-Meteo Forecast API (https://open-meteo.com/en/docs). Dane są prognozą modelową, nie pomiarem ani radarem. Provider jest oddzielony od silnika wizualnego i renderera MapLibre.

Ustawienia: Ustawienia → Mapa → Efekty pogodowe. Domyślnie pogoda jest włączona, z subtelną intensywnością. Można osobno wyłączyć animacje, dopasowanie kolorów, efekty podczas nawigacji oraz prognozę trasy. Wyłączenie pogody zatrzymuje pobieranie; wyłączenie prognozy trasy ogranicza zapytanie do bieżącej lokalizacji.

Bieżąca lokalizacja i maksymalnie 41 punktów wybranej trasy są wysyłane w jednym zapytaniu HTTPS. Punkty leżą co około 15 km; powyżej 600 km odstępy rosną. Odświeżanie następuje co 10 minut, a po błędzie po 1, 2, 4 i 8 minutach, po zmianie trasy, terminu podróży lub obszaru lokalizacji (siatka około 0,05 stopnia), tylko przy aktywnej aplikacji. Zapytania dla poprzedniego kontekstu są anulowane. Po wjeździe w nowy obszar pobierana jest tylko bieżąca pogoda, jeśli prognoza trasy jest aktualna. Błąd pobierania pozostawia ostatnią prognozę tej samej trasy do 30 minut od jej pobrania. Brak lokalizacji, błędy API i brak prognozy nie są przedstawiane jako bezchmurna pogoda.

Prognoza trasy wykorzystuje godzinowe dane w pobliżu szacowanego czasu przejazdu. ETA punktów jest interpolowana według odległości wzdłuż geometrii i pozostałego czasu podróży; nie uwzględnia lokalnych różnic prędkości. Termin wyjazdu/przyjazdu z planera jest uwzględniany. Zakres prognozy wynosi 3 dni; brakujące lub odległe godziny nie są zastępowane aktualną pogodą.

Szerokie, półprzezroczyste pasy wokół odcinków trasy oznaczają pogodę w pobliskim punkcie próbkowania. Granice odcinków są połowami odległości między próbkami, a nie meteorologicznymi granicami opadów. Komunikaty o odległości i czasie używają określeń „około” i „prognoza”. Przy długich trasach próbkowanie jest rzadsze. To nie są oficjalne ostrzeżenia meteorologiczne.

Efekty: ciepły/chłodny ton, deszcz, śnieg, mgła oraz sporadyczny błysk burzy podczas przeglądania mapy. Tint jest umieszczony pod trasą i znacznikami. Cząstki są rysowane na jednej powierzchni Canvas (maksymalnie 72, 24 fps), z łagodniejszym efektem w okolicy pojazdu. Mgła to gradient atmosferyczny, nie fizyczne zamglenie obiektów według odległości. Efekty nie przejmują gestów.

Podczas prowadzenia: deszcz 50%, śnieg 40%, mgła 30%, tint 70% zwykłej intensywności, bez błysków. Ograniczenie ruchu i tryb oszczędzania energii wyłączają cząstki i błyski. Aplikacja nie pobiera pogody w tle. Nieaktualne dane po 30 minutach nie generują efektów ani komunikatów trasy.

## Kompaktowa prezentacja i ikony

Pogoda jest dostępna w istniejącym zestawie przycisków mapy jako przycisk 48 × 48 punktów, zamiast dodatkowego paska pod nagłówkiem. Ikona przedstawia bieżące warunki lub najbliższe prognozowane opady/mgłę na trasie. W drugim przypadku pod ikoną pojawia się przybliżony dystans („~18 km”) albo „Tutaj”. Stuknięcie otwiera mały popover z pełnym komunikatem, aktualizacją i bieżącymi warunkami. VoiceOver odczytuje pełny komunikat niezależnie od skrótu.

Ikony to symbole systemowe SF Symbols, rysowane przez `WeatherIcon`.
