# Audio i komunikaty głosowe

Dokument opisuje komunikaty głosowe nawigacji w aplikacji iOS i ich sesję audio. Aplikacja korzysta z `AVSpeechSynthesizer`. Od wersji 1.1.206 nie używa mikrofonu ani rozpoznawania mowy: usunięto asystenta „Astra”, polecenia głosowe, Skróty i dyktowanie w wyszukiwarce. Dyktowanie w polu wyszukiwania zapewnia klawiatura iOS.

## Architektura

```text
NavigationSession.updateProgress()
        ↓
VoiceGuidanceEngine
  treść, progi, preferencje, klucze zdarzeń
        ↓
VoiceAnnouncementScheduler
  priorytety, kolejka, przerwania, odstęp, deduplikacja
        ↓
VoiceAudioCoordinator + AVSpeechSynthesizer → AVAudioSession
```

`NavigationSession` dostarcza kontekst GPS i trasę. `VoiceGuidanceEngine` zamienia go na komunikaty, prywatny `VoiceAnnouncementScheduler` ustala ich kolejność, a `VoiceAudioCoordinator` przydziela sesję audio.

## Źródła i rodzaje komunikatów

### Manewry

Dystans, prędkość i złożoność manewru wyznaczają trzy etapy przez `GuidanceQualityEngine`. Poniższe progi dotyczą samochodu; `v` to prędkość w metrach na sekundę, a `c` to złożoność uwzględniająca m.in. węzły, ronda, liczbę pasów i bliskie kolejne skręty.

| Etap | Warunek | Tekst |
|---|---|---|
| Wcześniejszy | do `max(200, min(1500, v × (24 + 5c)))` m | „Za … metrów …” |
| Bliższy | do `max(80, min(próg wcześniejszy × 0,6, v × (8 + 3c)))` m | „Za … metrów …” |
| Bezpośredni | do `min(45, max(20, v × 1,5))` m | Sama instrukcja manewru |

Poza samochodem wcześniejszy próg wynosi `max(45, min(150, v × 24))` m, bliższy `max(20, v × 8)` m, a bezpośredni 12 m. Tryb „Mała” pomija etap bliższy.

Treść zawsze powstaje w `VoiceGuidancePhrases`, a nie z tekstu serwera tras. Ten sam opis służy ekranowi i mowie:

- Odległości są zaokrąglane do wartości, które łatwo zapamiętać: „Za 300 metrów”, „Za półtora kilometra”, „Za 2 kilometry”.
- Nazwa ulicy, numer drogi i kierunek stoją w pełnym zdaniu: „Za 400 metrów skręć w prawo w ulicę Piotrkowską”. Etap bezpośredni zawiera samą czynność.
- Gdy następny manewr wypada tuż za bieżącym, dochodzi „Potem od razu skręć w lewo”.
- Wskazówka pasów mówi, których pasów się trzymać, i nie powtarza treści „Trzymaj się prawej strony”.
- Rondo ma jedną zapowiedź z numerem zjazdu („na rondzie zjedź drugim zjazdem”) i krótkie „Zjedź z ronda”. Dodatkową wcześniejszą zapowiedź podaje tylko tryb „Szczegółowa”. Komunikat zjazdu usuwa z kolejki nieaktualną zapowiedź wjazdu.
- Zmiana nazwy ulicy bez manewru i punkt startu nie są ogłaszane.
- Po starcie, po zmianie trasy i przed odcinkiem o długości co najmniej 3 km aplikacja mówi „Kontynuuj przez 12 kilometrów”. Tryb „Mała” tego nie robi.
- Przed celem pada jedno zdanie o stronie drogi. Postój lub ładowanie na trasie ma własną zapowiedź do 400 m przed miejscem.

### Alerty drogowe i zdarzenia ruchu

