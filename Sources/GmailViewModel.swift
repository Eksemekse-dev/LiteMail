import Foundation
import SwiftUI
import Security
import MailCore

enum Mailbox: String, CaseIterable, Identifiable {
    case inbox = "INBOX"
    case starred = "[Gmail]/Starred"
    case sent = "[Gmail]/Sent Mail"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .inbox: return "Odebrane"
        case .starred: return "Oznaczone"
        case .sent: return "Wysłane"
        }
    }
    var icon: String {
        switch self {
        case .inbox: return "tray.fill"
        case .starred: return "star.fill"
        case .sent: return "paperplane.fill"
        }
    }
}

struct MailMessage: Identifiable {
    let id: String
    var sender: String
    var subject: String
    var snippet: String
    var date: Date?
}

private struct MailAccount {
    let email: String
    let password: String
    let imapHost: String
    let smtpHost: String
}

@MainActor
final class GmailViewModel: ObservableObject {
    @Published var messages: [Mailbox: [MailMessage]] = [:]
    @Published var loading: Set<Mailbox> = []
    @Published var errorMessage: String?
    @Published var isConnected = false
    @Published var isConnecting = false

    private let defaults = UserDefaults.standard
    private let keychain = MailPasswordStore()

    private var email = ""
    private var imapHost = ""
    private var smtpHost = ""

    init() {
        email = defaults.string(forKey: "mail.email") ?? ""
        imapHost = defaults.string(forKey: "mail.imapHost") ?? "imap.gmail.com"
        smtpHost = defaults.string(forKey: "mail.smtpHost") ?? "smtp.gmail.com"
        isConnected = !email.isEmpty && keychain.read() != nil
    }

    func connect(email: String, password: String, imapHost: String, smtpHost: String) async {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        // App passwords may be copied with visual grouping spaces.
        let cleanPassword = password.filter { !$0.isWhitespace }
        let cleanIMAP = imapHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSMTP = smtpHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanEmail.contains("@"), !cleanPassword.isEmpty, !cleanIMAP.isEmpty, !cleanSMTP.isEmpty else {
            errorMessage = "Uzupełnij poprawny adres e-mail, hasło aplikacji i oba adresy serwerów."
            return
        }

        isConnecting = true
        defer { isConnecting = false }

        let session = makeIMAPSession(email: cleanEmail, password: cleanPassword, host: cleanIMAP)
        do {
            try await checkAccount(session)
            try keychain.save(cleanPassword)
            self.email = cleanEmail
            self.imapHost = cleanIMAP
            self.smtpHost = cleanSMTP
            defaults.set(cleanEmail, forKey: "mail.email")
            defaults.set(cleanIMAP, forKey: "mail.imapHost")
            defaults.set(cleanSMTP, forKey: "mail.smtpHost")
            isConnected = true
            errorMessage = nil
            await load(.inbox)
        } catch {
            errorMessage = "Nie udało się połączyć przez IMAP: \(error.localizedDescription)"
        }
    }

    func signOut() {
        try? keychain.delete()
        defaults.removeObject(forKey: "mail.email")
        defaults.removeObject(forKey: "mail.imapHost")
        defaults.removeObject(forKey: "mail.smtpHost")
        email = ""
        imapHost = ""
        smtpHost = ""
        messages = [:]
        isConnected = false
    }

    func load(_ box: Mailbox) async {
        guard isConnected, !loading.contains(box), let password = keychain.read() else { return }
        loading.insert(box)
        defer { loading.remove(box) }

        let session = makeIMAPSession(email: email, password: password, host: imapHost)
        do {
            let fetched = try await fetchMessages(session, folder: folderPath(for: box))
            messages[box] = fetched
        } catch {
            errorMessage = "Nie udało się pobrać poczty: \(error.localizedDescription)"
        }
    }

