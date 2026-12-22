# Ceny paliw i rozpoznawanie stacji

## Ceny paliw — wyłączone od iOS 1.1.193

Aplikacja nie pokazuje cen paliw i nie łączy się z [paliwomapa.pl](https://paliwomapa.pl).
Stan sprawdzony 22 grudnia 2026:

- Odczyt tabeli cen, z którego korzystała aplikacja, zwraca pustą listę.
- Strona pobiera ceny inną funkcją, z limitem dla niezalogowanych.
- [Regulamin](https://paliwomapa.pl/regulamin.html) obowiązujący od 17 grudnia 2026
  zabrania automatycznych zapytań do interfejsów serwisu i udostępniania pobranych
  danych bez uprzedniej pisemnej zgody.

Przywrócenie cen wymaga zgody właściciela albo innego źródła z licencją. Dawny kod jest
w historii: `029a159` zawiera ceny w szczegółach stacji i formularzu tankowania,
a `bbd78a1` także ceny i sortowanie na liście stacji. Sposób pobierania trzeba wtedy
napisać od nowa.

## Szybkie dodawanie tankowania podczas postoju

W aktywnej aplikacji mapa sprawdza pozycję użytkownika dla wybranego pojazdu
spalinowego lub PHEV, w trybie samochodu. Stacje pochodzą z OpenStreetMap;
przesuwanie mapy nie wpływa na ich rozpoznanie. Pozycja musi mieć wiek do 30 s
oraz dokładność do 30 m. Postój wymaga prędkości do 1,5 m/s i co najmniej 15 s
kolejnych pomiarów przy stacji w promieniu 70 m. Nieznana prędkość może być
zastąpiona przemieszczeniem między świeżymi pomiarami. Ruch wykryty między
pomiarami także blokuje sugestię. Po rozpoznaniu stosujemy promień wyjścia 120 m.

`FuelStationCatalog` dzieli mapę na kwadraty o boku około 11 na 10 km i pobiera stacje
całego kwadratu. Zapytanie powstaje dopiero przy prędkości do 8 m/s lub nieznanej, więc
przejazd autostradą go nie wywołuje. Wynik jest przechowywany w pamięci przez 24 godziny
(do 40 kwadratów). Po błędzie aplikacja czeka 5 minut i używa wcześniej pobranej listy,
jeśli ją ma. Do serwera trafiają tylko granice kwadratu, bez dokładnej pozycji. Ta sama
stacja zapisana w OSM jako punkt i obrys jest pokazywana raz.

Ikonka przy nagłówku mapy otwiera formularz z nazwą i lokalizacją stacji oraz
wybranym pojazdem i paliwem. Kilka pasujących stacji wymaga wyboru użytkownika.
Cenę wpisuje użytkownik. Zapis wymaga potwierdzenia.

Podczas nawigacji wykorzystywany jest świeży GPS nawigacji. Poza nią aplikacja
wykonuje pojedyncze dokładniejsze odczyty co około 60 s, a w pobliżu stacji co
około 20 s. Dodatkowe odczyty ustają w tle i podczas otwarcia formularzy/paneli.
Po zapisie sugestia jest wyciszona do opuszczenia okolicy stacji.

Ukończony przejazd przecinający datę tankowania może zasilić oba okresy paliwowe.
Dzielimy tylko ciągłe, zaakceptowane odcinki śladu GPS według czasu; odcinki
między próbkami dzielimy proporcjonalnie do czasu. Luki, skoki pozycji i przerwane
przejazdy nie są doliczane. Cały przejazd mieszczący się w okresie nadal używa
zapisanego dystansu. Przebieg licznika zachowuje pierwszeństwo.

### Wskazanie stacji na mapie

W szczegółach stacji paliw na mapie przycisk „Dodaj tankowanie” otwiera formularz dla tego konkretnego miejsca. Nazwa, współrzędne i identyfikator stacji pochodzą z wybranego POI, niezależnie od bieżącej pozycji GPS. Bez pojazdu spalinowego lub hybrydowego można dodać go w tym samym oknie, zachowując stację.
