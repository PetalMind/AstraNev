# Paleta barw NaviAstra — Slate & Signal

Dokument opisuje semantyczny system kolorów aplikacji oraz kartografię MapLibre. Wartości pochodzą ze wspólnych tokenów i odpowiadają stanowi kodu na 22 grudnia 2026 r.

## Zasady systemu

- **Mapa jest neutralna.** Niska saturacja i różnice jasności budują obraz bazowy; kolor sygnalizuje trasę, wybraną rzecz albo stan.
- **Kolor ma stałe znaczenie.** Fiolet oznacza markę i wybór, niebieski trasę i płynny ruch, cyan bieżącą pozycję, a żółty, pomarańczowy i czerwony spowolnienia lub alerty. Zielony oznacza sukces.
- **Hierarchia trasy zależy od trybu mapy.** W dzień aktywna trasa jest ciemniejsza od dróg. W nocy trasa jest jaśniejsza od przygaszonych dróg. Podczas prowadzenia główne drogi MapLibre w nocy dodatkowo ciemnieją.
- **Kolor nie jest jedynym nośnikiem informacji.** Wykorzystujemy także szerokość i wzór linii, obrys, ikonę, kształt markera i osobne badge'e.
- **Kolor linii transportowej opisuje przewoźnika.** Opóźnienie lub punktualność jest oddzielnym stanem i badge'em.

Główne tokeny znajdują się w `NaviAstra/App/ColorPalette.swift`, a systemowy `AccentColor` wskazuje kolor marki. Renderery mapy korzystają z tych samych wartości.

## Marka, nawigacja i pozycja

| Rola | Dzień | Noc | Zastosowanie |
| --- | --- | --- | --- |
| Marka, CTA i zaznaczenie | `#8B2FE0` | `#C08BFF` | AccentColor, główne akcje, wybrany POI i aktywne zaznaczenie. |
| Aktywna trasa — domyślny przebieg | `#1E5FE0` | `#5AA2FF` | Jedyny mocny niebieski przebiegu trasy; ma kontrastowy obrys. Odcinki transportu publicznego zachowują kolor przewoźnika. |
| Trasa alternatywna w podglądzie | `#6C8CD9` | `#4F74B8` | Cieńsza, ciągła linia w spokojniejszym błękicie, z białym lub ciemnym obrysem. |
| Element neutralny i dalszy odcinek | `#8592A0` | `#5D6B78` | Odcinki po następnym przystanku, tory i granice. |
| Bieżąca pozycja | `#00B8D9` | `#22D3EE` | Wyłącznie „ja”; biały pierścień, ciemny zewnętrzny obrys/cień. |
| Dokładność GPS | ten sam cyan co pozycja | ten sam cyan co pozycja | Halo z kryciem 15%. |
| Trasa piesza | `#3F4E5C` | `#B5C2CD` | Linia kropkowana/przerywana; odróżnia się też kształtem kreski. |
| Trasa rowerowa | `#00A37A` | `#2BD9A8` | Zielona linia z jasnym obrysem i subtelnym wzorem. |
| Fallback koloru transportu | `#8592A0` | — | Neutralna wartość tylko wtedy, gdy GTFS/Transitous nie podaje koloru. |
| Przystanek i grupa przystanków | `#286DB5` | `#82B4EC` | Kolor transportu publicznego wspólny z miejscami; przystanki trasy przejmują kolor aktywnej trasy. |

Początek i cel odróżnia przede wszystkim kształt: `A`/okrąg dla początku, pin lub flaga dla celu. Początek nie ma własnego fioletu ani czerwieni. Jeśli początek trasy jest bieżącą pozycją, pozostaje cyanowym znacznikiem „ja”.

## Ruch i stany

