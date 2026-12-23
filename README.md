# LiteMail

Lekki klient Gmail na iOS napisany w SwiftUI. Interfejs w stylu Liquid Glass (iOS 26, na starszych systemach zwykłe materiały), bez zewnętrznych bibliotek.

## Budowanie przez GitHub Actions

Każdy push buduje niepodpisane IPA. Pobierzesz je z zakładki Actions jako artefakt `LiteMail-unsigned`.

## Budowanie unsigned IPA na Macu

Wymagania: macOS, Xcode 26 lub nowszy, Homebrew.

```bash
git clone https://github.com/Eksemekse-dev/LiteMail.git
cd LiteMail
brew install xcodegen
chmod +x build.sh
./build.sh
```

Wynik: `build/LiteMail-unsigned.ipa`. To plik niepodpisany — iOS nie instaluje go standardowo. Do instalacji wymagany jest prawidłowy podpis i provisioning profile.

## Logowanie

1. Włącz weryfikację dwuetapową na koncie Google.
2. Utwórz hasło do aplikacji: https://myaccount.google.com/apppasswords
3. W LiteMail wpisz adres Gmail i to hasło.

Hasło jest zapisywane tylko w pęku kluczy iPhone'a. Daje szeroki dostęp do poczty, więc nie zapisuj go w kodzie. Możesz je w każdej chwili usunąć na koncie Google. Konta firmowe i szkolne mogą nie pozwalać na takie hasła.

## Funkcje

- Poczta przez IMAP i SMTP (TLS), bez Google Cloud Console.
- 25 ostatnich wiadomości: odebrane, oznaczone, wysłane.
- Wyszukiwanie w pobranej liście.
- Wysyłanie wiadomości tekstowych.

Pełna treść wiadomości, załączniki i synchronizacja w tle są do dodania.
