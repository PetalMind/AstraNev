# Otoczenie mapy iOS

Otoczenie zawiera 16 gotowych modeli Kenney CC0: drzewa, dwie ławki, latarnię,
sygnalizator i słupek. Modele są dostępne od z15; podczas nawigacji mają niższe
progi rozmiaru na ekranie, a dalszy plan wykorzystuje uproszczone siatki.
Siatki są dołączone do aplikacji i zastępują tylko zgodne obiekty danych mapy.
[Źródła, sposób dopasowania, podgląd i ograniczenia](ENVIRONMENT_MODELS.md).
Opis własnych brył poniżej dotyczy również ich prezentacji zapasowej.

Mapa ma cztery wizualne poziomy: krajobraz, zabudowa, transport oraz trasa i zdarzenia. Niższe poziomy są spokojniejsze. iOS korzysta z następujących źródeł:

- OpenFreeMap / OpenMapTiles: mapa bazowa, woda, etykiety i POI; budynki i szczegóły kolei także wtedy, gdy Planet v4 nie jest skonfigurowany.
- MapTiler Planet v4: lasy i zieleń, zastępcze budynki 2D i 3D od z15, szczegóły kolei od z17, parkingi i miejsca parkingowe, ścieżki, powierzchnie piesze, drzewa, liniowe bariery, wyposażenie ulic i tematyczne warstwy POI.
- MapTiler Buildings: klasyfikacja budynków, kolory elewacji i dachów, wysokości oraz rzeczywiste punkty wejść.
- Istniejący `DetailedRoadDataProvider`: szczegółowe jezdnie, podział na pasy i strzałki. Źródło otoczenia nie zastępuje tego dostawcy.

Nie dodajemy zapytań Overpass o lasy, budynki, chodniki, parkingi ani inne obiekty otoczenia. MapLibre zarządza pobieraniem i pamięcią podręczną kafli wektorowych.

## Sterowanie gotowością i szczegółowością

Aktualizacje otoczenia, boisk, wyposażenia i POI przechodzą przez wspólną kolejkę `NaviAstraMapStyle` z odstępem co najmniej 350 ms, zwiększanym do 700 ms przy oszczędzaniu energii lub wysokiej temperaturze urządzenia. W tych warunkach budżety modeli wyposażenia i drzew maleją odpowiednio do 96 i 64; pozostałe obiekty zachowują reprezentację uproszczoną. Kolejka odczytuje najnowszy widok i ustawienia także podczas gestu, zamiast przechwytywać je osobno dla każdego renderera. Wstrzymanie lub zamknięcie mapy anuluje oczekujące zadania. W kompilacji Debug kategoria logów `MapDetails` zapisuje czas najdłuższego etapu, najwyżej raz na 10 sekund; nie jest to pomiar FPS.

Od iOS 1.1.200 jeden przebieg kolejki dzieli się na sześć etapów: zastępcze budynki, przejścia, sieć chodników, boiska, wyposażenie i POI. Każdy etap ma osobną kolej na głównym wątku, około jednej klatki po poprzednim. Zmiana w połowie przebiegu uruchamia po nim jeszcze jeden.

Przebieg jest pomijany, gdy widok, ustawienia i dane pozostają bez zmian. Nowe dane zgłasza `MapDetailPolicy.contentChanged()`: wczytany kafel, jezdnie, przejścia, sieć chodników, zastępcze budynki albo inne punkty modeli. Po ostatniej zmianie kolejka pracuje jeszcze 2,5 sekundy, a później najwyżej raz na 10 sekund. Podczas przesuwania mapy pomocnicze obliczenia działają najwyżej 10 razy na sekundę, a znacznik pozycji w każdej klatce.

Od iOS 1.1.212 `MapMotionTracker` mierzy tempo mapy przesuwanej palcem lub bezwładnością, a `MapWorkPacer` koszt każdej pracy na danym urządzeniu. Podczas wolnego ruchu pojedynczy etap, elewacje i pinezki dostają docelowo około 4% czasu wątku ekranu, podczas szybkiego (od 900 pt/s) około 1,5%, z najdłuższą przerwą odpowiednio 1,2 s i 2,5 s. Pominięty etap wraca w następnym przebiegu, a 0,22 s po zatrzymaniu ograniczenie znika. Kamera prowadzenia nie zgłasza tego ruchu, więc nawigacja działa jak dotąd.

Prace po zakończeniu ruchu (szczegóły, pinezki, przystanki, dane) wykonują się pojedynczo, po jednej na klatkę. Rozpędzona mapa odkłada je najwyżej o sekundę. Logotypy sklepów są odczytywane dopiero po zatrzymaniu.

Obiekty powstają z zapasem za krawędzią ekranu: budynki, lampy i modele w obszarze `MapDetailPolicy.reach(of:)` (do 110 pt po bokach i na dole), przejścia, boiska i POI 160–200 pt, a pinezki ruchu 140 pt. Nowe pinezki pojawiają się w 0,2 s, z wyjątkiem ustawienia „Redukuj ruch”. Płoty i tory są przycinane do siatki przypiętej do mapy, więc sam ruch nie wymienia ich źródła. Ścieżki rowerowe są jedną warstwą `MapCyclingPathLayer`; poprzednie zostają widoczne do czasu nadejścia nowych, także przy błędzie. Przystanki pobierane są z zapasem 15%, dlatego krótkie przesunięcie nie wysyła zapytania.

`MapDetailPolicy` ocenia rozmiar obiektu po projekcji do ekranu, uwzględniając perspektywę. `MapEnvironmentModelPolicy` ustala osobne progi nawigacji i przeglądania: modele wyposażenia wchodzą od 1,8/2,8 punktu, a raz wybrane zachowują się do 1,3/2 punktów; pełny detal wymaga 14/16 punktów. Odrębne progi wejścia i wyjścia ograniczają migotanie. Obiekty spoza budżetu i daleki plan otrzymują własne symbole, również wtedy, gdy część pobliskich punktów jest już modelem. Oryginalne symbole są zastępowane dopiero po opublikowaniu źródła zastępczego. Drzewa zachowują niezależność od przełącznika POI. Sondy źródłowe pozostają przezroczyste i są wykluczone z nadawania wyglądu.

Przez maksymalnie 15 sekund zachowywane są ostatnio zaobserwowane obiekty z otoczenia widoku, aby chwilowo niepełny zestaw kafli nie usuwał ich natychmiast. Pamięć jest ograniczona obszarem widoku i liczbą obiektów. Gotowa geometria wyposażenia i boisk jest używana ponownie. Linie boisk zanikają przy zbyt małej wielkości ekranowej; powierzchnia pojawia się płynnie między z17,2 a z17,8, z wejściem do aktywnej reprezentacji od z17,5. Zestaw POI zawiera też punkty dla kolejnego przybliżenia, a widoczność kontroluje filtr warstwy.

