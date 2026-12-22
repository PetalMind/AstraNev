# Znaki, ostrzeżenia i POI w aplikacji iOS

Znaki drogowe, zdarzenia drogowe i miejsca mają osobne źródła danych. Wspólna polityka `MapDisplayPriorityEngine` ustala ich znaczenie podczas jazdy oraz progi zbliżenia mapy. Obiekt staje się ostrzeżeniem dopiero po przypisaniu do drogi i kierunku aktywnej trasy.

## Droga i kierunek ostrzeżenia

- Znaki OSM zachowują geometrię drogi, identyfikator drogi i oznaczony kierunek. Znaki `traffic_sign:forward` i `traffic_sign:backward` na tym samym węźle są rozdzielane.
- Fotoradary na węzłach OSM korzystają z kierunku i powiązania z drogą. Relacje pomiarów korzystają z punktów `from` i `to`; ostrzeżenie jest liczone względem miejsca pomiaru, nawet gdy urządzenie stoi obok jezdni.
- Drogi bez oznaczonego limitu prędkości także uczestniczą w dopasowaniu. Dzięki temu droga serwisowa nie przejmuje ostrzeżenia z pobliskiej drogi ekspresowej.
- Zgodność geometrii sprawdzana jest również przed i za punktem. Trasa przecinająca drogę nie przejmuje jej znaków. Bliższa, inna droga wyklucza dopasowanie do sąsiedniej jezdni.
- CANARD dostarcza lokalizacje oraz końce pomiarów, ale nie udokumentowany kierunek pomiaru. Sam punkt w pobliżu trasy nie wystarcza. Brak potwierdzonej drogi lub kierunku pozostawia punkt w trybie przeglądania bez ostrzeżenia podczas jazdy. Aplikacja nie zakłada pomiaru w obu kierunkach.
- Odcinkowy pomiar otrzymuje początek i koniec według kierunku przejazdu. Podróż rozpoczęta wewnątrz pomiaru zachowuje jego koniec, jeśli wspólna geometria i kierunek drogi potwierdzają odcinek.
- Starszy bufor danych trasy jest odświeżany: klucz pamięci podręcznej ma wersję `road-safety-v7`.

Panel, oznaczenia mapy i głos podczas prowadzenia wymagają świeżego GPS, pewnego dopasowania do bieżącej trasy i zgodnego kierunku ruchu. Jeśli dostępne są geometrie dróg, sprawdzana jest także droga pod rzeczywistą pozycją GPS. Niepewne dopasowanie, jazda inną drogą lub przeciwny kierunek wstrzymują te ostrzeżenia.

## Priorytety podczas jazdy

Najwyższy priorytet mają zamknięcia i wypadki, następnie STOP, pierwszeństwo, zakaz wjazdu, ograniczenia pojazdu i zmiany limitu, potem pomiary i pozostałe istotne zdarzenia. Odległość ostrzeżenia zależy od aktualnej prędkości. Panel i głos korzystają z tej samej listy nadchodzących alertów.

Limit ze znaku nie obowiązuje przed jego minięciem. Potwierdzony B-33 po minięciu przejmuje stały HUD na tej samej drodze. B-34, koniec zakazów i późniejsza strefa kończą używanie poprzedniego znaku; dalszy limit pochodzi z danych drogi. Kody ze wskazanym parametrem, np. `PL:B-33[70]`, są odczytywane. Wejście do strefy wyświetla komunikat przez około trzy sekundy. Ograniczenie prędkości i wskazanie jej przekroczenia pozostają w dotychczasowym HUD.

Oznaczenia podczas jazdy nie tworzą stosu ikon w jednym miejscu. Wygrywa priorytet zdarzenia, a pozycja pojazdu, następny manewr i cel mają zarezerwowane miejsce. Podczas przeglądania pozostają rozwijane grupy punktów drogowych.

## Miejsca i tryby mapy

