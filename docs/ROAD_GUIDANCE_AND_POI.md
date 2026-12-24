# Znaki, ostrzeżenia i POI w aplikacji iOS

Znaki drogowe, zdarzenia drogowe i miejsca mają osobne źródła danych. Wspólna polityka `MapDisplayPriorityEngine` ustala ich znaczenie podczas jazdy oraz progi zbliżenia mapy. Obiekt staje się ostrzeżeniem dopiero po przypisaniu do drogi i kierunku aktywnej trasy.

## Droga i kierunek ostrzeżenia

- Znaki OSM zachowują geometrię drogi, identyfikator drogi i oznaczony kierunek. Znaki `traffic_sign:forward` i `traffic_sign:backward` na tym samym węźle są rozdzielane.
- Fotoradary na węzłach OSM korzystają z kierunku i powiązania z drogą. Relacje pomiarów korzystają z punktów `from` i `to`; ostrzeżenie jest liczone względem miejsca pomiaru, nawet gdy urządzenie stoi obok jezdni.
- Drogi bez oznaczonego limitu prędkości także uczestniczą w dopasowaniu. Dzięki temu droga serwisowa nie przejmuje ostrzeżenia z pobliskiej drogi ekspresowej.
- Dane drogowe trasy są pobierane odcinkami po około 40 km (`RoadDataSections`): najpierw zapisane na urządzeniu, potem najbliższe przed kierowcą. Pobrany odcinek w zasięgu 60 km od kierowcy od razu pojawia się w nawigacji, a dalsze razem na końcu. Podział liczony jest od celu, więc po objeździe dalsza część trasy trafia na te same, zapisane odcinki. Dwa błędy z rzędu przerywają pobieranie; po minucie aplikacja prosi tylko o brakujące odcinki.
- Zgodność geometrii sprawdzana jest również przed i za punktem. Trasa przecinająca drogę nie przejmuje jej znaków. Bliższa, inna droga wyklucza dopasowanie do sąsiedniej jezdni.
- CANARD dostarcza lokalizacje oraz końce pomiarów, ale nie udokumentowany kierunek pomiaru. Sam punkt w pobliżu trasy nie wystarcza. Brak potwierdzonej drogi lub kierunku pozostawia punkt w trybie przeglądania bez ostrzeżenia podczas jazdy. Aplikacja nie zakłada pomiaru w obu kierunkach.
- Odcinkowy pomiar otrzymuje początek i koniec według kierunku przejazdu. Podróż rozpoczęta wewnątrz pomiaru zachowuje jego koniec, jeśli wspólna geometria i kierunek drogi potwierdzają odcinek.
- Starszy bufor danych trasy jest odświeżany: klucz pamięci podręcznej ma wersję `road-safety-v7`.

Głos, limit prędkości i wykrywanie dojazdu podczas prowadzenia wymagają świeżego GPS, pewnego dopasowania do bieżącej trasy i zgodnego kierunku ruchu. Jeśli dostępne są geometrie dróg, sprawdzana jest także droga pod rzeczywistą pozycją GPS. Niepewne dopasowanie, jazda inną drogą lub przeciwny kierunek wstrzymują te ostrzeżenia. Panel i oznaczenia mapy korzystają z tego samego sprawdzenia, ale znoszą krótkie przerwy opisane niżej.

## Ciągłość znaków podczas jazdy

- OSM dzieli jedną ulicę na wiele odcinków, a każda przecznica ma z nią wspólny punkt. `RoadAlertRoadResolver.driverRoad` pomija drogi poprzeczne i uznaje odcinki stykające się w pobliżu za tę samą drogę. Równoległa jezdnia lub droga serwisowa nadal oznacza wątpliwość.
- `RouteAlertVisibility` utrzymuje znaki, ostrzeżenia w panelu i miejsca na mapie jeszcze przez 12 sekund lub 60 metrów od ostatniej potwierdzonej pozycji. Jeden słabszy odczyt GPS nie usuwa więc wszystkich znaków, a postój bez nowych odczytów ich nie gasi.
- Po zmianie trasy znaki do 6 km od auta są od razu dopasowywane do nowej trasy i pozostają do czasu pobrania nowych danych. Nieudane pobieranie ich nie usuwa. To samo dotyczy limitów prędkości w okolicy oraz utrudnień i zmierzonych prędkości na wspólnych odcinkach; ich czas pomiaru się nie zmienia.
- Znak widoczny na mapie znika dopiero 15 m za autem, a widoczna pinezka ustępuje innej dopiero przy odstępie poniżej 30 punktów (nowa potrzebuje 44).