| Znaczenie | Kolor | Dodatkowe kodowanie |
| --- | --- | --- |
| Płynnie | `#5AA2FF` | Niebieska linia trasy. |
| Wolniej | `#F5C227` | Średnia szerokość. |
| Korek | `#FF8A1F` | Grubsza linia. |
| Duży korek / ruch zatrzymany | `#E5383B` | Gruba, przerywana linia. |
| Zamknięcie | `#7A1F2B` | Ikona zakazu i zakreskowana/przerywana geometria. |
| Sukces | `#2BB673` | Zapis, dotarcie i prawidłowy stan. |
| Ostrzeżenie | `#F5A524` | Warunki, roboty i stan wymagający uwagi. |
| Zagrożenie | `#E5383B` | Wypadek i poważne zagrożenie. |
| Informacja | `#3B82F6` | Informacyjny stan bez alarmu ani opóźnienia. |
| Czerwień znaku drogowego | `#D10A14` | Wyjątek dla realistycznego rysunku znaku; nie jest ogólnym tokenem Danger. |
| Żółty i niebieski znaku drogowego | `#FDBE0B`, `#0B3F9E` | Wyłącznie tarcze znaków, takie same w dzień i w nocy. |
| Tablice i tarcze dróg | zielony `#00703C`, niebieski `#0A4DA3`, czerwony `#C8102E`, żółty `#FFD100` | Wyłącznie tablica przed zjazdem, takie same w dzień i w nocy. |
| Szybszy wariant na mapie | `#1B7F4D` | Etykieta z białym tekstem podczas jazdy. |

Incydenty używają wspólnych tokenów `Warning` i `Danger`; nie utrzymujemy osobnego odcienia czerwieni dla każdego źródła. Zamknięcie ma własny ciemny burgund wyłącznie dlatego, że dodatkowo otrzymuje ikonę zakazu i wzór kreskowany. Stan przewoźnika lub opóźnienie transportu publicznego pokazujemy osobnym badge'em, więc czerwona linia GTFS nadal oznacza wyłącznie linię przewoźnika.

## Powierzchnie interfejsu

| Element | Dzień | Noc |
| --- | --- | --- |
| Kontrolka nad mapą (`astraGlass`) | Liquid Glass bez odcienia | Liquid Glass bez odcienia |
| Panel z krytyczną treścią (`astraPanel`) | Liquid Glass z bielą, domyślnie 45% | Liquid Glass z `#0B121B`, domyślnie 45% |
| Płytka treści (`astraPlate`, `astraCard`) | Biel 55% | Biel 7,5% |
| Tło pełnego ekranu (`astraCanvas`) | `#EDF0F6` | `#090E16` |
| Zamiennik szkła przy ograniczeniu przezroczystości | `#FFFFFF` | `#131B26` |
| Treść na kolorze akcentu (`astraOnAccent`) | `#FFFFFF` | `#1B0B30` |
| Tekst główny | `#141B22` | `#F2F5F8` |
| Tekst drugorzędny | `#5B6875` | `#9AA8B5` |
| Element nieaktywny | `#B7C0C8` | `#4A5866` |

Szkło jest warstwą pływającą nad mapą, a płytki leżą na nim lub na tle ekranu; szkła nie nakłada się na szkło. Panele z krytyczną treścią (manewr, ETA, odległość) mają gęstszy odcień dobierany parametrem `density`. Przy ograniczeniu przezroczystości lub zwiększonym kontraście szkło i płytki przechodzą na nieprzezroczystą powierzchnię z wyraźną krawędzią. Pełny opis systemu: [Astra Glass](ASTRA_GLASS.md).

## Baza kartograficzna MapLibre

| Warstwa | Dzień | Noc |
| --- | --- | --- |
| Tło | `#F3F2EF` | `#171C24` |
| Budynki bez znanego przeznaczenia | cztery ciepłe odcienie od `#E2E2DD` do `#EBE5DA` | ta sama barwa ustępująca `#101722` (15% dnia) |
| Parki | `#CFE6C3` | `#253D32` |
| Lasy | `#BFDCB4` | `#21362B` |
| Woda | `#A9D5E8` | `#1C3E52` |
| Baseny | `#93DAE8` | `#23566A` |
| Płycizna przy brzegu | `#D3EEF6` | `#2F5A6F` |
| Miękki brzeg na lądzie | `#EFE9D2` | `#33423F` |
| Drogi lokalne z daleka | `#FFFFFF` z obrysem `#D8D5CF` | `#36414D` z obrysem `#0F1319` |
| Drogi główne z daleka — eksploracja | `#FFE9AE` z obrysem `#E3CD94` | `#5A6979` |
| Drogi główne — aktywna nawigacja | jak w eksploracji | `#4C5B6B` |
| Asfalt z bliska | `#D5DAE1` z obrysem `#BDC2C9` | `#3A4552` z obrysem `#4C5763` |
| Oznakowanie poziome | `#FFFFFF` | `#B8C6CB` |
| Chodnik | `#FCFBF9` | `#2A323C` |
| Plac i deptak | `#F1EADD` | `#303742` |
| Ścieżka rowerowa | `#D9E8DF`, w trybie rowerowym `#B5D2C8` | `#2C4143`, w trybie rowerowym `#699594` |
| Droga nieutwardzona | `#E9E0CC` | `#38362F` |
| Krawężnik | `#C9CBCC` | `#46515E` |
| Parking | `#E2E5E9` | `#2D3641` |
| Szyny i podkłady | `#949CA3`, `#C3BDB3` | `#77838E`, `#474E57` |
| Etykiety | `#35414C` | `#D8E0E8` |

