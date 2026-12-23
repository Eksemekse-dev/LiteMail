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

## Konfiguracja Google OAuth

1. W Google Cloud Console utwórz projekt i włącz Gmail API.
2. Skonfiguruj ekran zgody OAuth i dodaj konto testowe.
3. Utwórz OAuth Client ID typu iOS dla Bundle ID `dev.eksemekse.litemail`.
4. Otwórz `Sources/GoogleClientID.plist` i zastąp `YOUR_IOS_CLIENT_ID.apps.googleusercontent.com` swoim Client ID.
5. Zbuduj ponownie. Client ID jest identyfikatorem publicznym; nie umieszczaj w repozytorium tokenów ani sekretów.

## Funkcje MVP

- Logowanie Google OAuth 2.0 z PKCE.
- Pobieranie ostatnich 25 wiadomości z Gmaila.
- Wyszukiwanie w pobranej liście.
- Wysyłanie wiadomości tekstowych.
- Interfejs SwiftUI.

To pierwsza wersja. Foldery, pełna treść wiadomości, załączniki, trwałe bezpieczne przechowywanie sesji i synchronizacja w tle są do dodania w kolejnych etapach.