## Priorytety podczas jazdy

Najwyższy priorytet mają zamknięcia i wypadki, następnie STOP, pierwszeństwo, zakaz wjazdu, ograniczenia pojazdu i zmiany limitu, potem pomiary i pozostałe istotne zdarzenia. Odległość ostrzeżenia zależy od aktualnej prędkości. Panel i głos korzystają z tej samej listy nadchodzących alertów.

Limit ze znaku nie obowiązuje przed jego minięciem. Potwierdzony B-33 po minięciu przejmuje stały HUD na tej samej drodze. B-34, koniec zakazów i późniejsza strefa kończą używanie poprzedniego znaku; dalszy limit pochodzi z danych drogi. Kody ze wskazanym parametrem, np. `PL:B-33[70]`, są odczytywane. Wejście do strefy wyświetla komunikat przez około trzy sekundy. Ograniczenie prędkości i wskazanie jej przekroczenia pozostają w dotychczasowym HUD.

Oznaczenia podczas jazdy nie tworzą stosu ikon w jednym miejscu. Wygrywa priorytet zdarzenia, a pozycja pojazdu, następny manewr i cel mają zarezerwowane miejsce. Podczas przeglądania pozostają rozwijane grupy punktów drogowych.

## Miejsca i tryby mapy

| Tryb | Zasada |
| --- | --- |
| Przeglądanie | Kategorie użytkownika, widoczność według ważności i wolnego miejsca |
| Podgląd trasy | Paliwo, ładowanie i parkingi w początkowym korytarzu trasy, do 20 km |
| Prowadzenie samochodu | Paliwo, ładowanie i parkingi w najbliższych 5 km korytarza trasy; ważne ostrzeżenia przed pojazdem |
| Dojazd do celu | Parkingi i ładowarki według istniejącego kontekstu dojazdu |

