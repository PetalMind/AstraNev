# Jak NaviAstra wyznacza trasę

Aktualizacja iOS 1.1.157 (159): bieżące zasady rankingu, personalizacji, ruchu, EV i komunikacji opisuje [ROUTING_IMPROVEMENTS.md](ROUTING_IMPROVEMENTS.md). W tych obszarach zastępuje wcześniejsze zasady opisane poniżej.

## Odległości i wyszukiwanie w iOS 1.1.139 (141)

Aktywny interfejs i widżet prezentują odległości wyznaczonych tras po drogach i ścieżkach dla wybranego środka transportu oraz rzeczywiście przejechane odcinki. Geometria prosta służy wewnętrznie obszarowi zapytania, dopasowaniu rekordów/GPS i deduplikacji. Nie jest zastępczym dystansem ani rankingiem dojazdu. Brak macierzy lub drogi daje stan obliczania/niedostępności, bez podstawienia 0 m lub czasu z prostej. Geokoder nie prezentuje odległości od wskazanego punktu, a promień zapytania nie udaje drogi do miejsca.

Wyszukiwanie marek i kategorii rozpoczyna macierz po pierwszych wynikach, z opóźnieniem scalającym 150 ms, równolegle do pozostałych źródeł. Jedna macierz obejmuje do 16 kandydatów; lista pokazuje 8, a późniejsze odpowiedzi dodają tylko nowe cele. Błędy nie uruchamiają kaskady pełnych tras dla każdego wiersza. Kolejność przed poznaniem drogi jest tekstowa, potem uwzględnia prawidłowy czas i dystans trasy. Limit czasu Overpass obejmuje transport i serwery zapasowe. ETA ulubionych i pobliskich miejsc respektuje wybrany tryb; zmiana pozycji lub trybu unieważnia stare wyniki.

Komunikacja nie zastępuje brakującej odległości linią pomiędzy przystankami. Nierozwiązane dojście nie służy obliczaniu metrów/minut ani rysowaniu schematu Live Activity. Prawidłowe odległości dostawcy pozostają zachowane. Wyszukiwanie przystanków bez macierzy jest tekstowe w wybranym obszarze; feed mapy nie wybiera automatycznie „najbliższego” przystanku w linii prostej. Warianty EV przechodzą końcowe wyznaczenie i walidację prawdziwej trasy; usunięto przeliczanie bocznego odsunięcia ładowarki na rzekome sekundy.

Szczegółową dokumentację trybu samochodowego — podstawy wyboru drogi, uwzględniane dane, ETA, objazdy, EV i ograniczenia — zawiera [CAR_ROUTING.md](CAR_ROUTING.md).

Stan dokumentacji samochodowej: 5 października 2026, wersja 1.1.48. Szczegóły rankingu, dopasowania zdarzeń i podejść do znaków opisano w CAR_ROUTING.md.

Ten dokument opisuje bieżącą implementację routingu. Głównym koordynatorem jest `NavigationSession`; dostawcy obliczają trasy drogowe oraz połączenia komunikacją publiczną. Mapa prezentuje otrzymaną geometrię i widoczne przystanki.

## W skrócie

- Początek trasy to ręcznie wybrany punkt albo ostatnia zaakceptowana pozycja GPS. Cel pochodzi z wyszukiwania, mapy albo wybranego miejsca.
- Wybrany tryb transportu decyduje o silniku: Valhalla dla samochodu, marszu i roweru; Transitous dla komunikacji publicznej.
- Dla tras drogowych warianty zwraca serwer Valhalla. Podczas nawigacji porównanie z danymi TomTom może zaproponować szybszy wariant, a zmianę potwierdza kierowca; serwer Valhalla nadal dostarcza geometrię i podstawowe czasy.
- Transitous wyznacza połączenia w regionach objętych jego feedami. Pokrycie zależy od dostępnych danych, a rzeczywiste pozycje pojazdów są obecnie dostępne wyłącznie z feedu MPK Łódź.
- Dane TomTom wpływają na pozostały czas i wybór wśród wariantów Valhalli. Zdarzenie zamknięcia jest rozpoznawane po polu kategorii, a nie po tekście opisu.

