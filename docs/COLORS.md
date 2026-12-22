# Paleta barw NaviAstra — Slate & Signal

Dokument opisuje semantyczny system kolorów aplikacji oraz kartografię MapLibre. Wartości pochodzą ze wspólnych tokenów i odpowiadają stanowi kodu na 22 grudnia 2026 r.

## Zasady systemu

- **Mapa jest neutralna.** Niska saturacja i różnice jasności budują obraz bazowy; kolor sygnalizuje trasę, wybraną rzecz albo stan.
- **Kolor ma stałe znaczenie.** Fiolet oznacza markę i wybór, niebieski trasę i płynny ruch, cyan bieżącą pozycję, a żółty, pomarańczowy i czerwony spowolnienia lub alerty. Zielony oznacza sukces.
- **Hierarchia trasy zależy od trybu mapy.** W dzień aktywna trasa jest ciemniejsza od białych dróg. W nocy trasa jest jaśniejsza od przygaszonych dróg. Podczas prowadzenia główne drogi MapLibre dodatkowo ciemnieją.
- **Kolor nie jest jedynym nośnikiem informacji.** Wykorzystujemy także szerokość i wzór linii, obrys, ikonę, kształt markera i osobne badge'e.
- **Kolor linii transportowej opisuje przewoźnika.** Opóźnienie lub punktualność jest oddzielnym stanem i badge'em.

Główne tokeny znajdują się w `NaviAstra/App/ColorPalette.swift`, a systemowy `AccentColor` wskazuje kolor marki. Renderery mapy korzystają z tych samych wartości.

## Marka, nawigacja i pozycja

| Rola | Dzień | Noc | Zastosowanie |
| --- | --- | --- | --- |
| Marka, CTA i zaznaczenie | `#8B2FE0` | `#C08BFF` | AccentColor, główne akcje, wybrany POI i aktywne zaznaczenie. |
| Aktywna trasa — domyślny przebieg | `#1E5FE0` | `#5AA2FF` | Jedyny mocny niebieski przebiegu trasy; ma kontrastowy obrys. Odcinki transportu publicznego zachowują kolor przewoźnika. |
| Trasa alternatywna | `#8592A0` | `#5D6B78` | Cieńsza, przygaszona linia; w podglądzie dodatkowo przerywana. |
| Bieżąca pozycja | `#00B8D9` | `#22D3EE` | Wyłącznie „ja”; biały pierścień, ciemny zewnętrzny obrys/cień. |
| Dokładność GPS | ten sam cyan co pozycja | ten sam cyan co pozycja | Halo z kryciem 15%. |
| Trasa piesza | `#3F4E5C` | `#B5C2CD` | Linia kropkowana/przerywana; odróżnia się też kształtem kreski. |
| Trasa rowerowa | `#00A37A` | `#2BD9A8` | Zielona linia z jasnym obrysem i subtelnym wzorem. |
| Fallback koloru transportu | `#8592A0` | — | Neutralna wartość tylko wtedy, gdy GTFS/Transitous nie podaje koloru. |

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
| Tło | `#EEF1F3` | `#0E1620` |
| Zabudowa i budynki | `#E2E7EA` | `#1A2531` |
| Parki i podstawowe pokrycie zielenią | `#D3E6D0` | `#1B3630` |
| Woda | `#BFD9DE` | `#223A46` |
| Drogi lokalne | `#FFFFFF` | `#26343F` |
| Drogi główne — eksploracja | `#FFFFFF` z obrysem `#C3CCD2` | `#3A4B58` |
| Drogi główne — aktywna nawigacja | `#FFFFFF` z obrysem `#C3CCD2` | `#2F3D49` |
| Etykiety | `#2B3640` | `#C5D0D8` |

Podczas aktywnej nawigacji MapLibre przyciemnia drogi bazowe i ich etykiety, aby aktywna trasa pozostała najczytelniejsza. W eksploracji zachowuje jaśniejsze drogi główne. Dekoracyjne wzory lasu i fal wody dodają teksturę, ale nie wprowadzają nowego kodu znaczeniowego.

### Łagodniejsza prezentacja wód na iOS — 14 października 2026 r.

Woda korzysta z przygaszonego błękitu z domieszką zieleni. Brzegi zachowują geometrię kafli oraz natywne wygładzanie krawędzi, bez kontrastowego obrysu. Delikatna, rozmyta linia w kolorze wody znajduje się pod jej wypełnieniem: łagodzi przejście na ląd, a wypełnienie przykrywa wewnętrzną część linii i krawędzie podziału kafli. Linie rzek i kanałów mają zaokrąglone połączenia i końce oraz niewielkie rozmycie zależne od powiększenia.

Jedna tekstura krótkich, jasnych refleksów pojawia się płynnie między zoomem 12 a 17, bez przełączenia wzoru przy zoomie 15. Podczas prowadzenia jej intensywność spada do 55%. Refleksy respektują filtr bazowej warstwy wody i pomijają zbiorniki okresowe. To statyczna dekoracja, bez symulacji fal ani głębokości. Nazwy akwenów i cieków mają stonowany kolor i delikatne halo; preferowane jest `name:pl`, a w razie jego braku oryginalna nazwa.

## Źródła w kodzie

- `NaviAstra/App/ColorPalette.swift` i `NaviAstra/Assets.xcassets/AccentColor.colorset/Contents.json` — tokeny i akcent marki.
- `NaviAstra/App/UI/Glass/AstraGlass.swift` — szkło, panele, płytki i tło ekranów.
- `NaviAstra/App/UI/NavigationChrome.swift`, `NaviAstra/Navigation/UI/ManeuverLens.swift` — panel prowadzenia i soczewka manewru.
- `NaviAstra/Maps/MapLibreStyle.swift` — kolorystyka bazowej mapy i jej uspokojenie podczas prowadzenia.
- `NaviAstra/Maps/iOS/RouteLayerRenderer.swift`, `NaviAstra/Maps/MapLibreView.swift` — kolor, grubość, obrysy i wzory tras.
- `NaviAstra/Traffic/TrafficProvider.swift` i `NaviAstra/Traffic/RouteTrafficMonitor.swift` — kolory ruchu, alerty i zamknięcia.
- `NaviAstra/Maps/PlacePOIMapMarker.swift`, `NaviAstra/Maps/RoadSignView.swift` — wybrane POI i realistyczne znaki.
- `NaviAstra/Transit/GTFS/GTFSDatabase.swift`, `NaviAstra/Transit/Transitous/TransitousMapper.swift` — kolory przewoźników i dane transportu.