Alerty trasy (`RoadSafetyAlert`) są kwalifikowane według typu ustawieniem gadatliwości. Obsługiwane są: fotoradar, początek i koniec odcinkowego pomiaru, kamera na czerwonym świetle, zmiana i zmienny limit, wypadek, roboty drogowe, zamknięcie, korek, przejazd kolejowy, strefa szkolna i niebezpieczny zakręt. Zmiana limitu wypowiada jego wartość, jeśli dostawca ją podał.

Zdarzenie ma jedno ostrzeżenie w odległości `max(400, min(1200, v × 35))` m. Kontrole prędkości mają drugie, krótkie przypomnienie w odległości `max(60, min(220, v × 6))` m. Reguły są w `RoadAlertVoicePolicy`. Alerty drogowe są dopasowane do geometrii trasy.

Przekroczenie ograniczenia o więcej niż 10 km/h przez co najmniej 5 sekund wywołuje „Zwolnij. Ograniczenie do pięćdziesięciu.”. Dla tego samego ograniczenia przypomnienie wraca najwcześniej po 5 minutach, dla innego po minucie. Wyłącza je przełącznik ostrzeżeń o prędkości.

Incydenty ruchu (`TrafficIncident`) mogą dodać wypadek, mgłę, niebezpieczne warunki, deszcz, oblodzenie, korek, zamknięty pas/drogę, roboty, wiatr, podtopienie, objazd lub unieruchomiony pojazd. Incydent musi być z aktualnego, maksymalnie 180-sekundowego obrazu ruchu i znajdować się przed użytkownikiem, w tej samej odległości ostrzegania. Gdy dostawca nie podał dystansu po trasie, geometria musi dać się dopasować do trasy z tolerancją 120 m. Komunikat o korku podaje odległość, a przy opóźnieniu od 2 minut także jego długość. Opis od dostawcy danych pozostaje na ekranie i nie jest odczytywany.

### Komunikacja i dojście

Aktywna podróż komunikacją ogłasza dojście do kolejnego przystanku lub celu, przesiadkę, linię i kierunek oraz wysiadanie dwa przystanki przed przystankiem docelowym i na następnym przystanku. Zapowiedzi wysiadania wymagają potwierdzenia jazdy pojazdem na podstawie postępu, prędkości lub aktualnej pozycji pojazdu. Zapowiedź na następnym przystanku ma priorytet manewru bezpośredniego.

### Przyjazd i przeliczenie trasy

Przyjazd przechodzi przez wspólną metodę `arriveAtDestination()` i wypowiada „Jesteś na miejscu.”, o ile głos jest włączony. Komunikat ma priorytet krytyczny. Wykrycie przyjazdu należy do postępu nawigacji.

Po udanym przeliczeniu trasy pada „Nowa trasa.”, a zaraz po nim pierwsza instrukcja. Gdy przeliczenie się nie uda, aplikacja mówi o tym raz i próbuje ponownie. Podobnie ogłasza utratę sygnału GPS i jego powrót. Reset po reroutingu zachowuje zakończone klucze semantyczne, a usuwa kolejkę i bieżącą wypowiedź. Dzięki temu ten sam manewr lub alert nie wraca tylko dlatego, że provider nadał trasie nowe ID.

## Kolejka, priorytety i deduplikacja

Scheduler porządkuje wypowiedzi według priorytetów (od najwyższego):

1. **Krytyczny** — przyjazd, zamknięcie drogi oraz poważne, bliskie incydenty; może przerwać każdą wypowiedź.
2. **Manewr bezpośredni** — instrukcja po osiągnięciu progu bezpośredniego, ostatnie ostrzeżenie drogowe lub wysiadanie na następnym przystanku; może przerwać informację albo alert bezpieczeństwa.
3. **Nawigacja** — zapowiedź manewru, wskazówka odcinka pieszego i przeliczenie trasy.
4. **Bezpieczeństwo** — pozostałe alerty drogowe i incydenty.
5. **Informacja** — korek lub zbiorcze utrudnienie.