## Przebieg obliczenia

1. `NavigationSession.planRoute()` wymaga wybranego celu i dostępnego początku trasy. Gdy nie ma zaakceptowanej pozycji, nie zaczyna obliczeń.
2. `preview()` rozwiązuje ręcznie wybrany początek lub bierze bieżące współrzędne GPS, ustawia status obliczania i wywołuje `calculateRoutes()`.
3. `calculateRoutes()` przekazuje żądanie do dostawcy zależnie od trybu podróży.
4. Po otrzymaniu niepustej listy tras pierwszy element staje się początkowo wybraną trasą, a cała lista pozostaje dostępna jako warianty. Podczas jazdy traffic może zmienić wybór wśród tych wariantów.
5. Zmiana celu, przystanku pośredniego albo trybu wywołuje kolejne obliczenie. Identyfikator żądania zapobiega nadpisaniu nowszego podglądu spóźnioną odpowiedzią.

Pozycje GPS przechodzą przez `LocationFilter`. Akceptowane są pomiary z dokładnością poziomą do 70 m, nie starsze niż 15 sekund ani pochodzące z przyszłości o więcej niż 15 sekund. Kolejny pomiar musi mieć późniejszy czas. Granica prędkości skoku zależy od trybu: 10 m/s pieszo, 40 m/s rowerem, 75 m/s samochodem oraz 90 m/s komunikacją miejską. Dopiero zaakceptowany pomiar aktualizuje początek trasy i postęp nawigacji.

## Opisy wariantów w podglądzie iOS

Od wersji 1.1.97 (build 99) karta wybranego wariantu oraz rozwinięta lista tras pokazują cechy porównane z pozostałymi dostępnymi wariantami. Rozwinięta karta wyjaśnia podstawę oceny; opisy są też dostępne dla VoiceOver.

- **Najszybszy** — najkrótszy szacowany czas widoczny w podglądzie, łącznie z zaplanowanymi postojami EV.
- **Najkrótszy** — najmniejszy dystans.
- **Najwygodniejszy** dla samochodu — najlepsza ocena istniejącego profilu wygodnego na podstawie czasu z podglądu, dystansu i kosztu manewrów. Koszt manewru wynosi 45 dla zawracania, 18 dla ostrego skrętu, 8 dla zwykłego skrętu lub wjazdu na rondo i 4 dla łagodnego skrętu, zmiany pasa kierunkowego, rampy, zjazdu lub włączenia do ruchu. Nawierzchnia jest porównywana wyłącznie przy kompletnych danych dla wszystkich wariantów; nierówne odcinki otrzymują wagę 30 na kilometr. Etykieta wymaga rzeczywistej różnicy w koszcie manewrów lub nawierzchni.
- **Zrównoważony** dla samochodu — najlepsza ocena istniejącego profilu zrównoważonego, z większą wagą czasu niż w profilu wygodnym. Obie oceny pomijają pokrycie ruchem, ponieważ podgląd nie ma porównywalnych pomiarów dla każdej alternatywy.
- **Najmniej przesiadek**, **Najmniej pieszo**, **Najwcześniej u celu** dla komunikacji — odpowiednio najmniejsza liczba przesiadek, najkrótszy planowany czas dojścia oraz najwcześniejsza godzina przyjazdu. Krótsza podróż i wcześniejszy przyjazd to osobne cechy, ponieważ połączenia mogą odjeżdżać o różnych porach.
- **Najwygodniejszy** dla komunikacji — najmniejsza suma: 720 × liczba przesiadek + 1,9 × czas dojścia + 0,15 × czas oczekiwania + 0,45 × czas całej podróży. Czasy są wyrażone w sekundach. Jest to porównanie planu podróży, bez oceny miejsc siedzących, zatłoczenia czy dostępności parkingu.