| Tryb | Zasada |
| --- | --- |
| Przeglądanie | Kategorie użytkownika, widoczność według zoomu, grupowanie ważnych POI przy zoomie 10–12 |
| Podgląd trasy | Paliwo, ładowanie i parkingi w początkowym korytarzu trasy, do 20 km |
| Prowadzenie samochodu | Najwyżej 3–4 miejsca wybrane według sytuacji na drodze; ważne ostrzeżenia przed pojazdem |
| Dojazd samochodem i przyjazd | Parkingi do 400 m od celu, a dla pojazdu ładowanego także ładowarka |
| Pieszo, rower, komunikacja | Kategorie danego sposobu podróży, bez ograniczenia do korytarza, aż do przyjazdu |

Przy zoomie poniżej 10 zwykłe POI są ukryte. Przy 10–12 pozostają ważne atrakcje i lotniska, od 12 paliwo i ładowarki, od 13 parkingi i noclegi, od 14 gastronomia, sklepy i zdrowie. Ranga dostawcy ogranicza liczbę obiektów przy oddaleniu. Grupę POI rozwija dotknięcie; przy dalszym zbliżeniu powracają pojedyncze symbole. Logotypy sklepów pojawiają się od zoomu 17. Kolizje zwykłych symboli uwzględniają priorytet kategorii.

## Miejsca podczas prowadzenia samochodu

Od iOS 1.1.190 aplikacja nie pokazuje wszystkich stacji, ładowarek i parkingów z korytarza trasy. `NavigationPOISelector` wybiera kilka z nich na podstawie sytuacji kierowcy.

### Porównanie z innymi nawigacjami