Priorytet bezpieczeństwa może przerwać informację. Wypowiedzi niższego priorytetu nie przerywają bieżącej. Gdy audio jest zajęte, nowe informacje są pomijane, a pozostałe trafiają do uporządkowanej kolejki. Po zakończonej mowie scheduler zachowuje odstęp: 0,8 sekundy przed zapowiedzią nawigacji i 2,5 sekundy przed ostrzeżeniem lub informacją. Komunikaty krytyczne i bezpośrednie nie czekają.

Klucz `pending` blokuje dodanie tego samego zdarzenia drugi raz podczas oczekiwania lub mówienia. Po callbacku `didStart` klucz jest już traktowany jako zużyty, dzięki czemu przerwanie przez pilniejszy komunikat nie uruchamia pętli powtórzeń przy kolejnym GPS. Callback `didFinish` kończy wypowiedź, a błąd aktywacji sesji, watchdog bez startu i anulowanie przed rozpoczęciem zwalniają klucz, pozwalając na ponowienie. Watchdog kończy próbę, jeśli syntezator nie rozpocznie jej w ciągu 8 sekund.

Manewry są deduplikowane semantycznie na podstawie rodzaju, znormalizowanej nazwy ulicy i przybliżonej lokalizacji, osobno dla każdego etapu. Alerty i incydenty drogowe używają wspólnego klucza typu oraz przybliżonej lokalizacji i etapu, więc to samo zdarzenie nie wraca przy zmianie ID dostawcy ani między źródłami. Klucze zakończonych i rozpoczętych wypowiedzi przetrwają rerouting; rozpoczęcie nowej nawigacji czyści je.

W iOS oczekująca wypowiedź wymaga aktualnego potwierdzenia przez źródło: najwyżej sprzed 2 sekund dla priorytetów krytycznego i bezpośredniego oraz 4 sekund dla pozostałych. Aktualizacje GPS odświeżają treść oczekującego zdarzenia. Przejście do późniejszego etapu usuwa wcześniejsze zapowiedzi, a zmiana następnego manewru usuwa oczekujące instrukcje poprzedniego. Po dłuższym oczekiwaniu na dźwięk odczytywana jest świeża instrukcja, a nie zaległości.

## Ustawienia i panel audio

Preferencje są zapisywane w `UserDefaults` pod kluczami `voiceEnabled`, `voiceVerbosity`, `voiceIdentifier`, `voiceSpeechRate` i `voiceVolume`. Domyślnie głos jest włączony, tryb to „Standardowa”, tempo wynosi `0.5`, a głośność `1.0`.

Użytkownik może ustawić:

- **Gadatliwość:** „Mała” podaje manewry, kontrole prędkości, wypadki, zamknięcia, korki i wysiadanie na następnym przystanku. „Standardowa” dodaje bliższy etap manewru, potwierdzenie jazdy prosto, roboty, przejazdy kolejowe, strefy szkolne, niebezpieczne zakręty i utrudnienia. „Szczegółowa” dodaje znak STOP, zakaz wjazdu, niższe ograniczenia, pogodę i wcześniejsze zapowiedzi rond.
- **Głos:** automatyczny polski głos systemowy albo dowolny głos z listy udostępnionej przez system, podzielonej na polskie i pozostałe języki. Lista pokazuje nazwę, język i jakość; odświeża się przy otwarciu i po powrocie do aplikacji. Komunikaty pozostają po polsku, więc głosy innych języków mogą wymawiać je z akcentem. Niedostępny zapisany identyfikator jest oznaczony w ustawieniach; synteza korzysta wtedy z automatycznego polskiego głosu. Dodatkowe głosy pobiera się w ustawieniach dostępności urządzenia.
- **Tempo:** suwak `0.38–0.62` przekazywany do `AVSpeechUtterance.rate`.
- **Głośność komunikatu:** suwak `0–1` przekazywany do `AVSpeechUtterance.volume`; nie zmienia systemowej głośności ani muzyki.