Jedna trasa może mieć kilka cech. Remis otrzymuje wspólną etykietę; wybór karty i kolejność wyników nie rozstrzygają oceny. Brakujące lub niepoprawne dane wyłączają dane porównanie dla całego zestawu. Jednakowy wynik wszystkich wariantów nie otrzymuje etykiety porównawczej. Minimalna różnica to sekunda dla czasu, metr dla dystansu, przesiadka dla ich liczby oraz minuta dla dojścia i przyjazdu. Gdy dostępna jest tylko jedna trasa, karta wyjaśnia brak innych wariantów do porównania.

Te opisy dotyczą otrzymanych wariantów. Nie zmieniają wyznaczania, kolejności, personalizacji, wybranej trasy ani ETA. Nie oceniają marszu lub roweru jako wygodniejszych na podstawie samej liczby skrętów; dla tych trybów opisują czas i dystans. Karta w mniejszym panelu pokazuje dwie najważniejsze cechy; rozwinięta lista i VoiceOver przedstawiają wszystkie.

## Trasy samochodem, pieszo i rowerem

`ValhallaRouteProvider` wysyła żądania HTTPS `POST /route` oraz `POST /sources_to_targets` dla macierzy dojść pieszych. Przekazuje:

- współrzędne początku, celu oraz przystanków pośrednich w podanej kolejności;
- profil kosztowania: `auto`, `pedestrian` albo `bicycle`;
- jednostki kilometrów, język instrukcji `pl-PL`, żądanie wskazówek pasów ruchu oraz prośbę o dwie alternatywy przy dwóch punktach. Valhalla nie obsługuje alternatyw wielopunktowych.

Od wersji 1.1.54 przy wyjeździe „Teraz” i bez przystanków aplikacja przekazuje `prioritize_bidirectional = true`, zachowując `date_time.type = 0`. Domyślny algorytm zależny od czasu zwraca tylko jedną trasę; algorytm dwukierunkowy umożliwia alternatywy i przelicza ich ETA z uwzględnieniem czasu. Podczas szukania przebiegu nie aktualizuje czasu i prędkości na kolejnych odcinkach. Wyjazd i przyjazd na wskazaną godzinę zachowują algorytmy zależne od czasu, więc alternatywy mogą być niedostępne. Serwer nie gwarantuje określonej liczby wariantów.

Odpowiedź może więc zawierać trasę podstawową i do dwóch alternatyw. Dostawca dekoduje geometrię polyline6, instrukcje manewrów, dystans i czas z podsumowania Valhalli. Dla samochodu sortuje warianty według czasu bazowego i kosztu dystansu. Zwraca je od razu po odpowiedzi Valhalli, bez oczekiwania na dodatkowe zapytanie Overpass o światła. Inne profile zachowują kolejność serwera. W podglądzie `NavigationSession` wybiera `routes.first`; użytkownik może wybrać inny wariant. W trakcie jazdy TomTom może zmienić wybrany wariant po porównaniu opóźnień i zamknięć na tych trasach.

Dla wybranego POI `POIAccessResolver` przed żądaniem trasy pobiera z Overpass parkingi, główne wejścia i drogi do 250 m od miejsca. Samochód dostaje najlepiej powiązany punkt drogi serwisowej wewnątrz parkingu, a pieszy, rowerzysta i transport publiczny — `entrance=main`, gdy taki punkt jest opisany; w przeciwnym razie resolver wybiera najbliższą drogę dostępną dla danego trybu. Ocena parkingu uwzględnia geometrię budynku, odległość od głównego wejścia, zgodność nazwy/marki i dostęp dla klientów; wjazdy prywatne i strefy dostaw są pomijane. Wybrany punkt i poziom pewności są osobne od współrzędnych POI używanych do etykiety i karty miejsca. Jeśli OSM nie zwróci wiarygodnego punktu albo Overpass jest niedostępny, NaviAstra kontynuuje trasę, wysyłając do Valhalli oryginalną współrzędną POI; Valhalla może wtedy przypiąć cel do pobliskiej krawędzi sieci drogowej, co nie zawsze wskaże właściwy parking lub wejście. Wynik resolvera jest cache'owany lokalnie przez 6 godzin.

### Ścieżki rowerowe na mapie

