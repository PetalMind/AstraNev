# Astra Glass — język interfejsu iOS

Od iOS 1.1.188 (190) wszystkie ekrany aplikacji i widżet Live Activity korzystają z jednego systemu zbudowanego na Liquid Glass. Zmiana dotyczy warstwy prezentacji; modele, usługi, zapis danych i algorytmy prowadzenia pozostały bez zmian. Dokument dotyczy wyłącznie iOS.

## Dwie warstwy

| Warstwa | Modyfikator | Gdzie |
| --- | --- | --- |
| Szkło pływające | `astraGlass` | Kontrolki nad mapą: wyszukiwarka, przyciski mapy, chipy. |
| Panel ze szkła | `astraPanel(radius:density:)` | Pływające panele z ważną treścią: manewr, przyjazd, komunikaty. `density` zwiększa krycie. |
| Płytka | `astraPlate`, `astraCard` | Treść na szkle lub na tle ekranu. |
| Tło ekranu | `astraScreen`, `astraSheet` | Pełny ekran ze światłem marki albo systemowe szkło arkusza. |

Szkła nie nakłada się na szkło. Wewnątrz panelu lub arkusza używamy płytek i wypełnień koloru. Fiolet akcentu oznacza główną akcję i wybór; trasa, pozycja i stany mają własne kolory opisane w [palecie barw](COLORS.md).

## Komponenty

Kod znajduje się w `NaviAstra/App/UI/Glass/`.

| Plik | Zawartość |
| --- | --- |
| `AstraGlass.swift` | Promienie, odstępy, animacje, kolory powierzchni i modyfikatory warstw. |
| `AstraGlassControls.swift` | Przyciski akcji, ikony, chipy, kafelki i przełącznik segmentowy z płynącą kapsułą. |
| `AstraGlassContent.swift` | Nagłówki, wiersze, liczby, plakietki, komunikaty, stany puste i ładowania. |
| `AstraGlassForm.swift` | Sekcje formularzy, wartości, suwaki, pola i sekcje rozwijane. |
| `AstraMapPointPicker.swift` | Wybór punktu na mapie i oznaczenie linii komunikacji. |

`NaviAstra/Navigation/UI/ManeuverLens.swift` rysuje soczewkę manewru na panelu prowadzenia. Widżet jest osobnym celem i ma własne odpowiedniki stylu w `NaviAstraWidgets/NavigationLiveActivityWidget.swift`.

## Dolny panel mapy

`NavigationBottomSheet` w `NaviAstra/App/UI/NavigationChrome.swift` ma trzy wysokości: zwinięty, średni i rozwinięty.

- Zwinięty panel można unieść za całą powierzchnię. Szybki ruch prowadzi do najbliższej wysokości w jego kierunku, licząc od położenia pod palcem.
- Gest przerwany przez system kończy się na najbliższej wysokości w każdym panelu, nie tylko podczas jazdy.
- `fitsPeekContent` dopasowuje zwinięty panel do treści, więc dwuwierszowa nazwa miejsca i duży tekst nie są ucinane. Treść sama rezerwuje miejsce na dolną krawędź systemową.
- Podsumowanie jazdy pokazuje przyjazd, pozostały czas i dystans. Kolumna przyjazdu zajmuje tylko swoją szerokość. Przy opóźnieniu od 1 minuty podpis czasu zmienia się na „+6 min korki”, a przy zamknięciu na „Zamknięcie”.
- Pieszo, rowerem i w komunikacji „Zakończ nawigację” jest widoczne od średniej wysokości. Panel komunikacji nie ma już krzyżyka, który bez pytania kończył podróż.
- Panel planowania zostaje na miejscu podczas liczenia trasy, np. po zmianie środka transportu.
- Lista manewrów przewija się razem z panelem, bez osobnego przewijania w środku.
- Podsumowanie korków jest zapamiętywane w `RouteCongestionCache`, żeby przeciąganie panelu nie liczyło całej trasy przy każdej klatce.

W poziomym układzie telefonu miejsca nad mapą jest mało, więc trzy wysokości panelu jazdy prawie się nie różnią.

## Dostępność

- „Zmniejsz przezroczystość” i „Zwiększ kontrast” zamieniają szkło i płytki na nieprzezroczyste powierzchnie z wyraźną krawędzią.
- „Zmniejsz ruch” wyłącza animacje przejść i płynącą kapsułę.
- Tekst używa stylów Dynamic Type, a wiersze i przyciski zmieniają układ na pionowy przy rozmiarach dostępności.
- Minimalny cel dotyku to 44 pt (`AstraGlass.target`), a szerokość kolumny na iPadzie jest ograniczona do 680 pt.

## Zasady dla nowych ekranów

1. Zacznij od `astraScreen` (pełny ekran) lub `astraSheet` (arkusz), a treść grupuj w `astraCard` albo `AstraFormSection`.
2. Na ekranie pokazuj jedną główną akcję. Pozostałe są równorzędne lub trafiają do menu.
3. Kolory, promienie i odstępy pobieraj z `AstraGlass` i `Color.astra…`; nie wpisuj wartości w widoku.
4. Stan opisuj kolorem oraz ikoną lub tekstem.
5. Daty i liczby formatuj przez `PolishRegionalFormat`.

## Weryfikacja

Składnię plików iOS i widżetu sprawdzono kompilatorem Swift 6.3.2 na Linuksie. Typy sprawdzono na uproszczonych atrapach frameworków Apple, z porównaniem do wersji sprzed zmian. Nie zastępuje to kompilacji z SDK iOS 27: pełny build w Xcode, testy UI oraz ocena wyglądu, kontrastu na mapie i VoiceOver na urządzeniu pozostają do wykonania.
