# Zasady pracy nad NaviAstra

- Zwracaj się do użytkownika „Stworco”.
- Nie twórz pojedynczych testów ani nie proś o testowanie prostych funkcjonalności. Testowanie wykonuj tylko przy zmianach w funkcjonalnościach krytycznych.
- Zwiększaj wersję aplikacji iOS przy zmianach w jej kodzie.

## Zakres rozwoju: wyłącznie iOS

- Aktywnie rozwijamy wyłącznie aplikację iOS oraz jej widżety. Dokumentacja funkcji, instrukcje budowania i zmiany agentów mają dotyczyć iOS.
- Wersja macOS została porzucona i usunięta w iOS 1.1.208. Nie przywracaj jej i nie dodawaj kodu, zasobów, celów ani warunków `#if os(...)` dla macOS bez wyraźnego polecenia Stworcy.

## Język i formatowanie

- Cały interfejs aplikacji ma być zawsze po polsku, niezależnie od języka urządzenia. Dotyczy to wszystkich ekranów, przycisków, ustawień, komunikatów, błędów, powiadomień, widżetów i funkcji dostępności.
- Daty, godziny, nazwy dni tygodnia i miesięcy, liczby, jednostki oraz czasy podróży również mają być prezentowane po polsku. Używaj polskich ustawień regionalnych (`pl_PL`), także w kontrolkach systemowych, takich jak `DatePicker`.
- Daty i godziny formatuj automatycznie za pomocą systemowych formatterów z polskimi ustawieniami regionalnymi. Nie polegaj na domyślnym języku urządzenia i nie składaj dat ręcznie z angielskich nazw.
- Strefę czasową i zmianę czasu obsługuj automatycznie za pomocą systemowego kalendarza. Dla zapisanych planów podróży respektuj ich zapisaną strefę czasową. Nie stosuj stałych przesunięć UTC.
- Nie pokazuj użytkownikowi surowych angielskich błędów, kluczy lokalizacji, nazw enumów ani technicznych wartości z API. Tłumacz je na czytelne polskie komunikaty; szczegóły techniczne zachowuj w logach. Nazwy własne miejsc, marek i osób zachowuj w oryginalnym brzmieniu.
- Każda nowa lub zmieniana funkcja musi przestrzegać tych zasad we wszystkich miejscach, w których prezentuje dane użytkownikowi.
