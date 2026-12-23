import Foundation
import Security
import SwiftUI

@MainActor
final class MailViewModel: ObservableObject {
    @Published var messages: [Mailbox: [MailMessage]] = [:]
    @Published var loading: Set<Mailbox> = []
    @Published var errorMessage: String?
    @Published var isSigningIn = false
    @Published private var credentials: Credentials? = Keychain.load()

    var isConnected: Bool { credentials != nil }

    func signIn(email: String, password: String) async {
        let new = Credentials(email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                              password: password.filter { !$0.isWhitespace })
        isSigningIn = true
        defer { isSigningIn = false }
        do {
            try await MailClient.verify(new)
            if !Keychain.save(new) {
                errorMessage = "Nie udało się zapisać hasła w pęku kluczy. Po ponownym uruchomieniu zaloguj się jeszcze raz."
            }
            credentials = new
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func signOut() {
        Keychain.delete()
        credentials = nil
        messages = [:]
    }

    func load(_ box: Mailbox) async {
        guard let current = credentials, !loading.contains(box) else { return }
        loading.insert(box)
        defer { loading.remove(box) }
        do {
            let loaded = try await MailClient.fetch(box, current)
            // Użytkownik mógł się wylogować w trakcie pobierania.
            guard credentials == current else { return }
            messages[box] = loaded
        } catch {
            guard credentials == current else { return }
            errorMessage = "Nie udało się pobrać poczty: \(error.localizedDescription)"
        }
    }

    func send(to: String, subject: String, body: String) async throws {
        guard let credentials else { throw MailError.login }
        try await MailClient.send(to: to, subject: subject, body: body, credentials)
    }
}

/// Hasło do aplikacji trzymamy wyłącznie w pęku kluczy tego urządzenia.
private enum Keychain {
    static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "dev.eksemekse.litemail"]
    }

    static func load() -> Credentials? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    static func save(_ credentials: Credentials) -> Bool {
        delete()
        guard let data = try? JSONEncoder().encode(credentials) else { return false }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}