W przeglądaniu pierwsze miejsca pojawiają się od zoomu 13, a ich liczba zależy od wolnego miejsca na ekranie: [odstępy i liczba miejsc](OTOCZENIE_MAPY.md#odstępy-i-liczba-miejsc). Przy trasie paliwo i ładowarki są widoczne od zoomu 12, a parkingi od 13. Logotypy sklepów pojawiają się od zoomu 17.

Korytarz POI służy prezentacji. Dostępność wjazdu i koszt objazdu ustala router z rzeczywistymi punktami dostępu. Dotychczasowy panel miejsca zachowuje dostępne szczegóły, zapisywanie miejsca i dodawanie postoju. Brak godzin otwarcia, oceny lub innej informacji nie jest uzupełniany fikcyjną wartością.

Skróty jazdy obejmują paliwo, parking, EV i MOP. MOP wyszukuje obiekty OSM `highway=services` oraz `highway=rest_area`. Pozostałe kategorie nadal można wybrać w panelu wyszukiwania. Ranking po drodze korzysta z rzeczywistego dodatkowego czasu dojazdu dla maksymalnie 25 kandydatów. Wariant z macierzą tras zachowuje także obliczony czas i dystans dojazdu. Wyniki bez wyceny objazdu mają jawny stan niedostępnej wyceny.

## Szczegóły drogowe

W ustawieniach mapy sekcja „Szczegóły drogowe” udostępnia znaki, sygnalizację, kamery, ograniczenia wysokości i masy, zakazy dla ciężarówek, przejścia dla pieszych, progi i przejazdy kolejowe. Szczegóły są wyświetlane przy zoomie 17+, a pomiary od zoomu 12. Podczas prowadzenia punkty z przeglądania ustępują ostrzeżeniom dopasowanym do trasy. Przełączniki mapy i ustawienia głosu zachowują osobne działanie.

Od iOS **1.1.205 (207)** przejścia i progi z OSM nie mają pinezek. `MapCrosswalkRenderer` maluje je na jezdni od zoomu 17, razem z przejściami z kafli Planet:

- Punkt OSM bliżej niż 3 m od namalowanego przejścia jest jego powtórzeniem. Na wyniesionym przejściu widać zebrę, a nie próg.
- Kierunek pochodzi z osi jezdni w odległości do 4 m. Punkt bez jednoznacznego kierunku nie jest malowany.
- Miejsca `crossing=unmarked`, `crossing=no` i `crossing:markings=no` nie dostają pasów ani pinezki.
- Przejście z sygnalizacją dostaje pasy i zachowuje symbol świateł.
- Na mapie satelitarnej pasy widać na zdjęciu. Bez skonfigurowanego Planet v4 mapa nie zna osi jezdni, więc pozostają pinezki.
- Podczas prowadzenia punkty OSM z przeglądania nie są pobierane; widać wtedy przejścia z kafli Planet.

Nie ma danych o aktualnym kolorze świateł. Ograniczenia wysokości i masy są informacją o drodze; nie stanowią gwarancji trasy dopuszczalnej dla kampera lub ciężarówki. Proponowane w opisie przyszłe profile wymiarów pojazdu wymagają obsługi takich ograniczeń w routerze. Obecne zmiany nie deklarują tej nieistniejącej funkcji.

## Wygląd znaków

Od iOS **1.1.202 (204)** każdy znak ma jeden opis w `RoadSignArtwork`. Korzystają z niego
znaczniki mapy, tarcze 3D i ostrzeżenie podczas jazdy.

![Znaki i przystanki: wcześniej i teraz, w dzień i w nocy](images/signs-and-stops-preview.png)

Podgląd powstał poza aplikacją. Znaki „teraz” wyrysował kod Swift, a przystanki i wersję „wcześniej”
odtworzono według wymiarów i kolorów z kodu, z symbolami Maki (CC0) w miejscu SF Symbols.
Nie jest to zrzut z iPhone'a.

| Grupa | Rozpoznawane kody |
| --- | --- |
| Ostrzegawcze | A-1, A-2, A-7, A-9, A-10, A-11, A-11a, A-12a, A-14, A-16, A-17, A-24, A-29; pozostałe nazwane znaki A mają żółty trójkąt z wykrzyknikiem |
| Zakazu | B-1, B-2, B-3, B-5, B-16, B-18, B-20, B-21, B-22, B-23, B-25, B-27, B-33, B-34, B-35, B-36, B-42, B-43, B-44 |
| Nakazu | C-1 do C-5, C-9, C-10, C-12, C-13, C-16 |
| Informacyjne | D-1, D-2, D-3, D-4a, D-6, D-7, D-9, D-15, D-17, D-18, D-40 do D-43, D-51, D-51a, D-51b |
| Przejazdy | G-3, G-4 |

- Kod odczytuje jedno miejsce, `RoadSignSymbol(code:)`, dla trasy i dla przeglądania mapy. Kod
  innego kraju nie otrzymuje polskiego rysunku, tylko neutralną tablicę.
- Piktogramy są uproszczone, aby pozostały czytelne przy 24–30 punktach. Nie są wzorem z rozporządzenia.
- Znaki z jednego miejsca stoją jeden pod drugim: najwyżej dwa, od najważniejszego dla kierowcy.
  Licznik „+N” oznacza pozostałe punkty grupy, a dymek wymienia nazwy znaków.
- Znaki łączą się tylko wtedy, gdy ich tarcze by się zasłaniały (`MapMarkerGrouping`). Grupa stoi w miejscu
  najważniejszego znaku, a nie w średniej pozycji. Fotoradary i zdarzenia nie znikają pod licznikiem znaków;
  rodzaje łączą się dopiero w przeglądzie poniżej zoomu 13,2.
- Odległości mają jeden zapis (`PolishRegionalFormat.distance`): do 100 m co metr, dalej co 10 m, od kilometra „1,2 km”.
- Obraz znaku powstaje raz i jest współdzielony (`RoadSignImages`).
- Sygnalizator oznacza położenie świateł, a nie ich aktualny kolor.

## Weryfikacja krytyczna

`RoutingCriticalTests` obejmuje pomiary i znaki na równoległych drogach, przeciwny kierunek, brak danych kierunku, rozpoczęcie podróży w odcinku pomiarowym, niepewny i nieaktualny GPS oraz zmianę limitu dopiero po minięciu znaku. Nie dodano testów pojedynczych zmian układu ani przełączników.
