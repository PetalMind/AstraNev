# Zdarzenia drogowe

NaviAstra korzysta z TomTom Orbis Traffic Incident Details v2. Istniejący
`TrafficSnapshot` jest wspólnym magazynem zdarzeń dla mapy, ostrzeżeń i silnika ETA.
`RouteTrafficMonitor` dopasowuje zdarzenia do drogi, zachowując ich szczegóły.
`SafetyAlertEngine` wybiera aktywne ostrzeżenia bez generowania ograniczeń trasy.

Parser zachowuje wszystkie elementy `events`: opisy, kody REST i kategorie.
Pobiera też `startTime`, `endTime`, `numberOfReports`, `lastReportTime` oraz
`probabilityOfOccurrence`. Brakujące wartości pozostają niedostępne; aplikacja
nie uzupełnia ich szacunkami. Wygasłe i przyszłe zdarzenia nie są przyjmowane
do bieżącego zestawu, a dopasowanie do trasy ponownie sprawdza ich ważność.

Podczas jazdy korek widać po kolorze odcinka trasy. Aplikacja pomija pinezkę
i baner z odległością, gdy zgłoszenie dotyczy wyłącznie korka. Jeśli w tym
samym miejscu zgłoszono także wypadek lub inne zagrożenie, mapa i panel
nawigacyjny nadal pokazują to ostrzeżenie. Komunikat głosowy może uzupełnić
kategorię o szczegółowy opis.
Zamknięcie drogi wymaga dotychczasowego dopasowania geometrii do używanej drogi;
sam punkt obok trasy nie stanowi podstawy objazdu.

## Pasek wypadku i zamknięcia

W iOS najbliższy wypadek lub zamknięcie drogi na trasie samochodowej ma czerwony
pasek nad prędkościomierzem (`RouteHazard` w `ContentView+TrafficCongestion.swift`).

- Pasek pojawia się 5 km przed zdarzeniem. Odległość nie zależy od prędkości, więc nie znika przy hamowaniu.
- Pokazuje rodzaj zdarzenia i odległość, a w jego obrębie napis „tutaj”. Znika po minięciu końca zdarzenia. Stuknięcie odsłania szczegóły i źródło.
- Zamknięcia pochodzą z `ConfirmedRoadClosure`, czyli z danych, które uruchamiają objazd. Pomiar przepływu i zgłoszenie tego samego zamknięcia tworzą jeden pasek.
- Wypadek musi leżeć na trasie. Dane o zdarzeniu są ważne 120 s, a zamknięcie z pomiaru przepływu 240 s.
- Znak lub kontrola prędkości zachowuje osobny pasek. Wyżej stoi to, co kierowca napotka wcześniej.
- Pozostałe zdarzenia, w tym roboty i zamknięty pas, są na mapie i w rozwiniętym panelu.

`RoadEventCause` oddziela przyczynę od kategorii ikony. Kontrola policyjna ma
etykietę informacyjną i nie powoduje kary ETA ani omijania drogi, nawet gdy
zdarzenie ma opóźnienie lub kategorię zamknięcia.

## Granica dostępności danych

Publiczny schemat Orbis REST v2 udostępnia `events(code,description,iconCategory)`.
Nie dokumentuje `cause.mainCause` ani kategorii `policeCheckpoint`.
SDK TomTom ma odrębny model TPEG `CauseCode`; jego wartości nie są traktowane
jako mapowanie numerycznych kodów REST.

Parser przyjmuje jednoznaczne symboliczne przyczyny zgodne z modelem aplikacji,
gdy dostawca je zwróci. Nie rozpoznaje policji, zwierząt, przedmiotów lub pożaru
przez zgadywanie znaczenia kodów ani analizę tekstu. Obecne REST API nie daje
podstaw do obietnicy dostępności kontroli policyjnych. Nieznane kody pozostają
w szczegółach zdarzenia, a opis dostawcy jest widoczny dla użytkownika.

Nie dodano wysyłania zgłoszeń użytkowników ani dodatkowego dostawcy Waze/HERE.
Dane społecznościowe w szczegółach są informacjami od TomTom.

Dokumentacja dostawcy:
[TomTom Orbis Traffic Incident Details v2](https://docs.tomtom.com/traffic-api/documentation/tomtom-orbis-maps/v2/traffic-incidents/incident-details).