Ustawienia są w sekcji „Komunikaty głosowe”. Podczas prowadzenia przycisk głośnika przełącza mowę, a panel pod ikoną suwaków udostępnia opcje komunikatów w skrócie.

Wyłączenie głosu natychmiast zatrzymuje bieżącą wypowiedź, opróżnia kolejkę i unieważnia oczekujące aktywacje audio. Ponowne włączenie nie odtwarza anulowanych komunikatów; następne zdarzenia mogą zostać wygenerowane normalnie. Jawne zakończenie nawigacji zatrzymuje mowę i czyści deduplikację.

## Sesja audio iOS

`VoiceAudioCoordinator` jest właścicielem `AVAudioSession`. Mowa używa `.playback`, `.spokenAudio` i `.duckOthers`. Rozmowa telefoniczna lub reset usług audio przerywa bieżący komunikat; po zakończeniu przerwy odczytywane są nowe wskazówki.

Jeśli aktywacja sesji się nie powiedzie lub zwróci brak aktywacji, komunikat nie jest oznaczany jako wypowiedziany. Bieżąca próba jest zwalniana i może zostać ponowiona, gdy źródło zdarzenia ponownie ją zgłosi. Błąd nie ma osobnego komunikatu w interfejsie. Konfiguracja iOS deklaruje tryb audio w tle w `UIBackgroundModes`; podróże z odcinkiem komunikacji proszą też o uprawnienie lokalizacyjne „Zawsze”.

Systemowy głos `pl-PL` może nie być dostępny — wtedy automatyczny wybór pozostaje zależny od zainstalowanych głosów.

## Mapa implementacji

| Obszar | Plik i symbol |
|---|---|
| Właściciel sesji audio | [`VoiceAudioCoordinator.swift`](../NaviAstra/Navigation/VoiceAudioCoordinator.swift) — sesja mowy i przerwania |
| Ustawienia głosu i kolejka | [`VoiceGuidanceEngine.swift`](../NaviAstra/Navigation/VoiceGuidanceEngine.swift) — `VoiceGuidancePreferences`, `VoiceGuidanceEngine`, `VoiceAnnouncementScheduler` |
| Progi zapowiedzi | [`GuidanceQualityEngine.swift`](../NaviAstra/Navigation/Engine/GuidanceQualityEngine.swift) — `GuidanceQuality.stage(at:)` |
| Integracja z GPS, podróżą i przyjazdem | [`NavigationSession+Progress.swift`](../NaviAstra/Navigation/NavigationSession+Progress.swift) — `updateProgress()`, `updateJourneyVoiceProgress()`, `updateTransitVoice(for:journey:)`, `arriveAtDestination()` |
| Tekst manewru | [`Models.swift`](../NaviAstra/Navigation/Models.swift) — `Maneuver.spokenInstruction` |
| Typy alertów drogowych | [`RoadSafetyData.swift`](../NaviAstra/Navigation/RoadSafetyData.swift) — `RoadAlertType`, `RoadSafetyAlert` |
| Typy incydentów ruchu | [`TrafficProvider.swift`](../NaviAstra/Traffic/TrafficProvider.swift) — `TrafficIncidentCategory`, `TrafficIncident` |
| Panel podczas prowadzenia i ustawienia | [`ContentView+Journey.swift`](../NaviAstra/Navigation/UI/ContentView+Journey.swift) — `voiceQuickControls`; [`ContentView+MapPanels.swift`](../NaviAstra/Maps/UI/ContentView+MapPanels.swift) — przycisk mapy; [`ContentView+Settings.swift`](../NaviAstra/Settings/UI/ContentView+Settings.swift) — sekcja „Komunikaty głosowe” |
| Konfiguracja audio i lokalizacji w tle iOS | [`NaviAstra-iOS-Info.plist`](../Config/NaviAstra-iOS-Info.plist) |