`MapBuildingFallbackRenderer` porównuje konkretne obrysy Planet z zaobserwowanymi obrysami Buildings, z zachowaniem otworów dziedzińców. Pojedynczy gotowy budynek nie wyłącza zastępstwa dla całego ekranu. Maska fasad oraz światła latarni korzystają ze wspólnej pamięci siatki budynków i skwantowanego początku współrzędnych; sam mały ruch kamery nie wymusza każdorazowej wymiany buforów. Efekty nadal mają osobne przebiegi GPU. Fasady stopniowo ograniczają okna według wielkości ekranowej i nachylenia, bez nagłego poszerzania całego zbioru na z18. Szczegółowe drogi pokazują dostępną pamięć podręczną od razu, a opóźnienie dotyczy tylko nowego pobrania.

### Mapa gotowa przed pojazdem

MapLibre prosi o kafel dopiero wtedy, gdy ma go narysować. Podczas jazdy cały kwartał potrafił więc pojawić się na oczach kierowcy. Od iOS 1.1.215 mapa przygotowuje drogę wcześniej:

- `MapTilePrefetcher` pobiera kafle pasa wzdłuż trasy, na 75 sekund jazdy do przodu (od 1,2 do 4 km). Pas ma przy pojeździe około 520 m szerokości, a w oddali do 1,2 km, bo pochylona mapa pokazuje tam szerszy teren. Bez trasy albo po zjechaniu z niej używa kierunku jazdy, najdalej 1,5 km. Obejmuje mapę bazową, Planet v4 i Buildings, od najbliższych kafli, po cztery naraz.
- Gotowe kafle czekają w pamięci (`MapTileReserve`, do 20 MB i 10 minut). `PreparedTileURLProtocol` oddaje je mapie, gdy o nie poprosi. Przejmuje wyłącznie kafel, który jest w całości gotowy. Brakujący kafel, styl, czcionki i ponowne sprawdzenie ważności idą dotychczasową drogą, więc awaria wyprzedzenia nie pogarsza mapy.
- Kafli już wczytanych lub właśnie pobieranych przez mapę nie pobieramy drugi raz. Własny magazyn na dysku (96 MB) obsługuje powtarzane trasy, zgodnie z terminem ważności podanym przez serwer.
- Pobieranie działa na widocznej mapie. Przy oszczędzaniu energii i wysokiej temperaturze sięga najwyżej 1,5 km. Nie działa w widoku satelitarnym ani w trybie małej ilości danych. Po odpowiedzi 429 lub 503 czeka co najmniej minutę, a po odmowie dostępu 15 minut.
- `DetailedRoadRenderer.lead` rozszerza zapytanie o szczegółowe jezdnie wzdłuż trasy. Następny obszar jest pobierany, gdy przed pojazdem zostaje około 12 sekund zapasu (co najmniej 250 m), a nie dopiero na brzegu kadru. Odstęp między zapytaniami do Overpass pozostaje bez zmian.

Od iOS 1.1.216 obiekty nie pojawiają się i nie znikają jednym skokiem:

- `MapPresence` prowadzi widoczność każdego drzewa, modelu ulicznego, elewacji i dachu od 0 do 1. Na skraju zasięgu i limitu obiektów cel maleje do zera, a każda zmiana trwa 1,2 s. Obiekt wycofany z doboru gaśnie, zanim zniknie. Efekt nie przesuwa ani nie powiększa obiektów.
- Daleki skraj mapy w widoku prowadzenia przykrywa mgiełka w kolorze tła mapy (`mapDistanceHaze`). Kończy się tuż pod kartą manewru. Tam MapLibre dokłada kolejne kafle i bryły budynków, których samych nie da się rozjaśniać stopniowo.
- Próg, powyżej którego MapLibre podmienia dalekie kafle na mniej dokładne, wynosi 66° zamiast 60°. Od 90 km/h kamera ustawia się dokładnie na 60°, więc zaokrąglenie mogło przełączać dalekie kafle tam i z powrotem.
- Budynek zastępczy z Planet czeka podczas jazdy 1,5 s na dokładny odpowiednik z Buildings, żeby bryła nie zmieniała kształtu zaraz po pojawieniu się.
- Podczas jazdy samochodem chodniki zachowują jedną postać. Połączona siatka od zbliżenia 18 działa nadal pieszo, rowerem i przy przeglądaniu mapy.
- Pamięć obiektów po przekroczeniu limitu zachowuje najbliższe środka mapy, a nie przypadkowe.

Pobieranie z wyprzedzeniem korzysta z tych samych serwerów co mapa. Część kafli z brzegu pasa może się nie przydać, na przykład po skręcie w inną ulicę. Przy bardzo słabym zasięgu nadal może zabraknąć czasu na przygotowanie drogi.

### Odzyskiwanie szczegółowych jezdni

Nawierzchnie, pasy i strzałki `DetailedRoadRenderer` powstają z zapisanej geometrii i tagów OSM; nie wymagają osobnej bitmapy nawierzchni w aplikacji. Świeżość danych pozostaje ograniczona do 24 godzin, a podczas niedostępności Overpass lokalna geometria może służyć jako zastępstwo wizualne do 30 dni. Nie uczestniczy w wyznaczaniu trasy, ocenie przejezdności ani ograniczeń. Pamięć zachowuje dotychczasowe limity obszarów i wierzchołków. Nakładające się fragmenty cache mogą pokryć część nowego kadru, ale częściowy wynik zawsze wymaga pobrania brakującego obszaru.

Ruch kamery nie anuluje rozpoczętego, ograniczonego czasowo pobrania. Po jego zakończeniu renderer sprawdza najnowszy kadr. Daleki horyzont mapy 3D nie wyłącza detalu całej mapy: zapytanie obejmuje wtedy bliski plan, z promieniem do 1,5 km wokół środka kamery. Wyłączenie renderowania lub zejście poniżej zoomu 16 nadal zatrzymuje pracę. Przy ustawionym limicie całej operacji wspólny transport Overpass dzieli pozostały czas między serwery, zamiast zużywać go na powtórny timeout pierwszego hosta.