Menu warstw mapy włącza dodatkową warstwę geometrii z OpenStreetMap. Skonfigurowany serwer Overpass dostaje zapytanie tylko dla zbliżonego widoku mapy. Warstwa obejmuje osobne drogi `highway=cycleway` i ścieżki `highway=path` oznaczone `bicycle=designated`; nie wyciąga osobnych linii z tagów pasa `cycleway=*` na jezdni. Wyniki są cache'owane w pamięci przez 30 minut i usuwane przy wyłączeniu warstwy lub oddaleniu poza obsługiwany zakres. Aby utrzymać rendering responsywnym, pokazuje najwyżej 3000 odcinków z jednego zapytania; menu sygnalizuje, gdy lista została ograniczona, i pokazuje osobne stany ładowania, pustego wyniku, zbyt małego zbliżenia oraz niedostępności API. Atrybucja prowadzi do strony praw autorskich OpenStreetMap.

Warstwa opisuje infrastrukturę z OSM, a nie wyznaczoną trasę. Trasę rowerową nadal oblicza skonfigurowany serwer Valhalla z profilem `bicycle`, wykorzystując swój graf i reguły dostępu. Widoczne ścieżki mogą być niekompletne lub nieaktualne, a publiczny Overpass może być niedostępny albo limitować zapytania.

Domyślny publiczny host `valhalla1.openstreetmap.de` jest objęty lokalną bramką, która przepuszcza najwyżej jedno żądanie co 1,1 sekundy; równoległe zadania aplikacji nadal czekają w tej bramce. Własny adres HTTPS można ustawić w sekcji „Serwer Valhalla” w ustawieniach. Dla innego hosta klient nie dodaje tego odstępu, więc jego wydajność zależy od zasobów i limitów skonfigurowanej instancji.

### Preferencje samochodowe

Dla profilu samochodowego ustawienia są przesyłane jako opcje kosztowania Valhalli:

| Ustawienie | Przekazywana opcja |
|---|---|
| Unikaj dróg płatnych | `use_tolls = 0` |
| Unikaj autostrad | `use_highways = 0` |
| Unikaj promów | `use_ferry = 0` |
| Unikaj dróg gruntowych | `exclude_unpaved = true` |

Te ustawienia aplikacja przekazuje wyłącznie dla samochodu. Unikanie autostrad, opłat i promów jest preferencją, bez gwarancji całkowitego wykluczenia; interfejs wyjaśnia to ograniczenie. Faktyczny wariant nadal zależy od grafu dróg i interpretacji opcji przez używany serwer. Współrzędne omijanych punktów są przekazywane przy automatycznym omijaniu wykrytego zamknięcia.

### Przystanki pośrednie

Można dodać do ośmiu przystanków. Zwykłe wyznaczanie trasy zachowuje ich bieżącą kolejność. Dla samochodu, marszu i roweru dostępna jest osobna optymalizacja kolejności przez endpoint Valhalli `/optimized_route`. Aplikacja sprawdza długość zwróconej listy, zakres indeksów, generację zapytania oraz niezmienność celu, punktów i preferencji, po czym zmienia kolejność punktów i ponownie liczy trasę. Zmiana planu anuluje poprzednie zapytania drogowe; resolver POI zapisuje cele dojazdu tylko dla aktualnego zapytania. Przy wiarygodnym GPS i kursie aktualny kierunek pojazdu trafia do Valhalli.

Od wersji 1.1.188 (190) usunięcie lub przestawienie przystanku podczas prowadzenia przelicza trasę od bieżącej pozycji. Zmiana preferencji ponawia także obliczenie w toku lub zakończone błędem. Przy chwilowym braku świeżego GPS podgląd może użyć ostatniej pozycji sprzed najwyżej 120 s o dokładności do 150 m. Komunikaty błędów pochodzą z `RoutingErrorMessage`: są po polsku i nie zawierają kodów HTTP ani tekstu serwera.

