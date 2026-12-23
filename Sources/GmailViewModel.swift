import Foundation
import AuthenticationServices
import SwiftUI

struct MailMessage: Identifiable, Decodable {
    let id: String
    var sender: String
    var subject: String
    var snippet: String
    var date: String
}

@MainActor
final class GmailViewModel: NSObject, ObservableObject {
    @Published var messages: [MailMessage] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var isConnected = false
    @Published var accountEmail = ""

    private var accessToken: String?
    private var authSession: ASWebAuthenticationSession?
    private var verifier = ""

    private var clientID: String {
        guard let url = Bundle.main.url(forResource: "GoogleClientID", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String],
              let value = plist["GIDClientID"] else { return "" }
        return value
    }

    func signIn() {
        guard !clientID.isEmpty,
              !clientID.hasPrefix("YOUR_"),
              clientID.hasSuffix(".apps.googleusercontent.com") else {
            errorMessage = "LiteMail nie jest jeszcze połączony z Google. W Google Cloud utwórz identyfikator OAuth typu iOS dla pakietu dev.eksemekse.litemail, wpisz go jako GIDClientID w Sources/GoogleClientID.plist, pobierz zmiany i zbuduj aplikację ponownie. Szczegóły znajdziesz w README."
            return
        }
        verifier = Self.randomString(length: 64)
        let challenge = Self.base64URL(Data(Self.sha256(verifier)))
        let scheme = clientID.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        let redirect = "com.googleusercontent.apps.\(scheme):/oauth2redirect"
        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirect),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: "openid email https://www.googleapis.com/auth/gmail.readonly https://www.googleapis.com/auth/gmail.send"),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "access_type", value: "online"),
            .init(name: "prompt", value: "consent")
        ]
        guard let url = components.url else { return }
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "com.googleusercontent.apps.\(scheme)") { [weak self] callback, error in
            guard let self else { return }
            if let error {
                Task { @MainActor in self.errorMessage = error.localizedDescription }
                return
            }
            guard let callback, let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "code" })?.value else { return }
            Task { await self.exchange(code: code, redirect: redirect) }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        authSession = session
        session.start()
    }

    private func exchange(code: String, redirect: String) async {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "code", value: code),
            .init(name: "code_verifier", value: verifier),
            .init(name: "grant_type", value: "authorization_code"),
            .init(name: "redirect_uri", value: redirect)
        ]
        request.httpBody = form.percentEncodedQuery?.data(using: .utf8)
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let token = try JSONDecoder().decode(TokenResponse.self, from: data)
            accessToken = token.access_token
            isConnected = true
            await loadInbox()
        } catch {
            errorMessage = "Logowanie nie powiodło się: \(error.localizedDescription)"
        }
    }

    func loadInbox() async {
        guard let accessToken else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            var request = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages?maxResults=25")!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            let (data, _) = try await URLSession.shared.data(for: request)
            let list = try JSONDecoder().decode(MessageList.self, from: data)
            var loaded: [MailMessage] = []
            for item in list.messages ?? [] {
                var detail = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/\(item.id)?format=metadata&metadataHeaders=From&metadataHeaders=Subject&metadataHeaders=Date")!)
                detail.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
                let (body, _) = try await URLSession.shared.data(for: detail)
                let message = try JSONDecoder().decode(MessageDetail.self, from: body)
                let headers = message.payload?.headers ?? []
                loaded.append(MailMessage(
                    id: item.id,
                    sender: headers.first { $0.name.lowercased() == "from" }?.value ?? "Nieznany nadawca",
                    subject: headers.first { $0.name.lowercased() == "subject" }?.value ?? "(brak tematu)",
                    snippet: message.snippet ?? "",
                    date: headers.first { $0.name.lowercased() == "date" }?.value ?? ""
                ))
            }
            messages = loaded
        } catch {
            errorMessage = "Nie udało się pobrać poczty: \(error.localizedDescription)"
        }
    }

    func send(to: String, subject: String, body: String) async throws {
        guard let accessToken else { throw MailError.notConnected }
        let raw = "To: \(to)\r\nSubject: \(subject)\r\nContent-Type: text/plain; charset=UTF-8\r\n\r\n\(body)"
        let encoded = Data(raw.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        var request = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/send")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["raw": encoded])
        let (_, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw MailError.sendFailed }
    }

    private static func randomString(length: Int) -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return String((0..<length).compactMap { _ in chars.randomElement() })
    }
    private static func sha256(_ value: String) -> [UInt8] {
        // CryptoKit supplies SHA-256 without an external dependency.
        Array(SHA256.hash(data: Data(value.utf8)))
    }
    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

import CryptoKit

extension GmailViewModel: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
    }
}

private struct TokenResponse: Decodable { let access_token: String }
private struct MessageList: Decodable { let messages: [MessageID]? }
private struct MessageID: Decodable { let id: String }
private struct MessageDetail: Decodable {
    let snippet: String?
    let payload: Payload?
    struct Payload: Decodable {
        let headers: [Header]?
    }
    struct Header: Decodable { let name: String; let value: String }
}
private enum MailError: Error { case notConnected, sendFailed }