Audyt z 27 października 2026 potwierdził na urządzeniu zachowane obszary z 14–17 października, odrzucane wcześniej przez siedmiodniowy limit podczas problemów z pobieraniem. Konfiguracja Planet v4 była obecna w zbudowanej aplikacji, a kod geometrii odpowiadał głównej kopii projektu. Samo odnowienie cache nie gwarantuje dostępności nowego obszaru przy awarii obu publicznych serwerów. Kontrola źródeł produkcyjnych odtworzyła odzyskiwanie dziesięciodniowych danych, scalanie częściowego pokrycia oraz przejście do zapasowego hosta po timeoutcie w ramach wspólnego budżetu.

## Stopniowanie szczegółów

| Zbliżenie | Widok |
| --- | --- |
| poniżej 10 | Uogólnione lasy `forest`; pozostała mapa bazowa |
| 10–14 | Szczegółowa granica lasu `wood`; od z12 parki, ogrody i główne obszary krajobrazu |
| 15 | Obrysy budynków 2D; przy kamerze 3D budynki, drzewa i wyposażenie kwalifikowane rozmiarem na ekranie; powierzchnie parkingów, ścieżki piesze i rowerowe jako wstęgi, pojedyncze drzewa i mniejsza zieleń |
| 16 | Szersze wstęgi ścieżek, polygonowe strefy piesze i subtelna faktura lasu |
| 17 | Podwójne szyny i podkłady, miejsca parkingowe, pasy przejść, progi z OSM i spokojna faktura utwardzonych stref pieszych |
| 18 | Schody, wejścia, sygnalizatory, liniowe i punktowe krawężniki, bariery ochronne, mury, ogrodzenia i uspokojenia ruchu |
| 18,5 | Symbole 2D ławek, latarni, fontann i słupków; modele 3D mogą być widoczne wcześniej |

Zieleń Planet v4 ma cztery spokojne rodziny: las; park/ogród; trawa/łąka; zieleń szczególna (m.in. ogródki działkowe, pola golfowe i wrzosowiska). Pola i mokradła zachowują stonowane kolory mapy bazowej. Woda i małe cieki pozostają statyczne, a małe cieki pojawiają się później niż rzeki.