| Aplikacja | Co i kiedy pokazuje | Co przyjmujemy |
| --- | --- | --- |
| [Mapbox Navigation](https://docs.mapbox.com/map-styles/reference/navigation/) | Osobne tryby: zwykły, jazda bez celu, prowadzenie i przyjazd. W prowadzeniu najbardziej widoczne POI oraz paliwo, ładowanie i miejsca odpoczynku; osobny wybór paliwo / prąd | Tryby jazdy i dojazdu, wybór według napędu |
| [Google Maps](https://9to5google.com/2025/11/05/google-maps-landmark-navigation-gemini-lens/) | Punkt orientacyjny widoczny z ulicy, pokazywany na trasie przy zbliżaniu się do skrętu (wdrażane w USA) | Jeden punkt przy skręcie |
| [Waze](https://techcrunch.com/2018/03/28/waze-local/) | Pinezki firm blisko trasy, według źródeł najwyżej 3–4 naraz; [przy szybkiej jeździe mapa pokazuje mniej](https://www.waze.com/discuss/t/editing-places/380560) | Limit 3–4 i mniej przy dużej prędkości. Pełnoekranowych treści na postoju nie przyjmujemy |
| [Garmin Up Ahead](https://www8.garmin.com/manuals/webhelp/drivesmart55-65/EN-US/GUID-FE51C4B3-18C1-4988-AE67-F4F61D20CE02.html) | Miejsca przed pojazdem: jedzenie, paliwo, miejsca odpoczynku | Tylko miejsca przed pojazdem; na autostradzie także parkingi |
| [TomTom GO](https://download.tomtom.com/open/manuals/TomTom_GO_EXCLUSIVE/refman/TomTom-GO-EXCLUSIVE-EU-UM-en-gb.pdf) | Kategorie wybiera użytkownik, osobno dla mapy i paska trasy | Przełączniki kategorii mają pierwszeństwo |

Opis powstał 22 grudnia 2026 r. na podstawie wyników wyszukiwania i ich streszczeń, bez pełnej lektury stron i bez testów tych aplikacji w samochodzie. Dla Apple Maps i HERE nie znaleziono potwierdzonych zasad. Odległości i progi poniżej są decyzją NaviAstra, a nie wartościami tych producentów.

### Zasady wyboru

| Sytuacja | Co widać |
| --- | --- |
| Zwykła droga | Do 4 miejsc: paliwo lub ładowarki do 80 m od trasy, najwyżej po 2 z kategorii |
| Od 90 km/h | Do 3 miejsc |
| Autostrada, jednokierunkowa droga ekspresowa | Do 3 miejsc do 200 m od trasy, także parkingi; miejsca za pasem rozdziału są pomijane |
| Skręt lub rondo, 300 m albo 12 s wcześniej | Jeden nazwany punkt do 60 m od skrzyżowania. Pierwszeństwo mają stacje, markety, szpitale i zabytki, potem znane marki i pozostała gastronomia. Miejsca zasłaniające skrzyżowanie są ukryte |
| Ostatnie 1,5 km | Do 3 parkingów w promieniu 400 m od celu, od najbliższego. Dopiero potem inne miejsca |
| Mapa przesunięta ręcznie lub podgląd trasy | Do 12 miejsc na odcinku 20 km oraz parkingi przy celu |

Zasięg na zwykłej i szybkiej drodze odpowiada 90 sekundom jazdy, od 1 do 4 km. Miejsce znika po minięciu. Raz pokazane pozostaje widoczne przy hamowaniu i nie jest wypierane przez kolejne. Liczą się tylko miejsca w kadrze mapy. Ostatnie 500 m pokazuje parkingi i ładowarki bez punktów orientacyjnych.

Napęd pochodzi z planowania EV albo z wybranego pojazdu: spalinowy widzi stacje paliw, elektryczny ładowarki, hybryda plug-in i brak pojazdu obie kategorie. Kategoria wyłączona w ustawieniach pozostaje ukryta także jako punkt orientacyjny. Zamiast długiej nazwy mapa pokazuje markę, jeśli podają ją dane.

Chwilowa niepewność GPS nie usuwa miejsc; po 10 sekundach bez potwierdzonej pozycji na trasie znikają. Rodzaj drogi pochodzi z danych OSM trasy, a przy ich braku z limitu co najmniej 120 km/h. W Wielkiej Brytanii i Irlandii pomijanie miejsc za pasem rozdziału jest wyłączone.

Głos nie wymienia punktów orientacyjnych. Aplikacja nie wie, czy budynek rzeczywiście widać z drogi; ocenia rodzaj miejsca, nazwę i odległość od skrzyżowania.

Korytarz POI służy prezentacji. Dostępność wjazdu i koszt objazdu ustala router z rzeczywistymi punktami dostępu. Dotychczasowy panel miejsca zachowuje dostępne szczegóły, zapisywanie miejsca i dodawanie postoju. Brak godzin otwarcia, oceny lub innej informacji nie jest uzupełniany fikcyjną wartością.

Skróty jazdy obejmują paliwo, parking, EV i MOP. MOP wyszukuje obiekty OSM `highway=services` oraz `highway=rest_area`. Pozostałe kategorie nadal można wybrać w panelu wyszukiwania. Ranking po drodze korzysta z rzeczywistego dodatkowego czasu dojazdu dla maksymalnie 25 kandydatów. Wariant z macierzą tras zachowuje także obliczony czas i dystans dojazdu. Wyniki bez wyceny objazdu mają jawny stan niedostępnej wyceny.

## Szczegóły drogowe

W ustawieniach mapy sekcja „Szczegóły drogowe” udostępnia znaki, sygnalizację, kamery, ograniczenia wysokości i masy, zakazy dla ciężarówek, przejścia dla pieszych, progi i przejazdy kolejowe. Szczegóły są wyświetlane przy zoomie 17+, a pomiary od zoomu 12. Podczas prowadzenia punkty z przeglądania ustępują ostrzeżeniom dopasowanym do trasy. Przełączniki mapy i ustawienia głosu zachowują osobne działanie.

Nie ma danych o aktualnym kolorze świateł. Ograniczenia wysokości i masy są informacją o drodze; nie stanowią gwarancji trasy dopuszczalnej dla kampera lub ciężarówki. Proponowane w opisie przyszłe profile wymiarów pojazdu wymagają obsługi takich ograniczeń w routerze. Obecne zmiany nie deklarują tej nieistniejącej funkcji.

## Weryfikacja krytyczna

`RoutingCriticalTests` obejmuje pomiary i znaki na równoległych drogach, przeciwny kierunek, brak danych kierunku, rozpoczęcie podróży w odcinku pomiarowym, niepewny i nieaktualny GPS oraz zmianę limitu dopiero po minięciu znaku. Nie dodano testów pojedynczych zmian układu ani przełączników.

Wybór miejsc podczas jazdy sprawdzono poza repozytorium, uruchamiając `NavigationPOISelection.swift` w Swift 6.2: miasto, skręt, autostrada, dojazd, hamowanie, minięcie i przejazd obok 400 losowych punktów. Nie wykonano kompilacji iOS ani próby na urządzeniu.
