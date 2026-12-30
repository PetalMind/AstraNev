# Powiadomienia

Od iOS **1.1.224 (226)** nawigacja powiadamia o zdarzeniach, których nie widać, bo aplikacja jest w tle albo ekran jest zablokowany. Gdy aplikacja jest na ekranie, te same informacje pokazuje widok jazdy, a powiadomienia nie przychodzą.

| Rodzaj w ustawieniach | Kiedy przychodzi |
| --- | --- |
| Szybsza trasa, wypadki i zamknięcia | Propozycja szybszej trasy; wypadek do 10 km przed autem; potwierdzone zamknięcie z wynikiem objazdu |
| Późniejszy przyjazd | Przyjazd co najmniej 10 minut później, utrzymujący się przez minutę. Samochód i komunikacja |
| Wysiadanie z pojazdu | Dwa przystanki i jeden przystanek przed wysiadaniem, z dalszą przesiadką |
| Dojazd do celu | Zakończenie podróży w tle |

Każdy rodzaj można wyłączyć w „Ustawienia › Powiadomienia”. Tam widać też, czy system zezwala na powiadomienia. Aplikacja prosi o zgodę przy pierwszym rozpoczęciu nawigacji.

## Zasady

- Decyzje podejmuje `NavigationAlertPolicy`, bez dostępu do systemu i sieci. `NavigationNotifier` tylko je wysyła.
- Każde zdarzenie jest zgłaszane raz. To, co było widać w aplikacji, nie wraca po jej opuszczeniu.
- Godzina dojazdu rosnąca podczas własnego postoju nie jest opóźnieniem. Zjazd z trasy i utrata pozycji też nie.
- Nowy komunikat zastępuje poprzedni tego samego rodzaju. Powrót do aplikacji usuwa wszystkie powiadomienia z jazdy.
- Na szybszą trasę można odpowiedzieć z powiadomienia: „Zmień trasę” albo „Zostań na tej”. Propozycja, która straciła ważność, znika z centrum powiadomień.

Powiadomienia są lokalne. Działają, dopóki system utrzymuje nawigację w tle, i wymagają tych samych danych o ruchu co ekran jazdy.

Przypomnienia o wyjeździe opisują [Zaplanowane podróże](PLANNED_TRIPS.md#powtarzanie-i-przypomnienia).

## Sprawdzenie

`NavigationNotificationsCriticalTests` obejmuje jednorazowość ostrzeżeń, potwierdzanie opóźnień, zapowiedź wysiadania i godziny wyjazdu. 30 grudnia 2026 testy tej logiki przeszły w Swift 6.2 na Linuksie. Kompilacji w Xcode, wyglądu na urządzeniu i dostarczania powiadomień przez iOS jeszcze nie sprawdzono.