    func send(to: String, subject: String, body: String) async throws {
        guard isConnected, let password = keychain.read() else { throw MailError.notConnected }
        let recipient = to.trimmingCharacters(in: .whitespacesAndNewlines)
        guard recipient.contains("@") else { throw MailError.invalidRecipient }

        let smtp = MCOSMTPSession()
        smtp.hostname = smtpHost
        smtp.port = 465
        smtp.username = email
        smtp.password = password
        smtp.authType = .saslPlain
        smtp.connectionType = .TLS
        smtp.isCheckCertificateEnabled = true

        let builder = MCOMessageBuilder()
        builder.header.from = MCOAddress(displayName: nil, mailbox: email)
        builder.header.to = [MCOAddress(displayName: nil, mailbox: recipient)]
        builder.header.subject = subject
        builder.textBody = body

        guard let operation = smtp.sendOperation(with: builder.data()) else {
            throw MailError.sendFailed
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            operation.start { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func makeIMAPSession(email: String, password: String, host: String) -> MCOIMAPSession {
        let session = MCOIMAPSession()
        session.hostname = host
        session.port = 993
        session.username = email
        session.password = password
        session.authType = .saslPlain
        session.connectionType = .TLS
        session.isCheckCertificateEnabled = true
        return session
    }

    private func checkAccount(_ session: MCOIMAPSession) async throws {
        guard let operation = session.checkAccountOperation() else { throw MailError.connectionFailed }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            operation.start { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func fetchMessages(_ session: MCOIMAPSession, folder: String) async throws -> [MailMessage] {
        // Keep the requested UID range bounded to avoid integer overflow inside MailCore2.
        let uids = MCOIndexSet(range: MCORangeMake(1, 100))
        guard let operation = session.fetchMessagesOperation(withFolder: folder, requestKind: .headers, uids: uids) else {
            throw MailError.loadFailed
        }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[MailMessage], Error>) in
            operation.start { error, fetched, _ in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let mailMessages = (fetched as? [MCOIMAPMessage] ?? []).map { message in
                    let header = message.header
                    let sender = header?.from?.mailbox ?? header?.sender?.mailbox ?? "Nieznany"
                    return MailMessage(
                        id: String(message.uid),
                        sender: sender,
                        subject: header?.subject ?? "(brak tematu)",
                        snippet: "",
                        date: header?.receivedDate ?? header?.date
                    )
                }
                continuation.resume(returning: mailMessages.sorted {
                    ($0.date ?? .distantPast) > ($1.date ?? .distantPast)
                })
            }
        }
    }

    private func folderPath(for mailbox: Mailbox) -> String {
        if imapHost.localizedCaseInsensitiveContains("gmail") {
            return mailbox.rawValue
        }
        switch mailbox {
        case .inbox: return "INBOX"
        case .starred: return "Starred"
        case .sent: return "Sent"
        }
    }
}

private final class MailPasswordStore {
    private let service = "dev.eksemekse.litemail"

    func save(_ password: String) throws {
        let data = Data(password.utf8)
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "mail-app-password"
        ]
        SecItemDelete(base as CFDictionary)
        var query = base
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw MailError.keychain(status) }
    }

    func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "mail-app-password",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func delete() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "mail-app-password"
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw MailError.keychain(status)
        }
    }
}

private enum MailError: LocalizedError {
    case notConnected
    case connectionFailed
    case sendFailed
    case loadFailed
    case invalidRecipient
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "Brak połączenia z kontem pocztowym."
        case .connectionFailed: return "Serwer IMAP nie zwrócił operacji połączenia."
        case .sendFailed: return "Nie udało się przygotować wiadomości do wysłania."
        case .loadFailed: return "Serwer IMAP nie zwrócił listy wiadomości."
        case .invalidRecipient: return "Wpisz poprawny adres odbiorcy."
        case .keychain(let status): return "Nie udało się bezpiecznie zapisać hasła (kod \(status))."
        }
    }
}
