# NaviAstra

Natywna aplikacja nawigacyjna dla iOS w SwiftUI. Mapa używa MapLibre Native i kafli OpenFreeMap.

W iOS 1.1.224 (226) nawigacja wysyła powiadomienia, gdy aplikacja jest w tle: o szybszej trasie z odpowiedzią od razu, wypadku, zamknięciu, opóźnieniu, wysiadaniu i dojeździe. Każdy rodzaj można wyłączyć. [Powiadomienia](docs/NOTIFICATIONS.md).

W tej samej wersji planowanie pokazuje godzinę wyjazdu i uprzedza, gdy nie zdążysz na wybraną godzinę. Warianty są widoczne obok siebie, a termin można wybrać do 14 dni naprzód i od razu ustawić przypomnienie o wyjeździe. Podczas jazdy odległość do manewru jest większa, a wypadek lub zamknięcie do 5 km przed autem ma własną kartę. Z ekranów zniknęły powtórki i wiersze bez danych. [Godzina wyjazdu lub przyjazdu](docs/CAR_ROUTING.md#14-planowanie-na-godzinę-wyjazdu-lub-przyjazdu).

W iOS 1.1.223 (225) głos odmienia ograniczenia prędkości po polsku, na przykład „Ograniczenie do sześćdziesięciu”. Dotyczy to przypomnienia o prędkości, fotoradarów, odcinkowych pomiarów i znaków. [Komunikaty głosowe](docs/AUDIO.md).

W iOS 1.1.222 (224) różnicę czasu alternatywnej trasy widać podczas jazdy już przed rozjazdem. Etykieta, na przykład „ok. 3 min dłużej”, stoi na początku tej drogi i przesuwa się tak, żeby zostać na ekranie. Wcześniej stała 250 m dalej, więc w mieście pokazywała się za późno. [Alternatywne trasy](docs/CAR_ROUTING.md#wybór-szybszego-wariantu-podczas-jazdy).

W iOS 1.1.221 (223) aplikacja pokazuje przed dojazdem, gdzie zaparkować przy celu: do trzech parkingów i miejsc przy ulicy z informacją o opłacie i czasem dojścia. Po zaparkowaniu prowadzi pieszo do właściwego celu. Porównuje też godziny otwarcia celu z godziną przyjazdu i uprzedza, gdy miejsce będzie zamknięte. [Parking przy celu](docs/PLACES.md#parking-przy-celu), [godziny o przyjeździe](docs/PLACES.md#godziny-otwarcia-o-przyjeździe).

W iOS 1.1.220 (222) wskazanie pasa to rząd dużych strzałek z wyraźnie wypełnionymi pasami do wybrania, widoczny już przy zapowiedzi manewru, także przed rondem. Dolny panel jazdy zajmuje jeden rząd z przyjazdem, czasem i dystansem. Każda alternatywna trasa podaje, czy jest szybsza, czy dłuższa, również bez danych o ruchu. Liczba pasów na mapie korzysta z większej liczby danych OSM, a jezdnia ma oś, podwójną na drogach 2+2, i strzałki. [Pasy na mapie](docs/DROGI_SZCZEGOLOWE.md#model-pasów-i-walidacja), [alternatywne trasy](docs/CAR_ROUTING.md).

W iOS 1.1.219 (221) aplikacja sama zapisuje miejsce auta po dojeździe do celu albo po rozłączeniu telefonu z autem podczas prowadzenia, a po odjeździe usuwa stare miejsce. Zastąpione lub opuszczone miejsce można przywrócić przez 48 godzin. Karta auta przypomina o końcu parkowania, pozwala je przedłużyć jednym dotknięciem, poprawić położenie i udostępnić miejsce. [Szczegóły](docs/PLACES.md#zaparkowany-samochód).

W iOS 1.1.218 (220) po powrocie z tła strzałka i mapa są od razu w obecnym miejscu i jadą dalej równo, zamiast doganiać drogę przejechaną w międzyczasie. Szczegóły: [Nawigacja w tle](docs/BACKGROUND_NAVIGATION.md).

W iOS 1.1.217 (219) nawigacja nie ostrzega już o znakach, które kierowca i tak widzi: „ustąp pierwszeństwa”, zakazie wyprzedzania, rondzie czy wyższym limicie. Zostają pomiary prędkości, zagrożenia i niższe limity. Karta ostrzeżenia pokazuje od razu znak, odległość i pasek zbliżania, a STOP przy skręcie widać na karcie manewru. [Co ostrzega podczas jazdy](docs/ROAD_GUIDANCE_AND_POI.md#co-ostrzega-podczas-jazdy).

W tej samej wersji znaki, ostrzeżenia, miejsca i utrudnienia nie migają podczas jazdy ani po zmianie trasy: aplikacja zachowuje dane z okolicy auta, dopóki nie pobierze nowych. Zmiana trasy mniej obciąża ekran, bo porównanie i pomiar długich tras działają w tle, a znaki są dopasowywane kilka razy szybciej. [Szczegóły](docs/ROAD_GUIDANCE_AND_POI.md#ciągłość-znaków-podczas-jazdy).

W iOS 1.1.216 (218) prędkość i ograniczenie stoją podczas jazdy po lewej stronie pod kartą manewru, więc nazwa ulicy pod strzałką już ich nie zasłania. Drzewa, wyposażenie ulic i elewacje wyłaniają się i gasną stopniowo, a daleki skraj mapy osłania mgiełka w kolorze tła. [Przyciski i licznik](docs/ASTRA_GLASS.md#przyciski-podczas-jazdy), [płynność mapy](docs/OTOCZENIE_MAPY.md#mapa-gotowa-przed-pojazdem).

W iOS 1.1.215 (217) mapa przygotowuje się przed pojazdem. Kafle z drogami, budynkami i zielenią są pobierane wzdłuż trasy, zanim wjadą na ekran, a szczegółowe jezdnie powstają z zapasem przed kadrem. Nowe drzewa, wyposażenie ulic i elewacje pojawiają się łagodnie zamiast nagle. [Szczegóły](docs/OTOCZENIE_MAPY.md#mapa-gotowa-przed-pojazdem).

W iOS 1.1.214 (216) nawigacja samochodowa prowadzi dalej w tunelu, gdy zniknie GPS. Zjazdy mają tablicę z numerem, drogą i kierunkiem w barwach polskich znaków. Szybsza trasa czeka na Twoją zgodę zamiast włączać się sama, a warianty z różnicą czasu widać na mapie także podczas jazdy. Z panelu jazdy można wysłać gotową wiadomość z godziną przyjazdu. [Szczegóły](docs/CAR_ROUTING.md#13-znaki-i-widok-podczas-jazdy).

W iOS 1.1.213 (215) podczas prowadzenia pod strzałką widać nazwę ulicy, po której jedziesz. [Szczegóły](docs/CAR_ROUTING.md#13-znaki-i-widok-podczas-jazdy).

W iOS 1.1.212 (214) mapa przesuwana palcem rysuje się do 60 razy na sekundę zamiast 30, a przygotowanie szczegółów ustępuje miejsca ruchowi. Budynki, pasy, boiska, punkty i pinezki powstają z zapasem za krawędzią ekranu, nowe pinezki pojawiają się łagodnie, a ścieżki rowerowe i przystanki nie znikają podczas doczytywania. [Szczegóły](docs/OTOCZENIE_MAPY.md#sterowanie-gotowością-i-szczegółowością).

W iOS 1.1.211 (213) historia przejazdów zapisuje ślady GPS w osobnych plikach, więc duża historia nie spowalnia startu ani końca jazdy. Błąd pobierania jednego odcinka nie usuwa już utrudnień, miejsc po drodze ani prognozy z całej trasy. Wyszukiwanie po trasie i ładowarki działają odcinkami, a prognoza ma punkt co około 15 km. Trasy i dane o ruchu są przetwarzane poza wątkiem ekranu. [Historia](docs/ROUTE_HISTORY.md#zapis), [ruch](docs/TOMTOM.md), [miejsca](docs/PLACES.md), [pogoda](docs/WEATHER.md).

W iOS 1.1.210 (212) znaki, fotoradary i limity na długich trasach są pobierane odcinkami po około 40 km, zaczynając od najbliższego. Błąd serwera nie usuwa już znaków z całej trasy, a brakujące odcinki aplikacja pobiera ponownie. Po zmianie trasy niezmieniona dalsza część korzysta z zapisanych danych.

W iOS 1.1.209 (211) trasa samochodowa nie nadkłada już kilkunastu kilometrów, żeby zaoszczędzić kilka sekund, a droga z ograniczeniem czasowym nie kończy planowania błędem. Po zmianie trasy znaki, drogi i zdarzenia są przeliczane poza wątkiem ekranu i nie liczone od nowa przy każdym odczycie GPS. Na długich trasach znaki zachowują właściwą odległość.

W iOS 1.1.208 (210) usunięto porzuconą wersję macOS: jej pliki, ikony, ustawienia projektu i gałęzie we wspólnym kodzie, a także ekrany i diagnostykę tras, z których korzystała tylko ona. Funkcje aplikacji na iPhone'a się nie zmieniają.

W iOS 1.1.207 (209) usunięto nieużywane elementy: pakiet Firebase, nieaktywne oceny miejsc Mangrove, stare ikony pogody i osierocony kod. Działanie aplikacji się nie zmienia.

W iOS 1.1.206 (208) usunięto zgłaszanie zdarzeń drogowych i sterowanie głosem: asystenta „Astra”, Skróty oraz mikrofon w wyszukiwarce. Aplikacja nie prosi już o dostęp do mikrofonu ani rozpoznawania mowy. Komunikaty głosowe nawigacji działają bez zmian. [Audio](docs/AUDIO.md).

W iOS 1.1.205 (207) przejścia dla pieszych i progi zwalniające są namalowane na jezdni zamiast oznaczone pinezkami. [Szczegóły drogowe](docs/ROAD_GUIDANCE_AND_POI.md#szczegóły-drogowe).

W iOS 1.1.204 (206) liczba miejsc na mapie zależy od wolnego miejsca wokół nich, bezimienne parkingi nie zasłaniają już okolicy, znaki nie nachodzą na siebie, a odległości mają jeden polski zapis. [Odstępy i liczba miejsc](docs/OTOCZENIE_MAPY.md#odstępy-i-liczba-miejsc).

W iOS 1.1.202 (204) znaki drogowe wyglądają jak na polskich drogach i aplikacja rozpoznaje ich więcej, a przystanki mają czytelne tarcze z osobnym symbolem każdego środka transportu. [Znaki](docs/ROAD_GUIDANCE_AND_POI.md#wygląd-znaków), [przystanki](docs/TRANSIT_ROUTING.md#wygląd-przystanków).

W iOS 1.1.201 (203) ikony miejsc, wyników wyszukiwania, początku i celu trasy mają jeden wygląd. Ważniejsze miejsca są większe, a nazwy obiektów sportowych czytelne w dzień i w nocy. [Wygląd znaczników](docs/OTOCZENIE_MAPY.md#wygląd-znaczników).

W iOS 1.1.200 (202) jezdnie, chodniki, ścieżki rowerowe, parkingi i tory mają wspólne barwy i wymiary, a szczegóły mapy przeliczają się krótkimi etapami, bez pracy na nieruchomej mapie. [Drogi i chodniki](docs/OTOCZENIE_MAPY.md#drogi-chodniki-parkingi-i-tory), [płynność](docs/OTOCZENIE_MAPY.md#sterowanie-gotowością-i-szczegółowością).

W iOS 1.1.199 (201) boiska mają linie o właściwych proporcjach, pobocza i dokładniejsze bramki, kosze oraz siatki, a płoty słupki w narożnikach, podmurówkę i sztachety. [Boiska](docs/OTOCZENIE_MAPY.md#dyscypliny-sportowe-i-modele-boisk), [ogrodzenia](docs/OBIEKTY_MAPY_3D.md).

W iOS 1.1.198 (200) wszystkie budynki mają wspólną paletę i światło, a z bliska nowe elewacje i dachy. Modele budynków Kenney usunięto. [Wygląd budynków](docs/OTOCZENIE_MAPY.md#wygląd-budynków).

W iOS 1.1.197 (199) przyciski mapy podczas jazdy stoją pionowo przy prawej krawędzi i są większe. Podgląd całej trasy jest dostępny jednym stuknięciem. [Przyciski podczas jazdy](docs/ASTRA_GLASS.md#przyciski-podczas-jazdy).

W iOS 1.1.196 (198) dolny panel pokazuje pełny czas i dystans, a zwinięty panel jazdy także korki. Można go unieść za całą powierzchnię i zostaje na miejscu podczas liczenia trasy. [Dolny panel mapy](docs/ASTRA_GLASS.md#dolny-panel-mapy).

W iOS 1.1.195 (197) woda, trawa i lasy mają nowy wygląd, a w pobliskich lasach w widoku 3D stoją drzewa z cieniami. [Powierzchnie terenu](docs/TEKSTURY_TERENU.md), [drzewa i modele](docs/ENVIRONMENT_MODELS.md#drzewa-w-lasach).

W iOS 1.1.189 (191) mapa ma czytelniejsze ulice w dzień i w nocy, a kamera i strzałka poruszają się płynniej we wszystkich trybach. Podgląd całej trasy otwiera się jednym ruchem. [Kamera nawigacji](docs/NAVIGATION_CAMERA.md), [paleta barw](docs/COLORS.md).

W iOS 1.1.188 (190) cały interfejs powstał od nowa w stylu Liquid Glass: ekran mapy, wyszukiwanie, miejsca, planowanie i prowadzenie, komunikacja, historia, energia, plany podróży, ustawienia oraz Live Activity. Funkcje i zapis danych pozostały bez zmian. [System Astra Glass](docs/ASTRA_GLASS.md).

Przegląd architektury i interfejsu iOS wprowadza wspólne karty i nagłówki, wyszukiwanie ustawień oraz wydzielone komponenty planów, miejsc i tras. Układy dostosowują się do dużego tekstu; widżet jawnie pokazuje brak aktualnej pozycji. [Zakres zmian i weryfikacja](docs/IOS_ARCHITECTURE_AND_UI_REVIEW.md).

W iOS 1.1.158 (160) odtwarzanie historii zachowuje znacznik ostatniej znanej pozycji podczas luk GPS. Ma przewijanie o 15 sekund, pomijanie luk, podążanie mapy, powrót do całej trasy oraz interaktywny wykres prędkości. [Działanie odtwarzania](docs/ROUTE_HISTORY.md).

W iOS 1.1.162 (164) woda, trawa, podłoże lasów, piasek, skały i parkingi mają spójne wzory low poly z płaskich wielokątów. Powstają lokalnie, mają warianty dnia i nocy oraz są wyciszane podczas nawigacji. [Źródła, działanie i ograniczenia](docs/TEKSTURY_TERENU.md).

W iOS 1.1.150 (152) historia przejazdów ma zapis roboczy i odzyskiwanie po awarii, wspólną listę ukończonych i przerwanych podróży, wyszukiwanie, filtry pojazdu i dat oraz cofanie usunięcia. Brak pomiaru GPS jest rozdzielony od postoju, a wygaszenie śladu mapy zachowuje dystans potrzebny do rozliczenia paliwa. [Zapis, statystyki i ograniczenia](docs/ROUTE_HISTORY.md).

Tryb „Satelitarna” łączy bezpłatne zdjęcia lotnicze GUGiK w Polsce z globalną mozaiką Sentinel‑2 EOX z 2016 roku (CC BY 4.0), bez klucza API. Zdjęcia wymagają internetu. Wybór znajduje się w ustawieniach mapy; [źródła, licencje i ograniczenia](docs/MAPA_SATELITARNA.md).

W iOS 1.1.148 (150) wyniki miejsc pojawiają się stopniowo, a czasy i odległości pochodzą z tras dla wybranego środka transportu. Brak danych pozostaje jawny. Zabudowa 3D ma zróżnicowane proceduralne elewacje na obrysach i wysokościach źródłowych; [zakres i ograniczenia](docs/OBIEKTY_MAPY_3D.md). Podczas prowadzenia osadzony widżet Live Activity pokazuje schemat trasy, pozycję i kolejny manewr na ekranie blokady oraz w Dynamic Island; [działanie w tle i ograniczenia urządzeń](docs/BACKGROUND_NAVIGATION.md).

Mapa standardowa 3D wykorzystuje 16 gotowych modeli Kenney CC0: drzewa
i wyposażenie ulic. Modele są dołączone do aplikacji i dopasowywane do danych
otoczenia. Działają od z15, z uproszczonymi siatkami i wcześniejszą
widocznością podczas nawigacji.
[Katalog, źródła i ograniczenia](docs/ENVIRONMENT_MODELS.md).

Kamera samochodowa „Nurt” dostosowuje widok do czasu do manewru, krzywizny trasy i miejsca między panelami. Utrzymuje wspólną pozycję ze znacznikiem, pokazuje drogę za skrętem i łagodnie przywraca szerszy widok. [Analiza, porównanie i zasady kamery](docs/NAVIGATION_CAMERA.md).

## Dostępne funkcje

- Wyszukiwanie miejsc przez Photon i Apple MapKit, z GUGiK UUG do zatwierdzonych polskich adresów i reverse geocodingu wskazanego punktu w Polsce. Osobny zakres wyszukuje przystanki w obszarach z danymi Transitous oraz lokalne stacje i linie kolejowe i MPK Łódź. Tryby podróży to Auto, Pieszo, Rower i Komunikacja publiczna. Dotknięcie POI na mapie otwiera kartę bez zmiany celu; jeśli pod dotknięciem jest kilka obiektów, można wybrać właściwy. Karta pokazuje od razu podstawowe dane, a adres, godziny, telefon, stronę, dostępność dla wózków i oznaczenia parkingu dociąga z OpenStreetMap. Godziny i status na przewidywany przyjazd są widoczne także w zwykłych wynikach wyszukiwania. Braki uzupełnia oficjalny lokalizator Biedronki, dane strukturalne strony konkretnej placówki i powiązana encja Wikidata. Cache ma osobne terminy dla godzin, kontaktu i adresu. Podczas nawigacji karta proponuje dodanie miejsca jako przystanku i szacuje czas objazdu. Valhalla wyznacza trasy samochodowe, piesze i rowerowe; GPS, rerouting i komunikaty głosowe działają dla tych tras.
- Karta parkingu pokazuje znane z OSM opłaty i warunki, taryfę, godziny, limit postoju, dostęp, pojemność oraz reguły dla lewej i prawej strony ulicy. Brak tagu opłaty nie jest traktowany jako informacja o bezpłatnym postoju; bieżąca liczba wolnych miejsc nie jest dostępna.
- Planowanie tras komunikacją publiczną, wyszukiwanie przystanków, tablice odjazdów, komunikaty i przystanki na mapie korzystają z Transitous w regionach objętych jego źródłami danych. Realtime zależy od konkretnego feedu; rzeczywiste pozycje pojazdów pochodzą obecnie wyłącznie z miejskiego feedu MPK Łódź. Przy komunikatach głosowych aplikacja prowadzi do przystanku, ostrzega dwa przystanki przed wysiadką i zapowiada przesiadkę. Rozpoczęta na pierwszym planie sesja lokalizacji jest utrzymywana podczas aktywnego prowadzenia w tle, także z uprawnieniem „Podczas używania”; zakończenie podróży wyłącza aktualizacje nawigacyjne.
- Lokalny indeks rozkładów kolejowych i MPK pozostaje dostępny dla uzupełniającego wyszukiwania stacji i linii oraz lokalnych tablic, niezależnie od routingu Transitous. Krajowy feed pochodzi z [mkuran.pl/gtfs](https://mkuran.pl/gtfs/) i jest przetwarzany z danych PKP PLK oraz Kolei Mazowieckich; nie obejmuje WKD, a feed realtime może okresowo zatrzymywać aktualizacje. Planowanie EV filtruje ładowarki po złączach, mocy i znanym statusie OSM oraz dolicza szacowany czas ładowania.
- Aktualna prędkość z CoreLocation i limit dopasowany do drogi. Przy samochodowej trasie aplikacja pobiera z OSM oznaczone limity, obsługiwane limity warunkowe i kamery, zapisuje dane trasy lokalnie na 24 godziny oraz pokazuje ostrzeżenia na mapie i głosowo. Przy braku jednoznacznego limitu OSM używa `/locate` Valhalli. Brak danych pozostaje jawny; pomiar GPS i limit drogowy mogą być niedokładne.
- Ruch na żywo korzysta z klucza TomTom Traffic API dołączanego podczas budowania aplikacji. Podczas nawigacji samochodem linia trasy pokazuje natężenie odcinkami: zielony oznacza swobodny ruch, żółty spowolnienie, a pomarańczowy i czerwony większe utrudnienia. Aplikacja odświeża przepływ i zdarzenia, dolicza opóźnienia do ETA i może przełączyć się na szybszy wariant zwrócony przez Valhallę. Zamknięcia są rozpoznawane po strukturalnej kategorii TomTom i mogą wywołać przeliczenie z ominięciem. Przy braku klucza, błędzie usługi lub częściowych danych pokazuje wyraźny stan niedostępności. TomTom nie aktualizuje kafli ruchu serwera Valhalla.
- Ustawienia mapy: kamera 2D/3D i widoczność danych o ruchu oraz ścieżek rowerowych na iOS. Tryb Dzień/Noc/Auto zmienia paletę NaviAstra na wspólnym grafie warstw OpenFreeMap Liberty, z przejściami kolorów bez przeładowania mapy. iOS obsługuje ekstrudowane budynki, filtrowane POI i wyróżnienie geometrii kolejowej. Opcjonalna warstwa ścieżek rowerowych pobiera z Overpass API widoczne odcinki OSM oznaczone jako `highway=cycleway` lub `highway=path` z `bicycle=designated`; jest cache'owana w pamięci przez 30 minut, pojawia się po zbliżeniu mapy i jawnie pokazuje brak danych lub częściową listę.
- Panel mapy czyta `MapProviderCapabilities`, a renderery dostają `MapSettings` z osobnymi polami typu mapy, wyglądu, kamery i warstw. Wybór niedostępnego typu mapy jest sprowadzany do Standard; niedostępne warstwy mają wyłączone kontrolki z podanym powodem. Po podłączeniu nowego źródła mapy trzeba zaktualizować jego deklarację możliwości i obsługę ustawień w rendererze.
- Lokalne ulubione miejsca: Dom, Praca i pozostałe ulubione. Można je wybrać jako cel lub usunąć.
- Lokalna historia zakończonych i przerwanych przejazdów z czasem, dystansem z zaakceptowanych pomiarów GPS, czasem bez pomiaru i średnią prędkością podczas ruchu. Listę można przeszukiwać i filtrować; usunięcie można cofnąć przez 6 sekund przed zatwierdzeniem. Zapis roboczy chroni niezakończoną podróż przy nieoczekiwanym zamknięciu aplikacji.

Dłuższe dotknięcie mapy wybiera cel. UUG może opisać wskazany w Polsce punkt najbliższym adresem, nie przesuwając celu. Historia i ulubione są zapisywane w katalogu Application Support urządzenia jako pliki JSON. Klucz TomTom jest odczytywany z konfiguracji zbudowanej aplikacji; ustawienia nie pozwalają go wpisywać ani usuwać.

Aplikacja wymaga internetu do map, wyszukiwania, wyznaczania trasy, danych drogowych i ruchu. Limity, znaki drogowe i kamery OSM są pobierane korytarzem wybranej trasy z publicznego Overpass i cache'owane lokalnie przez 24 godziny; gdy limitu OSM nie da się jednoznacznie dopasować, `/locate` wysyła bieżącą pozycję do skonfigurowanego serwera Valhalla. Włączona warstwa ścieżek rowerowych wysyła do skonfigurowanego Overpass API tylko prostokąt aktualnego widoku mapy; wynik jest cache'owany w pamięci przez 30 minut, a zapytania są wstrzymywane przy zbyt małym powiększeniu. Planowanie tras i wyszukiwanie przystanków wysyła do Transitous współrzędne początku i celu albo tekst zapytania; mapa pobiera przystanki dla widocznego obszaru, a tablice odjazdów przekazują identyfikator wybranego przystanku. Dane Transitous mają zasięg zależny od dostępnych feedów. Rzeczywiste pozycje pojazdów są pobierane tylko z feedu MPK Łódź. Zatwierdzenie wyszukiwania polskiego adresu lub wybranie adresu z numerem może wysłać jego tekst do UUG; wskazanie punktu w Polsce wysyła jego współrzędne do odwrotnego geokodowania. Ruch wysyła bieżącą pozycję do TomTom. Lokalizacja w tle jest używana podczas aktywnego prowadzenia i wyłączana po zakończeniu podróży lub dotarciu do celu. Aplikacja nie wymusza uprawnienia „Zawsze”. Rozwinięcie szczegółów POI wysyła typ i identyfikator obiektu OSM do Overpass, jeśli źródło je udostępnia; dla kafli MapLibre typ jest potwierdzany przez bliski obiekt z pasującym ID i nazwą. MapKit używa ścisłego dopasowania nazwy i pozycji jako fallbacku. Odpowiedź jest przechowywana lokalnie do 24 godzin. Historia nowych podróży przechowuje cel, rodzaj transportu, statystyki i próbkowany ślad GPS ze znacznikami czasu. Dane są lokalne; można usuwać poszczególne podróże. Szczegóły pozwalają odtwarzać zapis na mapie, przewijać oś czasu i przeglądać wykres prędkości. Heatmapa pokazuje liczbę podróży w obszarze, bez zwiększania intensywności przez postoje. Filtry okresu i transportu dotyczą statystyk oraz heatmapy. Starsze wpisy bez GPS pozostają dostępne ze statystykami. Tryb offline nie jest zaimplementowany. Publiczny Overpass jest źródłem prototypowym; produkcyjne wdrożenie wymaga własnego importera i bazy. Publiczne usługi map, wyszukiwania i routingu wymagają oceny dostępności oraz limitów przed wydaniem produkcyjnym.

Szczegółowy opis źródeł, pobierania i interpretacji danych POI, sklepów oraz godzin otwarcia znajduje się w [docs/PLACES.md](docs/PLACES.md).

Szczegółowy opis algorytmu i danych używanych do wyznaczania tras komunikacją miejską i koleją znajduje się w [docs/TRANSIT_ROUTING.md](docs/TRANSIT_ROUTING.md). Ogólny opis pozostałych profili routingu znajduje się w [docs/ROUTING.md](docs/ROUTING.md).

Podstawy wyznaczania tras samochodowych, preferencje kierowcy, wpływ ruchu na ETA i wybór wariantu, objazdy, planowanie EV oraz ograniczenia opisuje [docs/CAR_ROUTING.md](docs/CAR_ROUTING.md).

Pomiary TomTom są uzupełniane kaskadowo o oficjalne komunikaty GDDKiA przy braku zdarzeń lub niedostępności źródła. Uczenie tras działa lokalnie i automatycznie, także bez paczki offline; powtarzany własny wariant może zmieniać kolejne propozycje Valhalli. Komunikaty GDDKiA nie są dodatkowymi pomiarami prędkości. Zakres, źródła, ograniczenia bezpłatności, prywatność i wynik instalacji opisuje [docs/TOMTOM.md](docs/TOMTOM.md).

Opis palety barw interfejsu, tras, zdarzeń oraz mapy znajduje się w [docs/COLORS.md](docs/COLORS.md).

Personalizowane modele pozycji, ekran „Twój znacznik” oraz zasady kierunku i jakości GPS opisano w [docs/NAVIGATION_MARKERS.md](docs/NAVIGATION_MARKERS.md).

Do kompilacji iOS wymagany jest pełny Xcode z obsługą iOS 27.

Jeżeli Xcode zgłasza `Missing package product 'MapLibre'` lub `Missing package product 'Valhalla'`, a log rozwiązywania pakietów zawiera błąd HTTP 400 przy pobieraniu podmodułów Valhalli, uruchom z katalogu projektu:

```sh
bash scripts/resolve-ios-packages.sh
```

Polecenie pobiera zależności do standardowej pamięci pakietów Xcode przez systemowy Git z HTTP/1.1 i protokołem Git 0. Ustawienia obowiązują tylko podczas jego działania; nie zmienia globalnej konfiguracji Git ani wersji bibliotek. Po zakończeniu pakiety są dostępne dla zwykłego budowania iOS w Xcode.


## Interfejs mapy i kontekst podróży

- Panel wyszukiwania ma trzy wysokości. Uchwyt pozwala przeciągać panel, dotknięcie uchwytu przełącza wysokość; VoiceOver udostępnia regulację. Zawartość przewija się niezależnie.
- Kamera uwzględnia zmierzone wysokości nagłówka i panelu. Pierwszy zaakceptowany pomiar GPS centruje użytkownika w odsłoniętej części mapy; ręczne przesunięcie mapy włącza swobodne przeglądanie. Przycisk lokalizacji przywraca centrowanie. Bez zgody na lokalizację lub poprawnego pomiaru aplikacja nie udaje znajomości pozycji.
- Zaznaczone kategorie POI są zapisywane lokalnie. Podczas prowadzenia są dodatkowo filtrowane według sposobu podróży; przy dojeździe priorytet mają parkingi, ładowarki i przystanki.
- iOS / MapLibre: budynki 3D wymagają włączenia budynków i perspektywy 3D. Wysokość interpoluje się od zoomu 15 do 17 na podstawie `render_height` i `render_min_height`. Brak wysokości nie tworzy fikcyjnej bryły. Podczas prowadzenia wszystkie budynki mają mniejszą nieprzezroczystość, bez klasyfikowania ich położenia względem trasy.
- iOS / MapLibre: gęstość POI rośnie przy zoomach 12, 15 i 17 z wykorzystaniem rankingu oraz kolizji etykiet. Numery adresowe pojawiają się od zoomu 17, jeśli są w kaflach. Paleta rozróżnia klasy i podklasy pokrycia terenu OpenMapTiles oraz typy wody; szerokości cieków, dróg i wielkości opisów POI zależą od zoomu. Od zoomu 13 lasy dostają subtelny, powtarzalny wzór koron, gęstszy od zoomu 15. To tekstura kartograficzna, nie punkty rzeczywistych drzew. Prowadzenie wycisza drogi i etykiety poboczne.
- Warstwa transportu na iOS wyróżnia istniejącą geometrię kolejową w danych OSM. Przystanki z Transitous są pobierane dla widocznego obszaru mapy od odpowiedniego poziomu zbliżenia; ich dostępność zależy od feedów dla danego regionu.

Heatmapy społecznościowe/parkingowe wymagają rzeczywistych danych. DEM/hillshade nie zostały dodane. Zdjęcia satelitarne pochodzą z osobnych bezpłatnych źródeł opisanych w [MAPA_SATELITARNA.md](docs/MAPA_SATELITARNA.md).

Podstawa warstw: [OpenMapTiles schema](https://openmaptiles.org/docs/schema/) oraz [MapLibre Native style layers](https://maplibre.org/maplibre-native/ios/latest/documentation/maplibre-native-for-ios/for_style_authors/).

### Lokalna konfiguracja TomTom

Aplikacja iOS, w konfiguracjach Debug i Release, korzysta z `Config/App.xcconfig`, który wymaga lokalnego pliku `Config/Secrets.local.xcconfig`. Plik lokalny jest wykluczony z Git. Na nowym komputerze skopiuj `Config/Secrets.example.xcconfig` do `Config/Secrets.local.xcconfig` i uzupełnij `TOMTOM_API_KEY`. Ten sam plik należy dostarczyć poza repozytorium w środowisku budowania.

Podczas budowania wartość trafia do pola `TomTomAPIKey` w Info.plist aplikacji. Klucz nie jest zapisywany w źródłach śledzonych przez Git, ale jest częścią gotowej aplikacji. Pusta konfiguracja oznacza niedostępność ruchu; aplikacja nie odczytuje już kluczy zapisanych wcześniej w pęku kluczy.