Od wersji 1.1.190 (192) aplikacja pilnuje limitu publicznej Valhalli: najwyżej 100 wierzchołków we wszystkich `exclude_polygons` razem, licząc punkt zamykający każdy obszar (przekroczenie daje błąd 176 i odrzucenie całego zapytania). Zamknięcie zajmuje pięć wierzchołków na każdy odcinek geometrii, więc limit wyczerpuje już 21 odcinków. Gdy zamknięcia i obszary użytkownika go przekraczają albo serwer zwróci błąd 167 lub 176, aplikacja pyta o trasę bez zamknięć, a jeśli ta przecina któreś z nich, ponawia zapytanie z krótkimi barierami w miejscach przecięcia. Każdą trasę sprawdza lokalnie względem pełnej geometrii wszystkich zamknięć.

## Komunikacja publiczna

Szczegóły źródeł, endpointów, wyszukiwania, tablic odjazdów, danych mapy, cache i ograniczeń zasięgu opisuje [docs/TRANSIT_ROUTING.md](TRANSIT_ROUTING.md). W skrócie: `TransitousRouteProvider` planuje podróż dla współrzędnych GPS i celu, a `TransitousTransitDataProvider` obsługuje wyszukiwanie przystanków, rozkłady, alerty i przystanki mapy. Działa to w regionach objętych Transitous; Łódź nie jest granicą planowania.

Lokalne indeksy GTFS pozostają źródłem uzupełniającego wyszukiwania i lokalnych szczegółów. Feed pozycji pojazdów MPK jest niezależny od globalnego routingu i ograniczony do jego zasięgu. Aplikacja nie wyświetla pozycji pojazdu tam, gdzie nie ma odpowiedniego feedu.

## Szczegóły parkingu

Karta parkingu dociąga z OpenStreetMap status opłat (`fee` i `fee:conditional`), opis taryfy (`charge` i `charge:conditional`), godziny (`opening_hours`), limit postoju (`maxstay` i `maxstay:conditional`), dostęp (`access`) oraz pojemność (`capacity`). Proste zasady darmowego czasu w warunku postoju są pokazywane dodatkowo w minutach lub godzinach; treść warunku jest pokazywana po polsku. Dla tagów `parking:left/right/both:*`, `parking:condition:*` i `parking:lane:*` karta pokazuje osobne warunki stron ulicy.

