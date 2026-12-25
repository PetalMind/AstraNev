# Miejsca, sklepy i godziny otwarcia

## Aktualizacja iOS 1.1.139 (141)

Lista wyników pokazuje status otwarcia oraz status na przewidywany czas przyjazdu bez rozwijania karty. Pobieranie godzin jest osobnym zadaniem widocznego wiersza i nie opóźnia wyszukiwania ani macierzy tras. Przycisk trasy jest dostępny bez rozwijania wyniku. Znane godziny OSM mają pierwszeństwo; braki uzupełniają kolejno oficjalny lokalizator placówek, dane strukturalne powiązanej strony i Wikidata. Wynik dzieli cache ze szczegółami miejsca.

Adapter Biedronki czyta publiczne HTML konkretnego miasta i potwierdza stronę oddziału po pełnej zgodności miasta, ulicy i numeru. Nie korzysta z godzin centrali. Rzeczywiście odczytane przykłady: [Warszawska 42 w Warszawie](https://www.biedronka.pl/pl/sklepy/shop,id,1235), poniedziałek–sobota 05:00–23:30, oraz [Szobera 3A w Warszawie](https://www.biedronka.pl/pl/sklepy/shop,id,34). Odczyt drugiego oddziału z robots, listą miasta i potwierdzeniem placówki zajął 3,10 s w narzędziu kontrolnym.

Lokalizator podaje godziny orientacyjne. Aplikacja nie rozciąga opublikowanego tygodnia na przyszłe tygodnie. Święta i ogólne daty wyjątkowe bez godzin konkretnej placówki pozostają nieznane. Odczyt na urządzeniu obejmuje najwyżej 12 stron wybranego miasta, współdzieli żądania, ogranicza je do jednego na 1,1 s i używa cache do 6 godzin, odnawianego po zmianie tygodnia w Europe/Warsaw. Brak pełnego adresu, niejednoznaczność lub zmieniony HTML pozostawiają brak danych. Odpowiedzi 403/429/503 uruchamiają wspólną przerwę; logowanie i blokady nie są obchodzone.

[Regulamin Biedronki](https://www.biedronka.pl/pl/regulamin-serwisu) opisuje bezpłatny osobisty odczyt, nie otwartą licencję na dystrybucję zbiorczej bazy. Google Places nie został dodany: [API wymaga włączonego rozliczania](https://developers.google.com/maps/documentation/places/web-service/usage-and-billing), a [warunki Google Maps](https://cloud.google.com/maps-platform/terms) ograniczają scraping i przechowywanie treści. Nie dodano płatnego API ani obowiązku karty. Pokrycie godzin pozostałych sieci zależy od dotychczasowych źródeł i pewnego dopasowania placówki.

Ten dokument opisuje, skąd NaviAstra bierze informacje o POI (punktach zainteresowania), jak łączy wyniki różnych źródeł, jak pobiera szczegóły i jak interpretuje godziny otwarcia. Dane nie są utrzymywane przez NaviAstra: aplikacja wyświetla informacje udostępnione przez zewnętrznych dostawców i społeczność OpenStreetMap.

## Źródła według sposobu znalezienia miejsca

| Sposób | Źródło wyniku lub obiektu | Co dzieje się dalej |
| --- | --- | --- |
| Wyszukiwanie tekstowe miejsca, marki lub kategorii | Photon (domyślnie `https://photon.komoot.io/api/`) oraz Apple MapKit. Dla zapytań rozpoznanych jako marka lub kategoria dochodzi lokalne wyszukiwanie OSM przez Overpass. | Wyniki są łączone, porządkowane, deduplikowane i pokazywane w wyszukiwarce. Szczegóły POI są pobierane z OSM po otwarciu karty, chyba że zostały już pobrane razem z wynikiem OSM. |
| Dotknięcie POI na mapie iOS | Widoczny obiekt z wektorowych kafli OpenFreeMap; MapLibre odczytuje m.in. nazwę, kategorię, markę i dostępny identyfikator OSM. | Karta próbuje potwierdzić lub odnaleźć ten obiekt w OSM i pobrać jego tagi. |
| Szybkie wyszukiwanie w pobliżu pozycji lub celu | OpenStreetMap przez Overpass; gdy usługa nie działa albo nie zwróci miejsc, zapasowo Apple MapKit. | Wyniki OSM zawierają tagi potrzebne do filtrów i opisu. Wyniki MapKit zachowują nazwę, adres, kategorię i strefę czasową, ale nie dostarczają tagów OSM, np. typów paliwa, godzin ani złączy ładowarki. |
| Wyszukiwanie punktu po trasie | OpenStreetMap przez Overpass, odcinkami po około 150 km od najbliższego; dla odcinków bez odpowiedzi zapasowo Apple MapKit (bez miejsc obsługi podróżnych i paczkomatów, których MapKit nie rozróżnia). Dotyczy m.in. stacji paliw, jedzenia, parkingów i ładowarek EV. | Dane tagów z odpowiedzi służą do filtrowania i opisu kandydatów; pełne szczegóły POI trafiają również do cache. |

## Adresy, geokodowanie i wskazanie punktu

Wyszukiwanie identyfikatora automatu lub punktu odbioru, np. `LOD49N`, korzysta z dokładnego dopasowania `ref`, `ref:*` i kodu w nazwie OSM, a dla InPost również z zasobu Points operatora. Nie wymaga lokalizacji i nie jest ograniczane promieniem wokół urządzenia. Jednoznaczny wynik centruje mapę, gdy nie trwa prowadzenie.

Photon i Apple MapKit obsługują bieżące podpowiedzi podczas wpisywania. [GUGiK UUG](https://services.gugik.gov.pl/uug/opis.html) nie jest odpytywany przy każdym znaku: zapytanie do UUG uruchamia się po zatwierdzeniu wyszukiwania z klawiatury. Dla polskiego adresu z numerem budynku UUG ma pierwszeństwo tylko wtedy, gdy zwróci jeden jednoznaczny rekord ze zgodnym numerem, miejscowością i — jeśli podano — ulicą. Dla ulicy lub miejscowości jest źródłem uzupełniającym; w zwykłym wyszukiwaniu jest używany, gdy Photon i MapKit nic nie zwrócą. Żądania jawnie przekazują `srid=4326`, a `exact_number=1` tylko dla adresu z numerem; aplikacja nie ustawia domyślnej dokładności dopasowania ani limitu wyników.

Po wybraniu polskiego punktu adresowego z numerem budynku z wyniku Photon lub MapKit aplikacja może jeszcze pobrać dokładniejszą współrzędną z UUG. Dłuższe dotknięcie mapy oraz wyszukanie współrzędnych może wywołać `GetAddressReverse`. Żądanie wysyłane jest tylko dla współrzędnych w przybliżonym prostokącie obejmującym Polskę (48–56°N, 13–25°E). Karta celu pokazuje wtedy znaleziony adres; współrzędna celu pozostaje dokładnie tam, gdzie użytkownik ją wskazał. Odległość geometryczna od adresu nie jest prezentowana jako odległość dojazdu.

Aplikacja korzysta obecnie bezpośrednio z UUG. Nie ma lokalnego indeksu PRG ani backendu PostGIS; UUG nie zastępuje podpowiedzi adresowych podczas pisania.

Domyślne adresy usług Overpass i Photon można zastąpić wartościami `UserDefaults` pod kluczami `overpassServer` i `photonServer`. Jeśli wartość nie jest ustawiona, kod używa domyślnego adresu podanego wyżej dla Photona oraz `https://overpass-api.de/api/interpreter` dla Overpass.

## Wyszukiwanie sklepów i innych POI

`SearchEngine` rozpoznaje rodzaj zapytania. Dla zwykłego wyszukiwania miejsca uruchamia Photon i MapKit równolegle. Dla zapytań o markę lub kategorię uruchamia także `POISearchProvider`, który pyta Overpass o obiekty OSM w pobliżu wybranego obszaru. Photon dostaje język `default` (nazwy lokalne; serwer odrzuca `pl`), limit 20 wyników i — jeśli jest dostępna — kategorię OSM jako filtr. MapKit dostaje zapytanie tekstowe, a przy znanej pozycji także region wyszukiwania o wymiarach około 10 × 10 km.

Wyszukiwanie OSM używa tagów wynikających z rozpoznanej kategorii. Dla obszaru wokół pozycji promień jest rozszerzany tylko wtedy, gdy poprzedni obszar nie zwrócił wyników: dla marki 5, 15 i 50 km, a dla kategorii 3, 10 i 30 km. Wyszukiwanie wzdłuż aktywnej trasy używa korytarza o szerokości 1,5 km. Cała ekspansja ma wspólny limit czasu 12 sekund, a wyszukiwanie wzdłuż trasy 24 sekundy.

Długą trasę `RouteSearchCorridor` dzieli na odcinki po około 150 km, z linią uproszczoną do najwyżej 100 m; wynik jest sprawdzany względem dokładnej trasy. Nieudany długi odcinek jest ponawiany raz w dwóch częściach. Dwa błędy z rzędu kończą próby, bo oznaczają awarię serwera. Znalezione miejsca zostają, a panel miejsc informuje, że lista może być niepełna. Tak samo działa dobór ładowarek dla EV.

Usługi publikują niepuste wyniki w miarę kończenia kolejnych żądań. Silnik scala najpierw identyczne identyfikatory OSM lub trwałe identyfikatory Apple Maps. Gdy nie ma wspólnego ID, porównuje nazwę, markę, operatora, kategorię, numer adresowy i odległość. Samo podobieństwo nazwy nie wystarcza do połączenia dwóch oddziałów; różne numery lokalu blokują takie dopasowanie. Do wyniku dopasowanego z innego źródła aplikacja może dołączyć brakujący adres, kontakt lub strefę czasową.

Od wersji 1.1.188 (190) słowa po kategorii lub marce nie są z góry uznawane za miejscowość. „Hotel Europejski” najpierw szuka miejsca o tej nazwie, a „hotel Kraków” hoteli w Krakowie; rozstrzyga dopiero odpowiedź geokodera. Przyimek („w”, „przy”, „na”) albo przecinek jednoznacznie wskazuje lokalizację. Do geokoderów trafia pisownia użytkownika z polskimi znakami, a nazwa miejscowości także w mianowniku. Dla nazw i lokalizacji Photon dostaje równolegle drugie zapytanie tylko o miejscowości (`layer=city`), bo zwykłe faworyzuje okolicę i dla „Kraków” wpisanego w Łodzi zwraca odcinki ulicy Krakowskiej. Miasto wygrywa niezależnie od odległości, a wieś konkuruje z ulicami odległością. Współrzędne można wpisać dziesiętnie (z kropką lub przecinkiem), z literami N/S/E/W, w stopniach, minutach i sekundach albo wkleić jako łącze `geo:`, Apple Maps, Google Maps lub OpenStreetMap.

Zapytanie o markę lub kategorię z dopisaną lokalizacją, np. „BP, Rzgowska”, trafia do Photon i MapKit razem z ulicą lub miejscowością. Obszar dla Overpass jest ustalany na podstawie odpowiedzi obu geokoderów; przy powtarzającej się nazwie preferowana jest pasująca lokalizacja blisko użytkownika lub wybranego obszaru mapy.

Dla marek i kategorii ranking najpierw porównuje zgodność wyniku z dopisaną ulicą lub miejscowością, a następnie odległość od użytkownika albo wybranego obszaru mapy. Bogatsze metadane późniejszej odpowiedzi nie mają pierwszeństwa przed pobliskim oddziałem. Ta sama kolejność obowiązuje dla podpowiedzi i wyników końcowych; uzupełnianie ETA nie zmienia priorytetu pobliskich miejsc. Przy zwykłym wyszukiwaniu nazwy nadal uwzględniana jest trafność tekstowa. Dla wyszukiwania po trasie silnik porównuje czas objazdu macierzą Valhalla; do obliczenia zachowuje szerszą pulę kandydatów, a następnie pokazuje do 8 wyników. Szacowanie może być niedostępne, gdy router nie zwróci czasu.

Wyniki Photon są przede wszystkim wynikami geokodera: zawierają nazwę/adres, położenie i — gdy jest dostępny — identyfikator obiektu OSM. Photon nie jest źródłem godzin otwarcia w tym przepływie. Godziny w karcie pochodzą z tagu `opening_hours` OSM albo z danych już dołączonych do wyszukiwania OSM.

### Miejsca po trasie

Podczas jazdy lista „Po trasie” korzysta z OpenStreetMap wzdłuż pozostałej trasy. Gdy serwer nie odpowie w 12 sekund lub zwróci błąd, aplikacja pyta Mapy Apple wokół pięciu punktów trasy oddalonych o 8 km, zaczynając od pozycji samochodu. Pozostawia tylko miejsca leżące przy trasie i porządkuje je według kolejności na drodze. MOP-y i punkty odbioru przesyłek nie mają tego zastępstwa, bo Mapy Apple ich nie rozróżniają. Reguły są w `NearbyPlaceSearchProvider`.

## Paczkomaty i punkty odbioru przesyłek

Wyszukiwarka rozpoznaje InPost, DPD, DHL, ORLEN Paczkę, Allegro One, Pocztex / Pocztę Polską, GLS, UPS, FedEx i Amazon Locker. Można wpisać np. „InPost”, „paczkomaty Warszawa”, „paczkomat InPost Łódź”, „ORLEN Paczka” albo „DPD po trasie”. Samo „ORLEN” zachowuje dotychczasowe wyszukiwanie marki. Skrót „Paczkomaty i punkty odbioru” jest dostępny w wyszukiwaniu i w panelu miejsc w pobliżu. Panel zachowuje filtrowanie według operatora i dostępnych godzin otwarcia, zapisywanie miejsca oraz wybór jako celu lub postoju.

OSM jest źródłem wyszukiwania pobliskich automatów i punktów. Wyszukiwanie tekstowe dodatkowo korzysta z Photon i MapKit, a wyniki są filtrowane według rodzaju punktu i operatora. Obsługiwane są `amenity=parcel_locker`, starsze automaty `amenity=vending_machine` z `vending=parcel_pickup` / `parcel_mail_in`, placówki `amenity=post_office`, punkty partnerskie `post_office=post_partner` oraz usługi `post_office:parcel_pickup` i `post_office:parcel_to` w sklepach. Dla usług w sklepach odczytywane są także marka, operator i godziny z przestrzeni `post_office:*`, niezależnie od podstawowej działalności sklepu. Dwa różne automaty z osobnymi ID OSM nie są scalane tylko dlatego, że stoją obok siebie i mają tego samego operatora.

Wpisanie samego kodu, np. `LOD49N`, `PL90052`, `AL003SH1` lub numeru punktu, uruchamia dokładne wyszukiwanie identyfikatora. Można także podać operatora: `InPost LOD49N`, `DPD PL90052`, `DHL 4591717`, `ORLEN Paczka 913099`. Wielkość liter nie ma znaczenia. Kod nie jest geokodowany jako miejscowość ani ograniczany promieniem 50 km. Jeżeli jawnie wybrano „Po trasie”, nadal obowiązuje korytarz aktywnej trasy. Polskie kody pocztowe i standardowe oznaczenia dróg zachowują dotychczasowe wyszukiwanie.

OSM jest przeszukiwany po `ref`, identyfikatorach operatorów `ref:*` i pełnym kodzie w nazwie punktu. Dopasowanie ma granice kodu, więc `LOD49N` nie dopasowuje `LOD49N2`. Numery są zachowywane w metadanych wyników i nazwach punktów. Dla pasujących kodów InPost aplikacja równolegle odczytuje `GET https://api-shipx-pl.easypack24.net/v1/points/{kod}`. Poprawny, działający i fizyczny punkt operatora ma pierwszeństwo nad danymi mapowymi. Odczyt wysyła kod punktu bez współrzędnych urządzenia. Błędy usługi nie tworzą fikcyjnego wyniku; OSM pozostaje źródłem zapasowym. Szczegóły wyniku InPost są odświeżane u tego samego operatora, a jego identyfikator jest zachowywany przy wyborze celu i zapisie miejsca.

Punkt otrzymuje ikonę przesyłki oraz polską nazwę kategorii. Brak godzin, adresu lub numeru nie jest uzupełniany fikcyjnymi danymi. Dla InPost automatyczny status otwarcia wykorzystuje wyłącznie jednoznaczne `24/7`; pozostałe opisy godzin z API nie są traktowane jako składnia OSM. Aplikacja nie pokazuje dostępności skrytek ani statusu paczki. Dla pozostałych firm kompletność numerów zależy od wpisów w OSM.

Schematy danych: [automaty paczkowe OSM](https://wiki.openstreetmap.org/wiki/Tag:amenity%3Dparcel_locker), [punkty partnerskie i usługi pocztowe](https://wiki.openstreetmap.org/wiki/Key:post_office).

Zasób operatora: [InPost Points — dokumentacja](https://dokumentacja-inpost.atlassian.net/wiki/spaces/PL/pages/18153470).

Usługa odbioru przesyłek działająca w sklepie ma osobny wpis szczegółów w pamięci podręcznej, z przyrostkiem `/parcel-pickup`. Odpowiedź OSM zasila zarówno dane sklepu, jak i jego usługi pocztowej. Dzięki temu ponowne otwarcie lub odświeżenie karty punktu zachowuje operatora, kategorię i godziny usługi, a zwykłe wyszukiwanie sklepu nadal pokazuje jego podstawowe dane. Logo marki usługi korzysta z `post_office:brand:wikidata`, jeśli ten tag jest dostępny.

## Wybór POI z mapy

Na iOS aplikacja odczytuje POI, które są już widoczne w warstwach MapLibre. Z kafla wykorzystuje kategorię (`subclass` lub `class`), nazwę, markę i — jeśli kafel ją zawiera — `osm_id`. Gdy kilka punktów leży pod dotknięciem, karta pozwala wybrać właściwy obiekt.

## Pobieranie szczegółów z OpenStreetMap

Szczegóły są uzupełniane dopiero dla karty POI. Najpierw karta pokazuje dostępne dane wyszukiwania lub mapy, a w tle wykonuje żądanie do `OpenStreetMapPlaceDetailsProvider`.

1. Aplikacja tworzy tożsamość miejsca z dostępnym ID OSM lub MapKit, nazwą, kategorią, marką, operatorem, adresem i współrzędnymi. Dla znanego obiektu OSM klucz cache opiera się na typie i identyfikatorze (`node`, `way` albo `relation`); MapKit ma osobny klucz trwałego ID. Gdy stabilnego ID brak, klucz obejmuje źródło, znormalizowaną nazwę/kategorię i współrzędne.
2. Jeżeli odpowiedź wyszukiwania Overpass zawierała już tagi obiektu, aplikacja od razu zapisuje wybrane szczegóły do tego samego cache. Nie trzeba wtedy ponownie pobierać tego obiektu.
3. Gdy znany jest typ i ID OSM, żądanie Overpass wskazuje ten konkretny obiekt. Gdy ID nie ma, aplikacja pobiera nazwane obiekty w promieniu 150 m i ocenia kandydatów po zgodności nazwy, marki/operatora, kategorii, adresu i odległości. Rozbieżny numer budynku odrzuca kandydata. Dla POI z kafla OpenFreeMap wymagane jest również zgodne numeryczne ID, zgodna nazwa i odległość do 150 m; dla pozostałych dopasowań powyżej 40 m wymagana jest ścisła zgodność nazwy/marki oraz kategorii lub adresu. Uwzględniane są też `official_name`, `short_name` i rozdzielone średnikami `alt_name`; niejednoznaczne oddziały i sprzeczne numery budynków są odrzucane.
4. Overpass zwraca JSON z tagami (`out center tags`). Aplikacja odrzuca błędy HTTP, niepoprawną odpowiedź i odpowiedź zawierającą komunikat `remark` jako brak wiarygodnego wyniku.

Z tagów OSM budowany jest model `PlaceDetails`:

| Pole karty | Tag OSM |
| --- | --- |
| Nazwa | `name`, z fallbackiem do `brand` lub nazwy już widocznej w karcie |
| Marka i operator | `brand`, `operator` |
| Kategoria | pierwszy dostępny z `amenity`, `shop`, `tourism`, `leisure`, `office`, `craft`, `historic` |
| Adres | `addr:full` albo złożenie ulicy, numeru, dzielnicy, kodu pocztowego i miejscowości; we wsi bez ulic „Miejscowość numer” z `addr:place` lub `addr:city` |
| Godziny otwarcia | `opening_hours` |
| Telefon, strona i e-mail | `contact:phone` / `phone` / `contact:mobile` / `mobile`, `contact:website` / `website` / `url` / `contact:url`, `contact:email` / `email`; z kilku numerów lub adresów przycisk używa pierwszego |
| Kuchnia, płatność, złącza ładowania, toaleta | `cuisine`, `payment:*`, `socket:*`, `toilets` |
| Zdjęcie lub logo | `image` z `image:attribution` (deklarowana licencja musi być rozpoznana i dopuszczalna; NC/ND są odrzucane; bez deklaracji karta pokazuje brak informacji o licencji); potem `wikimedia_commons` lub `wikidata` → `P18`; logo marki z `brand:wikidata` / `operator:wikidata` → `P154` |
| Dostępność i udogodnienia | `wheelchair`, `parking`, `drive_through`; dla parkingów także dedykowane tagi opłat, dostępu, godzin, limitu postoju, pojemności i stron ulicy |

Wartości techniczne OSM są tłumaczone w `OSMValueText`; nieznana wartość rodzaju, nawierzchni lub dostępu nie jest pokazywana. Obiekt zmapowany dwukrotnie (punkt i budynek do 25 m od siebie, ta sama nazwa i kategoria, bez sprzecznych danych) jest traktowany jako jedno miejsce; wybierany jest wpis z większą liczbą tagów.

Pola nieobecne w OSM pozostają puste. Zdjęcia mają osobny resolver opisany niżej; zdjęcia nie są dopasowywane wyłącznie po nazwie. Przy brakujących godzinach karta może odczytać dane strukturalne ze strony placówki, zgodnie z zasadami poniżej.

Gdy wynik wyszukiwania ma identyfikator OSM, szczegóły są pobierane po tym identyfikatorze. Dla wyniku Apple Maps bez identyfikatora OSM aplikacja szuka w promieniu 150 m po nazwie (w tym lokalizowanej), marce lub operatorze, a następnie ocenia odległość, kategorię i adres. Karta pozwala wymusić ponowne pobranie, gdy usługa nie zwróciła danych albo dopasowanie się nie powiodło.

## Zdjęcia POI

Jedno zdjęcie pojawia się wyłącznie po rozwinięciu karty wybranych atrakcji, obiektów kultury, restauracji, hoteli, parków i większych obiektów handlowych. Zwinięta lista wyników i ekran prowadzenia nie pobierają ani nie pokazują zdjęć. Dla pozostałych kategorii karta pokazuje logo marki, jeśli jego identyfikator Wikidata jest zapisany w OSM, a w innym przypadku ikonę kategorii.

`PlacePhotoResolver` używa kolejno:

1. tagu OSM `image`, gdy zawiera `image:attribution`; podana licencja musi być rozpoznaną licencją CC0, domeną publiczną, CC BY lub CC BY-SA (NC/ND i nierozpoznane licencje są odrzucane). Gdy licencji brakuje, karta jawnie pokazuje „Licencja niepodana”; bezpieczny adres podanej licencji jest klikalny;
2. pliku wskazanego w `wikimedia_commons`;
3. encji OSM `wikidata`, jej właściwości `P18` i metadanych Wikimedia Commons;
4. statycznego podglądu Apple Look Around;
5. logo marki z `brand:wikidata` lub `operator:wikidata`, właściwości `P154` i Wikimedia Commons;
6. ikony kategorii.

Commons zwraca miniaturę do karty, stronę pliku, autora lub informację o atrybucji i nazwę licencji. Zdjęcie z Commons jest używane tylko wtedy, gdy odpowiedź zawiera nazwę licencji oraz autora/atrybucję (wyjątkiem są licencje CC0 i domena publiczna). Resolver próbuje kolejno dostępne źródła Commons i Wikidata, więc błędny plik nie blokuje następnego źródła. Podpis zdjęcia prowadzi do strony pliku Wikimedia Commons, a jeśli API udostępnia bezpieczny adres licencji, jej nazwa prowadzi bezpośrednio do tekstu licencji. API Wikimedia otrzymuje identyfikator aplikacji z adresem repozytorium. Wyniki pozytywne są przechowywane w pamięci aplikacji przez 7 dni, a brak zdjęcia przez 5 minut; pamięć ogranicza się do 256 ostatnio używanych wpisów. Przycisk ponowienia pomija cache zdjęcia i cache braku wyniku. Obraz ładuje się dopiero po otwarciu szczegółów. Jeżeli obraz źródłowy nie pobierze się, karta próbuje uzyskać statyczny podgląd Apple Look Around; bez dostępnej sceny pokazuje ikonę kategorii i nazwę miejsca zamiast bez końca wyświetlać wskaźnik ładowania. Przycisk „Rozejrzyj się” otwiera interaktywną scenę.

W ramach obsługi zdjęć współrzędne są wysyłane do Apple przy próbie uzyskania Look Around. Zapytanie Wikidata używa identyfikatora encji OSM, a zapytanie Wikimedia Commons — wskazanego pliku; aplikacja nie wysyła nazwy miejsca do wyszukiwarki zdjęć. Jeśli karta użyje bezpośredniego tagu `image=*`, obraz pobiera host wskazany w tym tagu i widzi zwykłe żądanie sieciowe urządzenia; współrzędne nie są mu przekazywane osobno. Źródła płatne Google Places i Foursquare nie są używane.

## Godziny otwarcia i ich interpretacja

Podstawowym źródłem godzin jest tekstowy tag OSM `opening_hours`; brakujące godziny karta próbuje uzupełnić ze strony placówki i powiązanej encji Wikidata. Dla parkingu mogą być również dostępne osobne `opening_hours` ogólne oraz tagi godzin dla poszczególnych stron ulicy (`parking:left:opening_hours`, `parking:right:opening_hours`, `parking:both:opening_hours`). Karta parkingu prezentuje te warunki w sekcji parkowania, zamiast powielać ogólne godziny POI.

`PlaceOpeningHours` zachowuje oryginalny tekst i deleguje interpretację składni OSM do lokalnie dołączonej biblioteki `opening_hours.js`. Biblioteka obsługuje reguły dni tygodnia, przedziały przekraczające północ, wyjątki i dni świąteczne, okresy sezonowe, reguły `open` / `off` oraz godziny związane ze wschodem i zachodem słońca. Współrzędne miejsca i — gdy OSM je udostępnił — kod kraju są przekazywane parserowi do reguł geograficznych i świątecznych. Parser oraz SunCalc są zasobami lokalnymi, więc samo obliczenie nie wymaga dodatkowego żądania sieciowego.

Strefa czasowa pochodzi najpierw z wyniku MapKit. Jeśli brakuje strefy lub kraju, aplikacja odpytuje `MKReverseGeocodingRequest` dla współrzędnych i zachowuje oba pola w pamięci miejsca. Kod kraju jest potrzebny m.in. do polskich świąt; brak `addr:country` w OSM nie musi już blokować ich obliczenia. Jeżeli strefy nie da się ustalić, karta pokazuje tekst godzin bez statusu otwarcia, żeby nie pomylić czasu telefonu z czasem lokalnym sklepu. Status i tygodniowy rozkład są liczone na rzeczywistych znacznikach czasu, a lokalne operacje JavaScript `Date` korzystają z systemowego kalendarza strefy miejsca. Nie przestawiamy zegara procesu ani nie przenosimy dat na strefę telefonu. Współrzędne trafiają do biblioteki jako tekst wymagany przez jej interfejs Nominatim; dzięki temu reguły słoneczne nie używają zastępczych 06:00/18:00. Czas kolejnej zmiany jest poprawnie odczytywany z pola `nextChange`. Jeśli iterator nie potrafi bezpiecznie wyliczyć kolejnej zmiany w powtórzonej godzinie jesiennej, karta pokazuje sam bieżący status. Interfejs interfejs przypomina, że dane mogą różnić się w święta.

W panelu stacji paliw przy trasie godziny są także używane w filtrach „otwarte teraz” i „całodobowe”. Filtr „otwarte teraz” przepuszcza tylko kandydatów, których zapis dał się zinterpretować jako otwarte i dla których strefa czasowa jest znana; brak strefy, godzin lub poprawnej interpretacji nie jest traktowany jako potwierdzenie otwarcia.

Dołączony `opening_hours.js` jest wydaniem 3.14.0 na licencji LGPL-3.0-only; SunCalc jest na licencji BSD 2-Clause. Informacje i teksty obu licencji są w katalogu `NaviAstra/Resources/Vendor/OpeningHours`.

## Bezpłatne uzupełnienia godzin — od wersji iOS 1.1.136

Uzupełnienia uruchamiają się po pokazaniu podstawowych szczegółów wybranej karty. Nie opóźniają wyświetlenia odpowiedzi OSM i nie odświeżają listy miejsc masowymi żądaniami. Zmiana karty anuluje jej zadanie; spóźniony wynik nie zastępuje danych nowej karty ani nowszego wpisu cache. Brak godzin pozostaje jawny.

### Strona placówki i Schema.org

Dla brakujących godzin używamy adresu `website` z istniejących danych miejsca. Odczytujemy wyłącznie skrypty JSON-LD z HTML; nie uruchamiamy JavaScriptu ani nie przeszukujemy podstron. Warunkiem dopasowania jest zgodna nazwa oraz współrzędne do 100 m albo pełna ulica, numer budynku i miejscowość. Sprzeczny numer odrzuca rekord także przy bliskich współrzędnych. Dane centrali bez zgodnej placówki nie są przenoszone na oddział.

Obsługiwane są [openingHours](https://schema.org/openingHours), [openingHoursSpecification](https://schema.org/OpeningHoursSpecification) oraz datowane nadpisania [specialOpeningHoursSpecification](https://schema.org/specialOpeningHoursSpecification): kilka przedziałów dziennie, godziny przez północ, jednoznaczne godziny całodobowe i zamknięcia w podanych datach. Niepełne daty ważności, sprzeczne lub nakładające się wyjątki, mieszane reprezentacje i nieobsługiwane warunki nie tworzą statusu otwarcia. Sam sezonowy harmonogram bez reguł na resztę roku jest odrzucany. Połączenie datowanych wyjątków z godzinami przez północ pozostaje nieznane, ponieważ prosty wyjątek daty w OSM może pozostawić nocną kontynuację na następny dzień. Przyjęty harmonogram przechodzi przez ten sam parser i polskie formatowanie co OSM.

Pobieranie wymaga publicznego adresu HTTPS bez hasła; odrzucamy adresy IP i lokalne domeny. Przekierowania są ograniczone do tego samego hosta lub jego aliasu `www`, najwyżej pięć razy. Klient najpierw uwzględnia [robots.txt](https://www.rfc-editor.org/rfc/rfc9309.html); przy niedostępnej polityce, zakazie albo wymaganym opóźnieniu pomija stronę. Obsługuje `Allow`, `Disallow`, grupę NaviAstra/ogólną, wzorce i kodowanie ścieżek. Jednocześnie pobierana jest jedna strona. HTML ma limit 1 MB, robots.txt 64 kB; odpowiedzi 429/503 respektują `Retry-After`. Nie ma cookies, logowania, klucza, płatnego API ani backendu. Cache wyniku/braku danych trwa 6 godzin, robots.txt 24 godziny.

To bezpłatny odczyt faktów opublikowanych przez daną placówkę, a nie zbiorcza otwarta baza z jedną licencją. Schema.org określa format; nie udziela licencji na zawartość wszystkich stron. Obowiązują warunki wydawcy, a robots.txt nie zastępuje licencji. Nie kopiujemy treści artykułów, zdjęć ani całych stron do bazy. Pokrycie zależy od obecności JSON-LD i jednoznacznej identyfikacji oddziału; strona oparta wyłącznie na JavaScript, bez danych strukturalnych lub z zabronionym pobieraniem nie dostarczy godzin. Nie zmierzono procentowego wzrostu pokrycia Polski.

### Wikidata

[Wikidata — dostęp do danych](https://www.wikidata.org/wiki/Wikidata:Data_access) i [licencja CC0](https://www.wikidata.org/wiki/Wikidata:Licensing) pozwalają na bezpłatny odczyt strukturalnych danych, bez konta, karty i klucza. Korzystamy z Action API `wbgetentities`, nie z płatnego Wikimedia Enterprise. Zapytanie zawiera tylko identyfikator `wikidata` wybranego obiektu OSM; nie wysyła nazwy, adresu ani współrzędnych urządzenia. Nie używamy `brand:wikidata`, wyszukiwania po samej nazwie ani zgadywania oddziału. Dodatkowo wymagana jest zgodna ziemska współrzędna do 250 m od miejsca.

Uzupełniamy brakujący telefon (`P1329`), jednoznaczną stronę (`P856`) i proste całoroczne [dni otwarcia P3025](https://www.wikidata.org/wiki/Property:P3025) z godzinami `P8626`/`P8627`. Pory dnia są przeliczane ze strukturalnego indeksu czasu `P4895`, bez interpretowania angielskich etykiet. Odrzucamy wycofane twierdzenia i nieobsługiwane kwalifikatory. [Zamknięcia P3026](https://www.wikidata.org/wiki/Property:P3026), zarówno samodzielne, jak i przy harmonogramie, wyłączają automatyczną interpretację, podobnie jak sezonowość. Jeśli jest jednoznaczny link referencyjny, karta udostępnia go do sprawdzenia godzin.

Karta pokazuje źródło i zakres uzupełnionych pól, czas pobrania oraz dostępną datę edycji rekordu. Edycja rekordu nie potwierdza świeżości godzin. Dane OSM mają pierwszeństwo. Publiczne API nie ma SLA; [obecne limity](https://www.mediawiki.org/wiki/Wikimedia_APIs/Rate_limits) dla klienta identyfikującego się User-Agent to 200 żądań/min, współdzielone według zasad dostawcy i mogące się zmienić. Nowy klient wykonuje tylko jedno żądanie naraz, co najmniej co 1,1 s, łączy odczyty zależnych encji, cache'uje je przez godzinę i respektuje `Retry-After`.

Pomiar 27.10.2026: zapytanie `SELECT (COUNT(DISTINCT ?item) AS ?count) WHERE { ?item wdt:P17 wd:Q36; p:P3025 ?hours. }` zwróciło 47 obiektów. To obiekty z bezpośrednim oznaczeniem kraju Polska; nie jest to pełny spis wszystkich encji w Polsce ani liczba użytecznych, aktualnych harmonogramów. Wikidata pozostaje wąskim uzupełnieniem. Otwarty zbiór Foursquare nie został dołączony jako źródło godzin: atrybut `hours` znajduje się w [płatnym zestawie Premium](https://docs.foursquare.com/data-products/docs/places-pro-and-premium).

## Cache, odświeżanie i błędy

Szczegóły są przechowywane lokalnie w pliku `Application Support/NaviAstra/place-details-cache.json`. Cache ma osobne okresy świeżości: identyfikacja, kategoria i adres — 30 dni; kontakt — 7 dni; dostęp i parkowanie — 3 dni; godziny otwarcia — 12 godzin. Cache zapamiętuje również, kiedy dana grupa została sprawdzona bez znalezienia pól; po upływie jej terminu aplikacja ponawia próbę zamiast traktować brak danych jako świeży bez końca. Wpis po terminie może zostać pokazany od razu podczas odświeżania. Cache ogranicza się do 1000 najnowszych pozycji. Poprawna odpowiedź bez dopasowania nie jest ponawiana na kolejnych lustrzanych serwerach. Failover należy wyłącznie do wspólnego transportu Overpass; usunięto drugą pętlę dostawcy szczegółów i dodatkowego pośrednika. Odpowiedzi 406/429 oraz 503 z nagłówkiem odczekania ustawiają cooldown; `Retry-After` obsługuje zarówno sekundy, jak i datę HTTP. Niejednoznaczne dopasowanie jest pamiętane przez 5 minut, awarie przez 30 sekund; ręczne ponowienie je pomija. Identyczne aktywne żądania są współdzielone. Wynik „nie znaleziono pasującego obiektu” jest pamiętany przez 5 minut, aby nie powtarzać bezskutecznie tej samej próby.

Szczegóły OSM karta pobiera najpierw z wybranego w ustawieniach serwera Overpass. Gdy żądanie kończy się błędem, przekracza limit czasu albo serwer nie ma pasującego obiektu, aplikacja próbuje kolejno publiczne instancje Overpass Private.coffee i VK Maps. Połączenia są sekwencyjne, a przy powodzeniu dane są zapisywane w tym samym cache. Dostępność tych instancji zależy od ich operatorów; lista pochodzi z [dokumentacji OpenStreetMap](https://wiki.openstreetmap.org/wiki/Overpass_API#Public_Overpass_API_instances).

Jeśli odświeżenie się nie powiedzie, karta zachowuje dane już dostępne. Komunikat o błędzie i przycisk ponowienia są widoczne również wtedy, gdy karta ma informacje do wyświetlenia; komunikat wskazuje, że mogą być nieaktualne. Brak tagu oznacza brak informacji w źródle, a nie stan przeciwny: brak `opening_hours` nie znaczy, że sklep jest zamknięty; brak tagu opłaty nie znaczy, że parking jest bezpłatny.

Panel szczegółów na mapie iOS otwiera się w trybie średnim. Nazwa, dojazd, adres i godziny znajdują się nad informacjami dodatkowymi, a główna akcja trasy jest przypięta na dole. Przycisk „Wszystkie szczegóły” rozwija panel; zdjęcia i Look Around pojawiają się w pełnym widoku. Zwijanie do skrótu zachowuje pobrane dane i stan karty. Pełna analiza hierarchii, sposobu otwierania i zmian jest w [POI_UX_REVIEW.md](POI_UX_REVIEW.md).

## Ograniczenia i prywatność żądań

OpenStreetMap jest edytowaną społecznościowo bazą, więc kompletność i aktualność godzin, adresów oraz kontaktu zależą od jej danych. Photon i publiczny Overpass mogą być czasowo niedostępne lub limitować ruch. W repozytorium nie ma własnego katalogu sklepów, synchronizacji z sieciami handlowymi ani danych o bieżącym działaniu placówki.

Zapytanie tekstowe i przybliżony obszar wyszukiwania trafiają do używanych usług wyszukiwania. Szybkie wyszukiwanie wokół pozycji lub celu może wysłać do MapKit kategorię i współrzędne, jeśli Overpass nie zwróci miejsc. Przy dociąganiu szczegółów Overpass dostaje identyfikator i typ obiektu OSM, jeśli są dostępne; w przeciwnym razie dostaje współrzędne do pobrania obiektów w pobliżu. Dopasowanie nazwy, operatora, kategorii i adresu odbywa się w aplikacji po pobraniu odpowiedzi. Aplikacja nie wysyła do Overpass nazwy sklepu jako części zapytania o szczegóły. Podczas planowania trasy do wybranego POI współrzędne miejsca trafiają też do Overpass w zapytaniu o parkingi, główne wejścia i drogi serwisowe w promieniu 250 m; jeśli dostępny jest identyfikator OSM, żądanie obejmuje również ten obiekt. Gdy wynik OSM nie ma strefy czasowej, współrzędne wybranego POI mogą zostać wysłane do odwrotnego wyszukiwania MapKit, aby ustalić lokalny czas.

Najważniejsze miejsca w kodzie:

- `NaviAstra/Search/SearchEngine.swift` — rozpoznanie intencji wyszukiwania, łączenie wyników oraz zapytania POI do Overpass;
- `NaviAstra/Search/SearchProvider.swift` — Photon i Apple MapKit;
- `NaviAstra/Maps/MapLibreView.swift` — wybór POI na mapie;
- `NaviAstra/Places/PlaceDetailsProvider.swift` — tożsamość miejsca, dopasowanie obiektu OSM, pobranie tagów i cache;
- `NaviAstra/Places/PlacePhotoProvider.swift` — filtrowanie zdjęć, atrybucja Wikimedia i fallback Look Around;
- `NaviAstra/Places/PlaceOpeningHours.swift` — adapter parsera składni OSM, kalendarz lokalny i tygodniowe przedziały;
- `NaviAstra/Places/PlaceTimeZoneResolver.swift` — ustalanie strefy miejsca przez MapKit;
- `NaviAstra/Resources/Vendor/OpeningHours/opening_hours.js` i `NaviAstra/Resources/Vendor/OpeningHours/suncalc.js` — lokalne zasoby parsera i obliczeń słońca;
- `NaviAstra/THIRD_PARTY_NOTICES.txt` — informacje o licencjach dołączonych bibliotek;
- `NaviAstra/Places/PlaceDetailsView.swift` — prezentacja szczegółów oraz godzin;
- `NaviAstra/Places/NearbyPlaceProvider.swift` — pobliskie kategorie i POI wyszukiwane wzdłuż trasy.


## Parking przy celu

Od iOS 1.1.221 (223) trasa samochodowa ma podpowiedź parkingu z OpenStreetMap. Zapytanie obejmuje `amenity=parking` do 600 m od celu, ulice z tagami `parking:left/right/both` lub starszymi `parking:lane:*` do 400 m oraz nazwy ulic. Wynik jest przechowywany przez godzinę.

Lista pomija miejsca prywatne, dla klientów, mieszkańców, pracowników, dostaw i na zezwolenie, zakazy postoju, garaże boksowe, miejsca tylko dla autokarów lub osób z niepełnosprawnością oraz parkingi zamknięte o godzinie przyjazdu. Wiele małych pól przy jednej ulicy z tą samą opłatą to jedna pozycja, w miejscu najbliższym celu.

Czas dojścia pochodzi z pieszej macierzy Valhalla do wejścia celu, a nie z odległości w linii prostej. Pozycje powyżej 15 minut odpadają. Gdy usługa nie odpowie, wiersz podaje brak czasu dojścia. Podpowiedź to trzy najkrótsze dojścia. Jeśli żadne nie jest bezpłatne, trzecie miejsce zajmuje bezpłatny parking do 10 minut pieszo.

Opłata jest oceniana na godzinę przyjazdu:

| Zapis w OSM | Tekst w aplikacji |
|---|---|
| `fee=no` | Bezpłatny |
| `fee=yes`, opcjonalnie `charge` | Płatny, z ceną za godzinę lub dzień |
| `fee:conditional=yes @ (godziny)` bez `fee=yes` | Płatny albo „O tej porze bez opłat” |
| Warunek złożony lub sprzeczny z `fee` | Opłata zależy od godziny |
| Brak danych | Brak danych o opłacie |

Podpowiedź pojawia się w trzech miejscach:

- w podglądzie trasy;
- na karcie podczas ostatnich 2,5 km lub 5 minut jazdy, raz na podróż i na 25 sekund, bez komunikatu głosowego;
- w arkuszu „Parking przy celu” z panelu jazdy. Gdy w pobliżu nic nie ma, arkusz szuka jak dotąd do 2 km.

Karta nie pojawia się przed domem, pracą, stacją paliw, ładowarką ani parkingiem, przed niezaliczonym przystankiem i gdy trasa prowadzi już na niepłatny plac tego miejsca. Pytanie o szybszą trasę ma pierwszeństwo. Kartę wyłącza **Ustawienia → Trasy i pojazd → Podpowiadaj parking przed dojazdem**.

Wybór parkingu zmienia koniec trasy, ale aplikacja pamięta właściwy cel. „Jedź prosto do celu” cofa wybór, a po zaparkowaniu panel przyjazdu ma przycisk „Prowadź pieszo”.

Aplikacja nie zna liczby wolnych miejsc. Opłaty w OSM często nie mają godzin, dlatego parking opisany jako płatny może być w nocy lub w święto bezpłatny. Rozstrzyga znak na miejscu.

Pliki: `NaviAstra/Places/DestinationParking.swift` (dane i reguły), `NaviAstra/Navigation/NavigationSession+DestinationAdvice.swift` (kiedy pokazać), `NaviAstra/Navigation/UI/DestinationAdviceViews.swift` (widoki).

## Godziny otwarcia o przyjeździe

Od iOS 1.1.221 (223) podgląd trasy i nawigacja we wszystkich środkach transportu porównują godziny otwarcia celu z przewidywaną godziną wejścia. Uwzględniają wybrany czas wyjazdu lub przyjazdu, bieżące opóźnienie i dojście z parkingu, w strefie czasowej miejsca.

- „Zamknięte o przyjeździe” podaje też, kiedy miejsce się otworzy.
- „Zamyka się tuż po przyjeździe” pojawia się, gdy do zamknięcia zostanie najwyżej 15 minut.

Uwaga jest w podglądzie i w panelu jazdy. Podczas prowadzenia pokazuje się też raz jako karta na 15 sekund, jeśli nie była wcześniej widoczna w podglądzie. Brak godzin, nieczytelny zapis, nieznana strefa i godziny niepewne nie dają uwagi. Dom i praca są pomijane. Źródła godzin i czas ich ważności są takie jak w karcie miejsca. Godziny bez reguły dla świąt mogą nie wykryć zamknięcia w święto.

## Zaparkowany samochód

### Zapis automatyczny

Podczas prowadzenia samochodem aplikacja zapisuje miejsce auta bez pytania w dwóch sytuacjach:

- po dojeździe do celu;
- po rozłączeniu telefonu z CarPlay, Bluetooth lub USB, gdy auto stoi albo ostatni odczyt GPS ma więcej niż 10 sekund, na przykład w garażu. Odczyt starszy niż 15 minut jest pomijany.

Miejsce zapisane w tej samej podróży nie jest zastępowane późniejszym dojazdem, bo kierowca może już iść do celu pieszo. Jeśli telefon rozłączy się z autem w ciągu 15 minut po dojeździe, a aplikacja nadal działa, pinezka przesuwa się na dokładniejszą pozycję. System nie odróżnia radia w aucie od słuchawek Bluetooth, dlatego sygnał rozłączenia nie działa poza prowadzeniem i ekranem dojazdu. Zamknięta aplikacja niczego nie zapisuje.

Gdy podczas prowadzenia samochodem auto odjedzie z zapisanego miejsca na ponad 150 m, pinezka znika. Spacer ani pojedynczy błędny odczyt GPS jej nie usuwają.

Panel przyjazdu pokazuje „Miejsce auta zapisane” z przyciskami „To nie tu” i „Szczegóły”. Automat wyłącza się w **Ustawienia → Trasy i pojazd → Zapisuj miejsce auta automatycznie**. Wtedy panel pyta „Zaparkowałeś tutaj?”.

### Zapis ręczny i poprzednie miejsce

Przycisk z literą P na mapie zapisuje bieżącą pozycję. Gdy ostatni odczyt jest starszy niż 15 sekund, aplikacja pobiera nowy, a po dojeździe może użyć miejsca dojazdu z ostatnich 5 minut. Punkt można też wskazać przytrzymaniem mapy. Jeśli auto jest już zapisane, do wyboru jest nowe parkowanie albo poprawa samego położenia z zachowaniem notatki i czasu końca.

Ostatnie zastąpione lub opuszczone miejsce jest przechowywane przez 48 godzin. Przywraca je karta auta oraz menu po przytrzymaniu przycisku auta. „Usuń miejsce parkowania” kasuje także poprzednie miejsce.

Dane są zapisywane lokalnie w `parked-car.json` i `parked-car-previous.json`. Starsze zapisy pozostają obsługiwane. Adres pochodzi z usługi GUGiK.

### Karta auta i pinezka

Karta pokazuje czas i dystans dojścia, a bez trasy odległość w linii prostej. Poniżej są prowadzenie pieszo, wskazówki (poziom, sektor, numer, notatka), czas parkowania, udostępnianie miejsca i „Stoję przy aucie, popraw miejsce”. Udostępnienie wysyła link do Google Maps, adres i zapisane wskazówki, dopiero po wybraniu odbiorcy. Usunięcie wymaga potwierdzenia. Karta iOS nie wczytuje ani nie dodaje zdjęć, a starsze zdjęcia pozostają zapisane razem z miejscem.

Pinezka pokazuje „do 14:30”, gdy koniec parkowania przypada dzisiaj, a w pozostałych przypadkach godzinę lub datę zapisu.

Dojście wyznacza skonfigurowany dostawca routingu. Karta odświeża trasę co 30 sekund i pozycję co 10 sekund. Prowadzenie do auta jest niedostępne w trakcie innej nawigacji.

### Koniec parkowania

Przyciski „30 min”, „1 godz.” i „2 godz.” ustawiają koniec, a potem go przedłużają. Domyślnie powiadomienie przychodzi 10 minut wcześniej. W edycji można wybrać inne wyprzedzenie, chwilę końca albo brak przypomnienia. Gdy na wcześniejsze przypomnienie jest za późno, przychodzi ono w chwili końca. Dotknięcie otwiera kartę auta. Zmiana, usunięcie lub zastąpienie miejsca aktualizuje albo odwołuje przypomnienie. Pierwsze ustawienie czasu prosi o zgodę na powiadomienia, a jej brak widać w karcie.

Pliki: `NaviAstra/Places/ParkedCarMonitor.swift` (zapis i odjazd), `CarAudioDisconnectObserver.swift` (rozłączenie), `ParkedCarReminder.swift` (powiadomienie), `UI/ParkedCarDetailsSheet.swift` (karta).
