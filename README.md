# LiteMail

Lekki klient pocztowy na iOS napisany w SwiftUI. Obsługuje standardowe protokoły IMAP i SMTP przez MailCore2. Logowanie odbywa się adresem e-mail i hasłem aplikacji dostawcy poczty — bez OAuth i bez Gmail API.

## Funkcje

- Odbieranie wiadomości przez IMAP (TLS, port 993).
- Wysyłanie wiadomości przez SMTP (TLS, port 465).
- Logowanie adresem e-mail i hasłem aplikacji.
- Bezpieczne przechowywanie hasła w iOS Keychain.
- Konfigurowalne nazwy hostów IMAP i SMTP.
- Lista odebranych, oznaczonych i wysłanych wiadomości.
- Wyszukiwanie w pobranej liście.
- Interfejs SwiftUI.

## Konfiguracja konta

Na ekranie startowym wpisz:
1. Pełny adres e-mail.
2. Hasło aplikacji wygenerowane w ustawieniach bezpieczeństwa dostawcy poczty.
3. Host IMAP (domyślnie `imap.gmail.com`).
4. Host SMTP (domyślnie `smtp.gmail.com`).

Aplikacja używa IMAP TLS na porcie 993 i SMTP TLS na porcie 465. Dla Gmaila domyślne hosty i nazwy folderów są skonfigurowane automatycznie. Inni dostawcy mogą wymagać własnych hostów oraz nazw folderów (np. Sent/Starred). Hasło jest zapisywane wyłącznie w Keychain i usuwane po wylogowaniu.

**Ważne:** nie wpisuj zwykłego hasła do konta, jeśli dostawca wymaga hasła aplikacji. Nie udostępniaj nikomu hasła aplikacji ani nie umieszczaj go w repozytorium.

## Budowanie przez GitHub Actions

Każdy push uruchamia workflow budujący niepodpisane IPA. Artefakt znajdziesz w zakładce Actions jako `LiteMail-unsigned`.

## Budowanie unsigned IPA na Macu

Wymagania: macOS, Xcode 15 lub nowszy, XcodeGen i dostęp do internetu przy pierwszym pobieraniu zależności Swift Package Manager.

```bash
git clone https://github.com/Eksemekse-dev/LiteMail.git
cd LiteMail
brew install xcodegen
chmod +x build.sh
./build.sh
```

Wynik: `build/LiteMail-unsigned.ipa`. To plik niepodpisany — do instalacji na iPhonie wymagany jest prawidłowy podpis i provisioning profile.

## Zależności

- [MailCore2](https://github.com/jsflax/mailcore2) — IMAP, SMTP i składanie wiadomości.