Brak tagu `fee` jest prezentowany jako brak danych, nie jako parking bezpłatny. Pojemność oznacza łączną liczbę miejsc, jeśli została opisana; OSM nie dostarcza NaviAstra bieżącej liczby wolnych miejsc. Obecnie aplikacja korzysta tu z OSM i nie pobiera miejskich taryf ani dostępności na żywo od zewnętrznego operatora. Dane są prezentowane w karcie POI i w podpowiedzi [parkingu przy celu](PLACES.md#parking-przy-celu), a nie jako kolorowa warstwa zajętości lub zasad na geometrii ulic.

## Planowanie ładowania EV

Planner sprawdza maksymalnie trzy trasy bazowe. Każdy wariant mieszczący się w dostępnym zasięgu jest oceniany oddzielnie. Dla dłuższych tras szuka stacji w korytarzu trzech kilometrów i wykonuje ograniczone wyszukiwanie kilku sekwencji postojów w grafie stacji. Wyszukiwanie i końcowa kontrola używają wspólnego marginesu 20 procent zasięgu.

Do trzech zestawów stacji dla każdej trasy trafia do rzeczywistego trasowania; po wyznaczeniu dojazdu planner ponownie sprawdza każdy odcinek energetyczny. Niewykonalny zestaw nie przerywa sprawdzania pozostałych. Ranking porównuje czas jazdy wraz z postojami. To wyszukiwanie ograniczone, bez gwarancji globalnego optimum.

Szacunek ładowania uwzględnia ograniczenie mocy samochodu, ogólny spadek mocy przy wyższym SOC i pięć minut obsługi postoju. Współczynniki 0,85 / 0,65 / 0,35 dla zakresów SOC do 60 / 80 / 100 procent są konserwatywną heurystyką, nie krzywą konkretnego samochodu. Zużycie energii nadal pochodzi z konfiguracji użytkownika. Brak danych o pogodzie, rzeczywistym SOC, kolejce i aktualnej dostępności nie jest zastępowany wymyśloną telemetrią.

## Postęp, ruch i ponowne wyznaczanie

Podczas nawigacji `MapMatcher` ocenia kandydackie odcinki geometrii według odległości, kursu, prędkości, dokładności GPS i ciągłości postępu od poprzedniego pomiaru. Najlepsze dopasowanie zasila postęp, następny manewr i dystans do celu.

- Dla tras samochodowych, pieszych i rowerowych ponowne wyznaczanie rozpoczyna się, gdy confidence spadnie poniżej `0,25` przez co najmniej dwie sekundy, przy dokładności GPS nie gorszej niż 45 m i odległości od trasy większej niż `max(40 m, 1,5 × dokładność GPS)`. Między automatycznymi próbami musi minąć co najmniej 20 sekund. Słaby pomiar nie wywołuje pochopnego reroutingu.
- Przy przeliczeniu pozostają nieodwiedzone przystanki pośrednie i ładowania. Są wybierane, jeśli leżą ponad 50 m przed aktualnym postępem na poprzedniej geometrii, a następnie sortowane wzdłuż tej geometrii.
- Kafelki przepływu i zdarzeń TomTom Orbis rysują ruch w bieżącym widoku mapy. Podczas prowadzenia raster ustępuje miejsca trasie, a własne znaczniki pokazują dopasowane zdarzenia do 12 km przed kierowcą. Osobny pomiar Flow Segment Data opisuje drogę najbliższą GPS, a zdarzenia w promieniu około 3,5 km zasilają pobliskie znaczniki.
- `RouteTrafficMonitor` wybiera pozostały odcinek o horyzoncie do 25 minut, z limitem zależnym od średniej prędkości (18 km dla ruchu miejskiego, 35 km dla dróg krajowych i 100 km dla szybkich tras). Orbis pobiera zdarzenia wzdłuż korytarza. Dopasowanie wymaga ciągłego wspólnego odcinka i zgodności osi drogi do 30°, z tolerancją 10 m dla zamknięć i 20 m dla innych zdarzeń. Punktowe zamknięcia bez odcinka nie uruchamiają objazdu. Wyniki odświeżają ETA i wybór wariantu, a dopasowane zamknięcia przed kierowcą uruchamiają trasę omijającą.
- Odświeżanie danych pobliskich odbywa się co 120 s poza nawigacją i co 60 s podczas jazdy. Dla zdarzeń do 10 km skraca się do 30 s, a dla zamknięcia do 3 km do 20 s. Po przeliczeniu trasy pobieranie korytarza rusza ponownie od razu.
- Aplikacja nie zapisuje feedu TomTom do kafli live traffic Valhalli. Wybór ruchowy działa na wariantach zwróconych przez skonfigurowany serwer; pełna optymalizacja drogi wymaga serwera Valhalla z aktualnymi kaflami ruchu.
- Połączenia MPK korzystają z osobnego śledzenia etapu podróży i danych realtime.

## ETA i ruch

`NavigationRoute.travelSegments` przechowuje czasy manewrów na odpowiadających im zakresach geometrii. `RoadRouteETA` jest wspólnym modelem dla postępu i wyboru alternatywy. Dla brakujących czasów odcinków stosuje proporcjonalne oszacowanie z czasu całej trasy.

Świeże prędkości ruchu zastępują czas na zmierzonych zakresach, jeśli oznaczają wolniejszy przejazd. Zdarzenia na tych zakresach nie dodają drugi raz opóźnienia. Zamknięcie oznacza niewykonalność wariantu; podczas przeliczania interfejs zachowuje skończony szacunek bazowy. Dane starsze niż limity świeżości są pomijane.

Alternatywy są sprawdzane w osobnych korytarzach, w podobnym horyzoncie czasowym. Porównanie odbywa się najwyżej co trzy minuty, bez równoległych porównań. Nie przełącza trasy przy błędach pobierania, małym pokryciu próbkami lub braku dopasowanych danych. Kierunek i odległość od wariantu muszą umożliwiać jego kontynuację. Próg zmiany pozostaje równy większej wartości z dwóch minut i 15 procent pozostałego ETA.

## Limity prędkości i ostrzeżenia drogowe

Przy samochodowej trasie NaviAstra pobiera z Overpass wybrane drogi z OSM, które niosą tagi limitu, fotoradary i relacje kontroli, a także oznaczone w OSM znaki drogowe, znaki STOP/ustąp pierwszeństwa i przejazdy kolejowe. Żądanie obejmuje korytarz całej geometrii trasy i jest wykonywane po wyznaczeniu lub zmianie wariantu, a nie dla każdego pomiaru GPS. Odpowiedź jest zapisywana jako JSON w Application Support i może być ponownie użyta dla tej samej geometrii przez 24 godziny.

Podczas jazdy `RoadDataSnapshot` dopasowuje bieżącą pozycję do segmentów OSM według odległości i kursu. Obsługiwane są limity kierunkowe, liczbowe wartości km/h i mph oraz proste warunki dni tygodnia i przedziałów godzinowych z `maxspeed:conditional`. Dla polskich kontekstów prawnych OSM (`source:maxspeed`, `maxspeed:type`, `zone:traffic` lub stary zapis `maxspeed=PL:*`) koduje wybrane wartości domyślne. `PL:rural=100` wymaga oznaczonej drogi dwujezdniowej i co najmniej dwóch pasów na kierunek; `PL:expressway` rozróżnia drogę jedno- i dwujezdniową. Jeśli klasy drogi nie da się ustalić z tagów, silnik korzysta z Valhalli. Nieznane składnie warunkowe również nie są interpretowane jako pewny limit.

Znaczniki `highway=speed_camera`, członkowie relacji `type=enforcement` dla `average_speed` / `traffic_signals` oraz węzły `traffic_sign`, `highway=stop`, `highway=give_way` i `railway=level_crossing` są dopasowywani do geometrii trasy. Ostrzeżenia o znakach wymagają powiązania z drogą OSM i zgodności podejścia kierowcy; niepewne kierunki i nieistotne znaki informacyjne są pomijane. Obejmuje to m.in. B-20, A-7, B-2, B-5, B-16, B-18, B-25, B-33/B-34, B-43/B-44 oraz D-40–D-43. Znaki na mapie rysuje wspólny wektorowy `RoadSignView`: STOP ma ośmiokąt, ustąp pierwszeństwa trójkąt, zakazy i limity czerwony pierścień, a znaki strefowe prostokątną tablicę. Wartości ograniczeń są rysowane wyłącznie wtedy, gdy poda je OSM; jednostki tonażu i wysokości są normalizowane do `t` i `m`. Wybór zachowuje standardowe barwy znaku, dodaje cyanowy obrys i powiększa go o 1,15×. Podczas nawigacji znaki rosną do 28–32 pt. Gdy kilka zdarzeń nakłada się przy małym zoomie, widoczny zostaje znak o najwyższym priorytecie z plakietką `+N`, zamiast samej liczby. Tagi kierunkowe znaków są oceniane względem geometrii powiązanej drogi; pozostałe punkty mapy mogą nadal pokazywać znaki jako kontekst otoczenia. Wybór znacznika pokazuje opis, kod znaku, odległość i źródło OSM. Te POI są informacją wizualną i nie są automatycznie ogłaszane przez głos.

Najbliższe ostrzeżenie pojawia się również w panelu prędkości, a istniejące kamery i relacje kontroli są ogłaszane przez głos w trzech odległościach. Dane oznaczane są jako OpenStreetMap. Bieżące zdarzenia, takie jak wypadki, remonty i korki, nadal pochodzą z skonfigurowanego TomTom Traffic. Nie podłączono Mapillary; znaki są dostępne tylko wtedy, gdy zostały opisane w OSM.

Publiczny Overpass służy tu jako źródło prototypowe. Repozytorium nie zawiera własnego serwera importującego OSM ani bazy współdzielonej między instalacjami; `RoadDataProvider` jest granicą, przez którą można później podłączyć taki backend. Oficjalna strona CANARD opisuje mapę jako poglądową, a publiczna odpowiedź GITD informuje, że stos technologiczny mapy nie będzie upubliczniany. Nie znalazłem udokumentowanego interfejsu do pobierania tych obiektów, więc aplikacja nie pobiera z niej danych przez scraping. W tej wersji fotoradary pochodzą z OSM, więc aktualność zależy od kompletności mapy.

## Co wpływa na wynik, a czego aplikacja nie gwarantuje

Jakość tras drogowych zależy od danych i konfiguracji serwera Valhalla. Routing komunikacją publiczną zależy od pokrycia, dostępności oraz aktualności danych Transitous. Rzeczywiste pozycje pojazdów zależą od feedu MPK Łódź. Ładowarki EV zależą od oznaczeń i metadanych OpenStreetMap. Aplikacja wymaga internetu do wyznaczania tras i nie ma trybu routingu offline.

Wyników nie należy interpretować jako gwarancji najkrótszej drogi, dostępności parkingu lub ładowarki ani rzeczywistego czasu przejazdu. Dla samochodu podstawowy wybór tras wykonuje Valhalla; połączenia komunikacyjne i ich czasy zależą od danych i wyniku API Transitous.

## Główne miejsca w kodzie

- `NaviAstra/Navigation/NavigationSession.swift` — stan sesji i cykl życia; rozszerzenia `NavigationSession+Routing.swift`, `NavigationSession+Progress.swift` i `NavigationSession+Traffic.swift` obsługują trasę, postęp, ruch i rerouting.
- `NaviAstra/Navigation/ValhallaRouteProvider.swift` — żądania `/route` i `/optimized_route`, preferencje i dekodowanie wyniku.
- `NaviAstra/Transit/Transitous/TransitousRouteProvider.swift` i `TransitousClient.swift` — planowanie połączeń przez Transitous.
- `NaviAstra/Navigation/Models.swift` — tryby transportu, preferencje, modele tras i etapów podróży.
- `NaviAstra/Places/NearbyPlaceProvider.swift` — wyszukiwanie parkingów i ładowarek oraz odczyt ich metadanych OpenStreetMap.
- `NaviAstra/Navigation/UI/ContentView+RoutePreview.swift` i `ContentView+Journey.swift` — ustawienia EV, postoje i podsumowanie aktywnej podróży.
- `NaviAstra/Traffic/TrafficProvider.swift` — pobieranie danych TomTom o ruchu i zdarzeniach.
## Weryfikacja

`NaviAstraTests/RoutingCriticalTests.swift` obejmuje nierównomierne czasy odcinków, zmierzony ruch bez podwójnego naliczania, świeżość danych, kierunek kontynuacji, osiągalność ładowarek, alternatywne zestawy postojów, spadek mocy ładowania i odrzucenie spóźnionej optymalizacji po zmianie celu. Testy dotyczą krytycznej logiki nawigacji.

## Walidacja odpowiedzi w iOS 1.1.136

Klient odrzuca współrzędne polyline6 poza Ziemią, ujemne lub wychodzące poza geometrię indeksy manewrów oraz niepołączone granice kolejnych etapów. Nie rysuje wymyślonego odcinka po pominięciu pierwszego punktu niepasującej geometrii. Macierze nie przyjmują ujemnych czasów lub dystansów. Optymalizacja wymaga pełnej permutacji punktów oraz zachowania początku i celu na krańcach listy.

Język instrukcji `pl-PL` jest przekazywany w polu głównego żądania zgodnie z aktualnym API Valhalli. Awaria dodatkowej macierzy do oceny objazdu nie usuwa znalezionych miejsc ani wcześniej obliczonych czasów dojazdu. Przy timeoutcie routera automatyczny fallback offline uruchamia się tylko wtedy, gdy urządzenie ma aktywną paczkę; bez niej użytkownik otrzymuje polski komunikat o połączeniu z serwerem, zamiast mylącego polecenia pobrania paczki.