Między zoomem 15,4 a 16,6 drogi przechodzą z koloru klasy w kolor asfaltu, na którym widać białe oznakowanie. Od iOS 1.1.200 dotyczy to także nocy: drogi główne wyróżniają się z daleka, a z bliska mają ten sam asfalt co lokalne i szczegółowe. Szerokość dróg rośnie z powiększeniem. Podczas prowadzenia przecznice mają pełne krycie, a nazwy mniejszych ulic 75%. Linia aktywnej trasy rośnie razem z drogą i nie ma białej smugi pośrodku; biały wzór zachowuje tylko trasa rowerowa. Dekoracyjne wzory lasu i fal wody dodają teksturę, ale nie wprowadzają nowego kodu znaczeniowego.

### Łagodniejsza prezentacja wód na iOS — 14 października 2026 r.

Woda korzysta z czystego, spokojnego błękitu. Brzegi zachowują geometrię kafli oraz natywne wygładzanie krawędzi, bez kontrastowego obrysu. Pod wypełnieniem leżą dwie rozmyte linie: jasna płycizna i szerszy, piaskowy brzeg. Wypełnienie przykrywa ich wewnętrzną część, krawędzie kafli oraz styki kolejnych fragmentów tej samej rzeki. Linie rzek i kanałów mają zaokrąglone połączenia i końce oraz niewielkie rozmycie zależne od powiększenia.

Jedna tekstura krótkich, jasnych refleksów pojawia się płynnie między zoomem 12 a 17, bez przełączenia wzoru przy zoomie 15. Podczas prowadzenia jej intensywność spada do 55%. Refleksy respektują filtr bazowej warstwy wody i pomijają zbiorniki okresowe. To statyczna dekoracja, bez symulacji fal ani głębokości. Nazwy akwenów i cieków mają stonowany kolor i delikatne halo; preferowane jest `name:pl`, a w razie jego braku oryginalna nazwa.

## Źródła w kodzie

- `NaviAstra/App/ColorPalette.swift` i `NaviAstra/Assets.xcassets/AccentColor.colorset/Contents.json` — tokeny i akcent marki.
- `NaviAstra/App/UI/Glass/AstraGlass.swift` — szkło, panele, płytki i tło ekranów.
- `NaviAstra/App/UI/NavigationChrome.swift`, `NaviAstra/Navigation/UI/ManeuverLens.swift` — panel prowadzenia i soczewka manewru.
- `NaviAstra/Maps/iOS/MapSurfaceAppearance.swift` — barwy i wymiary jezdni, chodników, parkingów, torów i oznakowania.
- `NaviAstra/Maps/MapLibreStyle.swift` — kolorystyka bazowej mapy i jej uspokojenie podczas prowadzenia.
- `NaviAstra/Maps/iOS/RouteLayerRenderer.swift`, `NaviAstra/Maps/MapLibreView.swift` — kolor, grubość, obrysy i wzory tras.
- `NaviAstra/Traffic/TrafficProvider.swift` i `NaviAstra/Traffic/RouteTrafficMonitor.swift` — kolory ruchu, alerty i zamknięcia.
- `NaviAstra/Maps/PlacePOIMapMarker.swift` — kolory i symbole kategorii miejsc; `NaviAstra/Maps/iOS/MapMarkerAppearance.swift` — tarcza, obwódka, cień i kontrast symbolu.
- `NaviAstra/Maps/RoadSignArtwork.swift` — barwy i rysunki znaków drogowych; `NaviAstra/Maps/RoadSignView.swift` — rozpoznawanie kodów i rysowanie.
- `NaviAstra/Transit/GTFS/GTFSDatabase.swift`, `NaviAstra/Transit/Transitous/TransitousMapper.swift` — kolory przewoźników i dane transportu.