Jezdnie, chodniki, parkingi i tory opisuje osobna sekcja [Drogi, chodniki, parkingi i tory](#drogi-chodniki-parkingi-i-tory). Przy prowadzeniu samochodowym detale są osłabione.

Wypełnione wstęgi ścieżek mają szerokość kartograficzną zależną od zbliżenia, nie szerokość geodezyjną. Geometria pochodzi z kafli; nie tworzymy bocznych chodników na podstawie samej osi jezdni. `paved=false` daje stonowany odcień ścieżki nieutwardzonej, bez przypisywania konkretnego materiału. Podwójne szyny, podkłady i faktura kostki są symbolami kartograficznymi, nie inwentaryzacją terenu. Faktura płyt na powierzchniach MapTiler wymaga `paved=true`.

Przy skonfigurowanym MapTiler główne budynki pochodzą z zestawu Buildings i wykorzystują `height` i `height_min`, pomijając obiekty podziemne. Mapa bazowa kończy swoje budynki na z15, aby geometrie obu dostawców nie nakładały się. Bez konfiguracji Planet v4 pozostają `render_height`, `render_min_height` i `hide_3d` OpenFreeMap. Są to wysokości przybliżone dostawców, bez lokalnego zgadywania kondygnacji; nie jest to model fotogrametryczny. Brak dodatniej wysokości pozostawia obrys 2D. Dotychczasowe ustawienia 3D, elewacje, dachy i dekoracyjne oświetlenie korzystają z wybranego źródła budynków. Gdy szczegółowe kafle Buildings nie udostępniają widocznych budynków, pozostaje zastępcza geometria Planet v4. Oba zestawy nie są stale rysowane jeden na drugim. Dopasowanie zastępczego obrysu sprawdza rzeczywiste przecięcie powierzchni, wszystkie zajęte komórki przestrzenne i otwory dziedzińców, zamiast wyłącznie punktu środkowego. Raz zastąpiony obrys nie powraca wskutek przejściowego braku szczegółowego kafla, dopóki pozostaje w pamięci obserwacji.

### Drogi, chodniki, parkingi i tory

Od iOS **1.1.200 (202)** barwy i wymiary nawierzchni mają jedno źródło: `MapSurfaceAppearance`. Korzystają z niego mapa bazowa, Planet v4, szczegółowe jezdnie i scalona sieć chodników. Powierzchnia nie zmienia więc koloru ani szerokości, gdy przejmuje ją dokładniejsze źródło. Tabela barw jest w [COLORS.md](COLORS.md#baza-kartograficzna-maplibre).

![Podgląd dróg i chodników](images/roads-and-pavements-preview.png)

Podgląd narysowano na wymyślonej okolicy silnikiem MapLibre dla przeglądarki, z warstwami wyeksportowanymi z kodu aplikacji. To nie zrzut z iPhone'a ani obraz prawdziwego miejsca.

- Od z17 szerokości są podane w metrach i rosną razem z terenem. Przelicznik na punkty dotyczy 52° szerokości geograficznej; między 49° a 55° różnica nie przekracza 7%.
- Chodnik ma umownie 2 m, ścieżka rowerowa 2,4 m, deptak 3 m, a droga gruntowa 3,2 m. Krawężnik ma 0,12 m po obu stronach krawędzi. To symbole, nie pomiary.
- Linie na jezdni mają 0,12 m i proste końce kresek. Z daleka nie schodzą poniżej 0,7 punktu.
- Szyny mają rozstaw 1,435 m, a podkłady 2,5 m. Tramwaj nie ma podkładów, bo zwykle jeździ w jezdni.
- Tory, krawężniki i progi zwalniające leżą na asfalcie. Szczegółowe wiadukty przykrywają uproszczone mosty mapy bazowej.
- Wzór kostki mają chodniki i place z `paved=true`, ale nie ścieżki rowerowe.

### Wygląd budynków

Od iOS **1.1.198 (200)** cała zabudowa ma jedną paletę i jeden kierunek światła.
Wcześniej bryła, elewacja i gotowe modele miały osobne kolory, więc budynek
zmieniał wygląd przy zbliżaniu, a modele odstawały od sąsiadów.

![Podgląd zabudowy: domy i miasto w dzień oraz w nocy](images/buildings-preview.png)

Podgląd powstał poza aplikacją: produkcyjna geometria i shader na przykładowych
obrysach. Nie jest zrzutem z iPhone'a.

**Kolor.** `MapBuildingAppearance` ma po cztery odcienie tynku na rodzaj zabudowy.
Rodzaj wynika wyłącznie z `subclass`/`class` obrysu, a odcień z identyfikatora
budynku, więc jest stały. Ta sama barwa trafia do natywnej bryły, obrysu 2D
i elewacji. Noc nie ma osobnej palety: barwa dzienna ustępuje granatowi `#101722`.
`facade_color` i `roof_color` z danych są domieszką 60% do palety.

**Dachy.** Powstają od z17 przy nachyleniu ponad 27°, razem z elewacjami.

| Dach | Kiedy |
| --- | --- |
| Dwuspadowy lub czterospadowy | `roof_shape` w danych albo niski dom: mieszkalny do 12 m i 420 m², bez podanego typu 3,5–10 m i 48–260 m² |
| Płaski z attyką | Pozostałe budynki, dziedzińce i złożone obrysy |
| Nadbudówka klatki lub windy | Prostokątne budynki od 12 m wysokości |
| Płaski bez detalu | Budynki przecięte krawędzią kafla lub złożone z kilku części |

Dach skośny wystaje najwyżej 4,2 m ponad wysokość z danych, a okap 0,35 m poza
obrys. **Bez `roof_shape` kształt dachu jest umowny.** Obrys i wysokość ścian
pozostają zgodne z danymi.

**Elewacje.** Shader rysuje cokół, gzyms, okna z ramą i cieniem ościeża, witryny
w parterach oraz balkony na budynkach mieszkalnych od czterech kondygnacji.
Biura mają pasy szkła, hale pionowe żebra, a obiekty sakralne i zabytkowe
nie dostają siatki okien. Okna, balkony i nocne światła są dekoracją: nie
informują o rzeczywistym układzie ani obecności mieszkańców. Przy podstawie
ścian leży miękki cień.

POI pojedynczego najemcy nie zmienia klasy ani koloru całego budynku.

**Renderowanie.** `MapBuildingFacadeLayer` rysuje elewacje i dachy w osobnej
warstwie Metal bezpośrednio nad bryłami, pod etykietami i trasą. Własna maska
głębokości uwzględnia ściany, dachy i dziedzińce, więc zasłonięte okna nie
prześwitują. Nie jest kotwiczona do pierwszego symbolu, bo strzałki kierunku
jazdy w stylu Liberty występują przed budynkami. Natywne bryły mają stałe
krycie 1, bez wzoru: omija to problem MapLibre #1589 z półprzezroczystymi bryłami.

Geometria powstaje po zmianie widoku lub danych kafli, a nie w każdej klatce.
Limity to 240 budynków w masce, 90 z detalem (48 w trybie ograniczonym),
90 000 wierzchołków dachów i tekstury o boku do 2048 pikseli. Detal maleje poza
środkiem ekranu i podczas nawigacji, a z daleka siatka okien przechodzi w średnią
barwę zamiast migotać. Światła działają tylko na ciemnej mapie; tryb automatyczny
korzysta z położenia Słońca. Satelita i zatrzymane renderowanie wyłączają warstwę.

## Funkcja i ważność POI

`MapPOIVisualRenderer` łączy rzeczywiste punkty z Planet v4 (`poi_shopping`, `poi_food`, `poi_tourism`, `poi_culture`, `poi_healthcare`, `poi_accommodation`, `poi_education`, `poi_sport`, usługi `poi_public` oraz lotniska `poi_station`) z zapasowymi punktami OpenMapTiles. Usuwa pobliskie duplikaty tej samej kategorii i nazwy, preferując Planet. Warstwy o pustym filtrze służą wyłącznie ładowaniu kafli źródłowych. Punkty źródłowe nie są wyświetlane drugi raz. Przystanki i stacje pozostają w istniejącym `TransitStopRenderer`.

| Ważność | Najwcześniejsze zbliżenie | Przykłady |
| --- | --- | --- |
| `landmark` | 13 | Zamki, pałace, pomniki, stanowiska archeologiczne; atrakcje o jawnie wysokiej randze dostawcy |
| `major` | 13,5 | Centra handlowe, szpitale, uniwersytety, stadiony, lotniska |
| `normal` | 14 | Supermarkety, hotele, muzea, restauracje, atrakcje, apteki, stacje paliw |
| `minor` | 16, bez nazwy 17 | Małe sklepy, kawiarnie, usługi, parkingi, ładowarki, boiska i pozostałe detale |

To ważność kartograficzna oparta na klasie i dostępnej randze, a nie pomiar popularności. Tematyczne warstwy Planet nie mają pola `rank`, więc nie otrzymują sztucznej rangi na podstawie nazwy lub marki. Podczas podglądu trasy i jazdy stacje paliw i ładowarki są widoczne od z12, a parkingi od z13.

### Odstępy i liczba miejsc

Od iOS **1.1.204 (206)** zbliżenie z tabeli jest tylko dolną granicą. O pokazaniu punktu decyduje
wolne miejsce wokół niego (`MapPOISpacing`): punkty zajmują mapę od najważniejszego, a kolejny
czeka na zbliżenie, przy którym zmieści się w odstępie.

![Liczba miejsc: wcześniej i teraz, w śródmieściu i na wsi](images/poi-spacing-preview.png)

Podgląd powstał poza aplikacją. Dobór punktów wykonał kod Swift na wymyślonych danych, a kolizje
odtworzono w uproszczeniu, z symbolami Maki (CC0). Nie jest to zrzut z iPhone'a.

| Zbliżenie | Odstęp między ikonami |
| --- | --- |
| do z15 | 92 pkt |
| z16 | 80 pkt |
| z17 | 60 pkt |
| z18 | 42 pkt |
| od z19 | Bez odstępu, decydują kolizje symboli |

- Miejsca tej samej kategorii potrzebują odstępu 1,6 raza większego, więc parkingi nie tworzą ściany ikon.
- Punkt raz pokazany zostaje przy dalszym zbliżaniu. Przy przesuwaniu mapy widoczny punkt ma
  pierwszeństwo przed równie ważnym nowym, dlatego ikony rzadko się podmieniają.
- Przy trasie o miejsce konkurują tylko punkty z jej korytarza.
- Miejsce z własną pinezką, na przykład wynik wyszukiwania, nie ma pod nią drugiej ikony.

Wspólna warstwa symboli rozstrzyga kolizje, daje pierwszeństwo ważniejszym obiektom, zachowuje kolor kategorii, polską nazwę (jeżeli dostawca ją podaje), kliknięcia i istniejące logotypy sklepów. Brak nazwy pozostawia ikonę z polską nazwą kategorii w szczegółach miejsca. Identyfikatory Planet nie są dekodowane jak identyfikatory OSM z OpenMapTiles.

### Wygląd znaczników

Od iOS **1.1.201 (203)** wszystkie okrągłe znaczniki rysuje `MapMarkerAppearance`:
punkty na mapie, wyniki wyszukiwania, początek (`A`) i cel trasy (flaga), zamknięcie
drogi oraz logotypy sklepów.

![Podgląd ikon miejsc: po lewej wcześniej, po prawej teraz](images/poi-preview.png)

Podgląd powstał poza aplikacją, na przykładowych danych i z zastępczymi symbolami
Maki (CC0) w miejscu SF Symbols. Kolory i wymiary odpowiadają kodowi, ale nie jest
to zrzut z iPhone'a.

| Cecha | Zasada |
| --- | --- |
| Tarcza | 34 pkt z neutralną obwódką 2 pkt i miękkim cieniem, na płótnie 40 pkt |
| Symbol | Mieści się w 18 pkt i zachowuje proporcje; biały na ciemnej tarczy, ciemny na jasnej |
| Rozmiar | Zależy od ważności: przy z17 od 0,76 (`minor`) do 0,98 (`landmark`) |
| Nazwa | Pod ikoną, a gdy brakuje miejsca, po lewej lub prawej stronie |
| Wybrane miejsce | Pierścień i halo w kolorze marki, w dzień i w nocy |
| Sport i edukacja | Własne kategorie z kolorem o kontraście co najmniej 4,5:1 do obwódki i podpisu |

Sam kolor i symbol kategorii definiuje `PlacePOIMapMarkerKind`. Z tych samych symboli
korzysta nagłówek panelu miejsca. Zabytek zachowuje symbol swojej kategorii i wyróżnia
go rozmiar, a nie gwiazdka. [Znaki drogowe](ROAD_GUIDANCE_AND_POI.md#wygląd-znaków),
[przystanki](TRANSIT_ROUTING.md#wygląd-przystanków) i zdarzenia mają osobne kształty,
wspólne są tylko obwódka i cień. Motyw znaczników wynika z ustawienia mapy, a nie telefonu.

### Przygotowanie danych

Punkt z kafla jest przygotowywany raz i zapamiętywany z kolorami dziennym i nocnym, więc
zmiana motywu nie przebudowuje źródła. Do warstwy trafiają tylko odczytywane pola, bez nazw
w pozostałych językach. Tempo odświeżania wyznacza wspólna kolejka szczegółów, a limit wynosi
1200 punktów. Zmiana samego filtra ważności uwzględnia połówkowe poziomy zbliżenia. Nie powstaje
nowe zapytanie sieciowe o każdy POI; kafle i cache obsługuje MapLibre.

## Dyscypliny sportowe i modele boisk

Planet v4 rozróżnia dyscypliny w polu `class` warstwy punktowej `poi_sport` (m.in. `soccer`, `basketball`, `tennis`). Obrysy `leisure` mają tylko ogólną klasę `pitch`, bez pola dyscypliny. Dlatego sam prostokątny obrys ani nazwa obiektu nie służą do rozpoznawania sportu. Źródło: [oficjalny schemat Planet v4](https://docs.maptiler.com/schema/planet-v4/#poi_sport).

`MapSportKind` definiuje odrębne symbole, polskie podpisy i barwy nawierzchni dla piłki nożnej, koszykówki, tenisa, siatkówki, piłki ręcznej oraz pozostałych rozpoznawanych dyscyplin. Znaczniki wszystkich dyscyplin mają jeden kolor sportu. Sportowe punkty z nazwą pojawiają się od z16, a bez nazwy od z17, lub wcześniej, jeżeli obiekt ma wyższą ważność. Obiekty bez nazwy otrzymują podpis dyscypliny. Sporty nieobsługiwane i brak informacji zachowują ogólne oznaczenie; `multi` i kilka sportów rozdzielonych średnikami oznaczają obiekt wielofunkcyjny. Istniejące przełączniki POI, filtr atrakcji, kolizje i kliknięcia pozostają wspólne z pozostałymi miejscami.

Od iOS **1.1.199 (201)** `MapSportCourt` rysuje boiska w metrach, a nie w proporcjach
obrysu. Koła pozostają kołami, a pola karne i linie mają przepisowe wymiary;
mniejszy obrys zmniejsza je proporcjonalnie.

![Podgląd boisk i ogrodzeń w dzień i w nocy](images/sport-and-fences-preview.png)

Podgląd powstał poza aplikacją: produkcyjna geometria na przykładowych danych.
Nie jest zrzutem z iPhone'a.

| Obiekt | Prezentacja |
| --- | --- |
| Piłka nożna | Pasy koszenia, pola karne, łuki, bramki z siatką; na dużym boisku chorągiewki |
| Koszykówka | Pole trzech sekund, linia za trzy punkty i kosze; niemal kwadratowe boisko ma jeden kosz |
| Tenis, siatkówka, badminton | Kort z poboczem, linie i siatka |
| Piłka ręczna | Pola bramkowe, przerywana linia rzutów wolnych i bramki |
| Padel | Kort z siatką i ażurową klatką |
| Inna, nieznana lub niejednoznaczna dyscyplina | Nawierzchnia i linia obwodowa, bez sprzętu |
| Kilka kortów w jednym obrysie | Nawierzchnia dyscypliny i linia obwodowa |

Powierzchnie pojawiają się od z17,5, linie płynnie do z18, a sprzęt od z18 w trybie 3D.
Dyscyplina wymaga pojedynczego punktu sportowego wewnątrz pojedynczego, niemal
prostokątnego obrysu. Obrysy z otworami, przecięte krawędzią kafla i nieregularne
zachowują pierwotną powierzchnię `leisure`. **Linie i sprzęt są symbolem dyscypliny,
a nie inwentaryzacją.**

Mapa satelitarna i zatrzymanie renderowania wyłączają boiska. Noc ma własną paletę,
a nawigacja osłabia detal. Dane pochodzą z już ładowanych kafli, z limitem
250 obrysów w otoczeniu widoku. Bez Planet pozostają sportowe POI mapy bazowej.

## MapTiler Planet v4: rzeczywiste warstwy

Schemat zweryfikowano w oficjalnej dokumentacji Planet v4. Natywne kafle szczegółowych warstw kończą się na z15; większe zbliżenia powiększają tę geometrię, a nie dostarczają nowych pomiarów. `forest` występuje tylko do natywnego z9, dlatego przełączenie na `wood` następuje na z10. Bazowa geometria lasu i jej faktura są wtedy ukryte, aby nie poszerzały szczegółowej granicy `wood`.

| Warstwa | Wykorzystanie |
| --- | --- |
| `parking` | Wielokąty parkingów (`subclass=parking`) i własne geometrie miejsc (`subclass=parking_space`) |
| `pathway` | Linie `footway`, `cycleway`, `path`, `steps`, `pedestrian` i pozostałych ścieżek |
| `pedestrian` | Wielokąty stref pieszych, placów oraz powierzchni ścieżek |
| `forest`, `wood` | Uogólniony las poniżej z10 i szczegółowa geometria od z10; neutralna faktura od z16 |
| `grass`, `leisure` | Cztery rodziny zieleni oraz tereny rekreacyjne i sportowe |
| `building` | Obrysy i bryły od z15 na podstawie `height` / `height_min` |
| `railway` | Szczegóły `rail`, `tram`, `light_rail`, `narrow_gauge`, `preserved`, `disused`, `abandoned` od z17 |
| `tree` | Punkty pojedynczych drzew, bez wymyślania ich lokalizacji |
| `traffic_control` | Liniowe krawężniki (z rozróżnieniem `lowered=true`), bariery ochronne i poręcze, mury, ogrodzenia oraz uspokojenia ruchu |
| `street_furniture` | Przejścia, wejścia, ławki, latarnie, fontanny, sygnalizatory, słupki i punktowe krawężniki |

Parkingi podziemne, dachowe, wielopoziomowe i garaże nie są przedstawiane jako odkryta nawierzchnia. Miejsca dla osób z niepełnosprawnością i miejsca ładowania otrzymują delikatny odcień na podstawie `parking_space`. Na rzeczywistych polach `subclass=parking_space`, `parking_space=disabled` od z18,5 pojawia się dodatkowo symbol wózka, z pełną widocznością od z19. Symbol rośnie ze zbliżeniem, leży na płaszczyźnie mapy pod mostami i budynkami oraz pozostaje widoczny przy ukrytych POI. Nie generujemy dekoracyjnej siatki miejsc na całym parkingu. Dostęp prywatny nie jest interpretowany jako publiczny; warstwy przedstawiają geometrię, a nie uprawnienie do parkowania.

Kolej zachowuje podział `brunnel` na tory naziemne, mostowe i tunelowe. Podkłady i odsunięte szyny powstają z osi toru dostawcy. Tory nieużywane są słabsze, porzucone mają pojedynczą przerywaną linię, a tunele nie otrzymują powierzchniowych podkładów. Obiekty w budowie są pomijane. Od z17 szczegóły OpenFreeMap ustępują Planet v4, aby nie rysować dwóch zestawów torów. Metro, kolej jednoszynowa i kolej linowo-terenowa zachowują dotychczasową prezentację OpenFreeMap, ponieważ nie włączamy ich do nowych klas `railway`.

Ścieżki naziemne i mostowe mają oddzielne warstwy. Filtry respektują `brunnel`; podziemne, wewnętrzne i budowane ścieżki są pomijane. Dane poziomów pozostają danymi dostawcy, bez lokalnego przesuwania obiektów. Punktowe symbole 2D respektują kolizje etykiet i przełącznik POI. Modele 3D ławek i latarni respektują przełącznik POI, ale nie uczestniczą w kolizjach etykiet; przejścia pozostają elementem fizycznej mapy także przy ukrytych POI. Zieleń, jej faktury i punkty drzew są pod wodą i ciekami, ponieważ wielokąty parków lub lasów mogą obejmować zbiornik bez otworu w geometrii. Woda korzysta z tej samej palety, linii brzegowej i spokojnej faktury w obu motywach. Parkingi są pod drogami, a oznaczenia naziemne pod mostami. Trasa, zdarzenia i etykiety zachowują pierwszeństwo.

### Przestrzenne wyposażenie ulic i drzewa na iOS

`MapStreetFurnitureGeometry` definiuje własne, lekkie modele z części w metrach: ławkę z czterema deskami siedziska, dwiema deskami oparcia, nogami i podłokietnikami oraz latarnię z wielokątnym słupem, podstawą, wysięgnikiem i oprawą. `MapStreetFurnitureRenderer` zamienia części na wielokąty z wysokością podstawy i wierzchu. Natywna warstwa `MLNFillExtrusionStyleLayer` renderuje je w przebiegu 3D razem z budynkami, z perspektywą, cieniowaniem i buforem głębokości. Nie są to płaskie obrazki ani pliki modeli pobierane z internetu.

Modele zastępują symbole `bench`, `street_lamp`, `bollard` i `traffic_signals` w trybie 3D mapy standardowej od z15, jeśli ich przestrzenny obrys osiągnie 1,8 punktu podczas nawigacji lub 2,8 punktu podczas przeglądania. Już widoczne modele są utrzymywane odpowiednio do 1,3 lub 2 punktów. Renderer dobiera poziom prosty, średni lub pełny na podstawie wysokości i szerokości modelu w projekcji kamery, a nie płaskiego fragmentu podłoża. Natywną macierz przechwytuje `MapFurnitureProjectionLayer`. Również budynki 3D są dostępne od z15 przy włączonym ustawieniu i kamerze 3D. W trybie 2D pozostają dotychczasowe ikonki. Przełącznik POI steruje modelami wyposażenia ulicy; drzewa zachowują niezależność od POI. Widok satelitarny i wstrzymane renderowanie mapy ukrywają modele. Punkty oczekujące na model zachowują płaskie symbole przy ich zwykłych progach zbliżenia.

Limity wynoszą 384 obiekty ulicy i 256 drzew, dodatkowo ograniczonych kosztem wierzchołków geometrii. W trybie oszczędzania energii i przy wysokiej temperaturze limity są niższe. Gotowe poziomy modeli są buforowane do 30 sekund w pamięci o ograniczonym koszcie; niewidoczne obrysy nie zajmują budżetu aktywnych modeli. Niezmienione zestawy nie przebudowują źródeł. Światło ma osobny limit 64 latarni, albo 24 przy ograniczonej energii, i wolniejszą przebudowę maski. Szczegółowe progi oraz diagnostykę opisuje audyt obiektów.

Słupki mają podstawę, słup z pasem odblaskowym i zwieńczenie; sygnalizatory słup, korpus, daszki i trzy wygaszone soczewki. Nie symulujemy zielonego, żółtego ani czerwonego światła, ponieważ nie ma danych o stanie sygnału. Punkty `tree` otrzymują pień i umowną zaokrągloną koronę z dziesięciu warstw brył; nie przypisujemy gatunku ani typu liści. W trybie 3D koła drzew ustępują modelom po osiągnięciu wymaganego rozmiaru na ekranie. Punkty oczekujące na model pozostają widoczne jako koła; przejście wykorzystuje płynną zmianę przezroczystości i histerezę. W trybie 2D pozostają koła. Ikona sygnalizatora jest zachowana od z18 i płynnie zanika przy pojawianiu się korpusu. Warstwy techniczne pobierania punktów pozostają całkowicie przezroczyste także po ponownym zastosowaniu stylu.

Położenie i rodzaj pochodzą z rzeczywistych punktów Planet. Wygląd, materiały, wymiary (ławka 1,8 m, latarnia 5,91 m) i orientacja modeli są umowne. Szablony są skierowane na północ, niezależnie od obrotu kamery. Nie wykorzystujemy `direction`: schemat dokumentuje je dla przejść, a nie dla ławek czy latarni. Dane nie określają modelu, wysokości, materiału, orientacji ani stanu świecenia tych obiektów. Warstwa `MapStreetLampLightLayer` dodaje nocą jasny rdzeń przy soczewce, poświatę i miękką plamę światła na podłożu. Tryb dnia/nocy oraz obliczenia położenia słońca sterują intensywnością. Maska głębokości wykorzystuje geometrię widocznych budynków oraz najbliższe części modeli drzew, aby światło nie prześwitywało przez ściany, dachy i przestrzenne korony. Części drzew mają osobny budżet maski do 240 części. Efekt jest dekoracją i nie potwierdza działania konkretnej lampy; nie jest pełną symulacją oświetlenia materiałów ani dynamicznych cieni. Brak punktu źródłowego oznacza brak modelu. Opisane bryły proceduralne nie wymagają zewnętrznych zasobów. Pobliskie obiekty mogą korzystać z dołączonych modeli Kenney CC0, zgodnie z [katalogiem modeli](ENVIRONMENT_MODELS.md). Atrybucja map pozostaje w istniejących ustawieniach.

Pełny audyt pozostałych symboli, linii i modeli opisuje [OBIEKTY_MAPY_3D.md](OBIEKTY_MAPY_3D.md).

## Ograniczenia danych, których nie wolno zgadywać

- Przejścia `street_furniture.class=street`, `subclass=crossing` są rysowane jako białe pasy na płaszczyźnie mapy, zgodnie z prezentacją MapTiler Streets v4. Orientacja wykorzystuje `direction` dostawcy oraz lokalną oś jezdni z warstwy `road`. Kąt etykiety jest dopasowany do osi pionowych pasków ikony, aby nie obracać zebry o 90° względem jezdni; przejścia ukośne zachowują kąt dostawcy. Brak poprawnego `direction` jest uzupełniany wyłącznie przy jednoznacznej geometrii jezdni w odległości do 4 m, z pominięciem mostów, tuneli, innych poziomów i dróg w budowie. Niejednoznaczne przejścia bez kierunku nie otrzymują stałego kąta 0° i są pomijane do czasu pojawienia się danych. Symbol zapasowy rośnie razem z jezdnią i odpowiada około 6 m w poprzek i 2,8 m wzdłuż drogi. Od iOS 1.1.205 brakujące przejścia oraz progi uzupełniają [punkty OSM](ROAD_GUIDANCE_AND_POI.md#szczegóły-drogowe). Proporcje pasów są kartograficzne: dane nie zawierają pomiaru szerokości przejścia. Przezroczyste przerwy odsłaniają nawierzchnię. Zebra jest pod budynkami, etykietami i trasą, pozostaje widoczna przy ukrytych POI i nie uczestniczy w kolizjach etykiet.
- `street_furniture.class=access_control`, `subclass=entrance` wskazuje podstawowy punkt wejścia. Nie traktujemy go jako dokładnej inwentaryzacji wejść do budynków.
- W zweryfikowanym schemacie nie ma `leaf_type`, nawet w `wood` i `tree`. Lasy mają neutralną fakturę, a pojedyncze drzewa neutralny symbol korony. Bazowy renderer jest gotowy na liściaste, iglaste i mieszane tekstury, gdy zgodne źródło dostarczy rzeczywisty atrybut; Planet v4 obecnie go nie dostarcza.
- Nie ma geometrii powierzchni dotykowych (`tactile_paving`). Nie rysujemy ich na podstawie samego punktu przejścia lub krawężnika.
- Planet v4 nie podaje `footway=sidewalk` ani `sidewalk=left/right/both` i nie przenosi pól `foot`/`bicycle` do `pathway`. Renderujemy rzeczywiste `footway`, ale nie oznaczamy każdej z nich jako chodnika przy jezdni. Jawne wspólne dopuszczenie pieszych i rowerów może zostać rozpoznane w bazowym OpenMapTiles z pól `foot` i `bicycle`; nie wyprowadzamy go z klasy `path` w MapTiler.

Te ograniczenia dotyczą dostępności danych, nie ukrytych przełączników. Dodanie pozornych oznaczeń byłoby sprzeczne z zasadą przedstawiania rzeczywistego otoczenia.

## Konfiguracja i atrybucja

Pole Info.plist `DetailedEnvironmentTileJSONURL` jest niezależne od `DetailedRoadTileJSONURL`. Adres Buildings (`/tiles/buildings/tiles.json`) jest wyprowadzany z tego samego zaufanego hosta i klucza co Planet v4, bez nowego pola ustawień. Wartość Planet pochodzi z `DETAILED_ENVIRONMENT_TILEJSON_URL` w lokalnej konfiguracji iOS. `Secrets.local.xcconfig` jest ignorowany przez Git i zawiera klucz udostępniony przez Stworcę; klucz nie trafia do dokumentacji ani kodu źródłowego.

Przykład bez rzeczywistego klucza:

```xcconfig
MAPTILER_API_KEY = YOUR_MAPTILER_API_KEY
DETAILED_ENVIRONMENT_TILEJSON_URL = https:/$()/api.maptiler.com/tiles/v4/tiles.json?key=$(MAPTILER_API_KEY)
```

Zapis `https:/$()/` zapobiega interpretacji `//` jako komentarza xcconfig. Bez poprawnego adresu nie powstaje dodatkowe źródło i OpenFreeMap pozostaje mapą bazową. Przycisk informacji na mapie otwiera jednym dotknięciem polski widok atrybucji z oficjalnym logo MapTiler i linkami do autorów danych. MapLibre korzysta również z atrybucji TileJSON; dodatkowo linki do MapTiler, OpenFreeMap, OSM i MapLibre znajdują się w Ustawieniach → Dane i prywatność → Źródła mapy i licencje. Podpisy są po polsku, a nazwy własne zachowują oryginalne brzmienie.

## Offline i pliki

Warstwy bazowe korzystają z istniejących paczek offline. Źródło MapTiler dodawane w czasie działania nie jest automatycznie częścią paczki pobieranej z adresu Liberty. Pełne pobieranie tych szczegółów offline wymaga stylu zawierającego dodatkowe źródło lub osobnego mechanizmu; samo dodanie klienta tego nie zapewnia.

- `MapEnvironmentStyle.swift`: bazowe powierzchnie, kolej, woda i etykiety.
- `MapTilerEnvironmentStyle.swift`: źródła Planet v4 i Buildings oraz ich warstwy.
- `MapTilePrefetcher.swift`: kafle pobierane przed pojazdem i oddawane mapie z zapasu.
- `MapPresence.swift`: łagodne pojawianie się i znikanie obiektów oraz elewacji.
- `MapSurfaceAppearance.swift`: wspólne barwy i wymiary jezdni, chodników, parkingów, torów i oznakowania.
- `MapSurfaceNetworkRenderer.swift` i `MapSurfaceNetworkGeometry.swift`: automatyczne scalanie powierzchni pieszych i dopasowanie pasów przejść do dostępnej geometrii jezdni.
- `MapBuildingAppearance.swift`: wspólna paleta, rodzaje zabudowy i materiały dachów.
- `MapBuildingMesh.swift`: ściany, maska głębokości i cień przy gruncie.
- `MapBuildingRoof.swift`: kształty dachów, attyki i nadbudówki.
- `MapBuildingFacadeLayer.swift`: warstwa Metal i shader elewacji.
- `MapStreetFurnitureGeometry.swift`, `MapStreetFurnitureRenderer.swift`: umowne bryły ławek i latarni na rzeczywistych punktach mapy.
- `MapPOIVisualRenderer.swift`: ważność, normalizacja, usuwanie duplikatów i podświetlenie POI.
- `MapCrosswalkAppearance.swift`: pasy przejść, normalizacja kierunku względem jezdni, usuwanie duplikatów kafli, pochylenie, obrót, kolory i skala zależna od zbliżenia.
- `MapLibreStyle.swift`: integracja z motywem, gęstość detali i budynki.

Zmiany dotyczą iOS. Nie zmieniają wyznaczania tras, dopasowania GPS ani prowadzenia po pasach.

Źródła: [Wymagania atrybucji MapTiler](https://docs.maptiler.com/guides/map-design/attribution/add-attribution/), [MapTiler Planet v4](https://docs.maptiler.com/schema/planet-v4/), [MapTiler Buildings](https://docs.maptiler.com/schema/buildings/), [OpenMapTiles](https://openmaptiles.org/docs/schema/), [MapLibre Style Spec](https://maplibre.org/maplibre-style-spec/layers/).


## Automatyczne połączenia powierzchni pieszych (iOS)

Od z18 `MapSurfaceNetworkRenderer` zastępuje liniowe wstęgi chodników i ścieżek scalonymi powierzchniami z aktualnie załadowanych kafli Planet. Nie wykonuje dodatkowych zapytań sieciowych. `MapSurfaceNetworkGeometry` generuje wspólny zewnętrzny obrys, zachowuje otwory powierzchni pieszych i rozdziela warstwy, kondygnacje oraz mosty. Kolory klas ścieżek, rozróżnienie utwardzenia i oznaczenia schodów pozostają zachowane. Szerokości osiowych ścieżek są kartograficzne (2–3,2 m, zależnie od klasy), a nie pomiarowe; rzeczywiste obszary piesze zachowują obrysy dostawcy.

Szczeliny do 0,65 m mogą zostać domknięte tylko między wzajemnie najbliższymi, niemal współliniowymi, niepołączonymi końcówkami tej samej klasy, nawierzchni i poziomu. Łączenie nie przechodzi przez dostępną powierzchnię jezdni. Wspólne wierzchołki źródłowe oraz przecięcie osi ścieżki z rzeczywistym obszarem pieszym budują spójne komponenty. Równoległe ścieżki i bliskie odgałęzienia nie są łączone na podstawie samej odległości ani nakładania się ich umownych szerokości. Nie zmienia to grafu wyznaczania tras ani uprawnień dostępu.

Dostępne powierzchnie `DetailedRoadRenderer` służą do przycinania ścieżek na styku z jezdnią. Przy punktach przejść z ustalonym kierunkiem generowane są wielokąty białych pasów, przycięte do ciągłej powierzchni danej jezdni. Wysepki i otwory w asfalcie pozostają wolne od farby. Szerokość całego przejścia w poprzek jezdni wynika z tej powierzchni; szerokość korytarza pieszego (3 m) i rytm pasów są symbolami kartograficznymi. Punkt przejścia bez dostępnej powierzchni jezdni pozostaje dotychczasowym symbolem. Przejścia na mostach i innych poziomach nie otrzymują geometrii wywnioskowanej z jezdni naziemnej.

Obliczenia geometrii wykonują się poza głównym wątkiem, z anulowaniem po zmianie danych lub stylu. Wynik jest publikowany w całości; do tego czasu pozostają warstwy źródłowe. Limity złożoności pozostawiają pełną prezentację źródłową zamiast niekompletnej rekonstrukcji. Warstwy powstają tylko dla poziomów obecnych w wyniku, a maska jezdni jest przeliczana dopiero po publikacji nowych jezdni. Poniżej z18 źródło jest czyszczone raz. Odtwarzanie powierzchni dotyczy prezentacji iOS, nie gwarantuje pomiarowej zgodności z terenem.


### Styk ścieżki z jezdnią

Naziemne ścieżki, zarówno źródłowe, jak i scalone, są rysowane pod naziemnymi jezdniami. Powierzchnia jezdni zasłania końcówkę ścieżki wchodzącą na asfalt również poniżej z18 i podczas oczekiwania na szczegółową geometrię. Mostowe i tunelowe ścieżki zachowują odrębną kolejność. Przy aktywnym Planet v4 od z15 wyłączane są odpowiadające mu warstwy ścieżek i powierzchni pieszych OpenFreeMap, aby nie nakładać dwóch geometrii. Po przycięciu powierzchni pieszej do szczegółowej jezdni jej obrys nie zamyka się poprzeczną kreską w świetle dojścia; pozostaje obrys samej jezdni. Mapa nie tworzy z tego powodu nowego przejścia dla pieszych.
