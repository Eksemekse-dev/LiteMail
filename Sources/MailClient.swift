import Foundation
import Network

enum Mailbox: String, CaseIterable, Identifiable {
    case inbox, starred, sent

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

struct Credentials: Codable, Equatable {
    let email: String
    let password: String
}

struct MailServer {
    let host: String
    let port: UInt16
    var tls = true

    static let imap = MailServer(host: "imap.gmail.com", port: 993)
    static let smtp = MailServer(host: "smtp.gmail.com", port: 465)
}

enum MailError: LocalizedError {
    case login, connection, rejected(String), address, noFolder

    var errorDescription: String? {
        switch self {
        case .login: return "Gmail odrzucił adres lub hasło do aplikacji."
        case .connection: return "Brak połączenia z serwerem poczty."
        case .rejected(let reply): return "Serwer odrzucił polecenie: \(reply)"
        case .address: return "Nieprawidłowy adres e-mail."
        case .noFolder: return "Nie znaleziono tego folderu. Sprawdź w ustawieniach Gmaila, czy jest widoczny w IMAP."
        }
    }
}

/// Jedno połączenie tekstowe z serwerem (IMAP lub SMTP).
private final class Line {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "litemail.net")
    private var buffer = Data()

    init(_ server: MailServer) {
        connection = NWConnection(host: NWEndpoint.Host(server.host), port: NWEndpoint.Port(rawValue: server.port)!,
                                  using: server.tls ? .tls : .tcp)
    }

    func open() async throws {
        // Limit czasu całej sesji; anulowanie przerywa oczekujące odczyty.
        queue.asyncAfter(deadline: .now() + 60) { [connection] in connection.cancel() }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            var finished = false
            connection.stateUpdateHandler = { [connection] state in
                guard !finished else { return }
                switch state {
                case .ready:
                    finished = true
                    done.resume()
                case .waiting, .failed, .cancelled:
                    finished = true
                    connection.cancel()
                    done.resume(throwing: MailError.connection)
                default: break
                }
            }
            connection.start(queue: queue)
        }
    }

    func close() { connection.cancel() }

    func write(_ text: String) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            connection.send(content: Data(text.utf8), completion: .contentProcessed { error in
                if error == nil { done.resume() } else { done.resume(throwing: MailError.connection) }
            })
        }
    }

    private func fill() async throws {
        let chunk: Data = try await withCheckedThrowingContinuation { done in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                if let data, !data.isEmpty { done.resume(returning: data) }
                else { done.resume(throwing: MailError.connection) }
            }
        }
        buffer.append(chunk)
    }

    func readLine() async throws -> String {
        while true {
            if let end = buffer.range(of: Data("\r\n".utf8)) {
                let line = String(decoding: buffer[buffer.startIndex..<end.lowerBound], as: UTF8.self)
                buffer = Data(buffer[end.upperBound...])
                return line
            }
            try await fill()
        }
    }

    func read(count: Int) async throws -> Data {
        while buffer.count < count { try await fill() }
        let result = Data(buffer.prefix(count))
        buffer = Data(buffer.dropFirst(count))
        return result
    }
}

private struct Reply {
    var text = ""
    var literals: [Data] = []
}

private final class IMAP {
    private let line: Line
    private var tag = 0

    init(_ server: MailServer) { line = Line(server) }

    func open(_ credentials: Credentials) async throws {
        try await line.open()
        _ = try await line.readLine()
        do {
            _ = try await run("LOGIN \(try quoted(credentials.email)) \(try quoted(credentials.password))")
        } catch MailError.rejected {
            throw MailError.login
        }
    }

    func close() { line.close() }

    func quoted(_ value: String) throws -> String {
        guard !value.unicodeScalars.contains(where: { $0.value < 32 }) else { throw MailError.login }
        return "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    func run(_ command: String) async throws -> [Reply] {
        tag += 1
        let name = "a\(tag)"
        try await line.write("\(name) \(command)\r\n")
        var replies: [Reply] = []
        while true {
            var reply = Reply()
            while true {
                let part = try await line.readLine()
                reply.text += part
                // {n} na końcu linii zapowiada n bajtów danych.
                guard part.hasSuffix("}"), let brace = part.lastIndex(of: "{"),
                      let count = Int(part[part.index(after: brace)...].dropLast()), count >= 0, count < 1_000_000
                else { break }
                reply.literals.append(try await line.read(count: count))
            }
            if reply.text.hasPrefix(name + " ") {
                guard reply.text.hasPrefix(name + " OK") else {
                    throw MailError.rejected(String(reply.text.dropFirst(name.count + 1)))
                }
                return replies
            }
            replies.append(reply)
        }
    }
}

enum MailClient {
    static func verify(_ credentials: Credentials, server: MailServer = .imap) async throws {
        let imap = IMAP(server)
        defer { imap.close() }
        try await imap.open(credentials)
    }

    static func fetch(_ box: Mailbox, _ credentials: Credentials, server: MailServer = .imap) async throws -> [MailMessage] {
        let imap = IMAP(server)
        defer { imap.close() }
        try await imap.open(credentials)

        var folder = "\"INBOX\""
        if box != .inbox {
            // Nazwy folderów Gmaila zależą od języka konta, więc szukamy po atrybucie.
            let flag = box == .sent ? "\\Sent" : "\\Flagged"
            let list = try await imap.run("LIST \"\" \"*\"")
            guard let entry = list.first(where: { $0.text.contains(flag) }) else { throw MailError.noFolder }
            if let literal = entry.literals.first {
                folder = try imap.quoted(String(decoding: literal, as: UTF8.self))
            } else if let range = entry.text.range(of: #""(\\.|[^"\\])*"$"#, options: .regularExpression) {
                folder = String(entry.text[range])
            } else {
                folder = String(entry.text.split(separator: " ").last ?? "")
            }
        }

        let status = try await imap.run("EXAMINE \(folder)")
        let total = status.compactMap { reply -> Int? in
            let words = reply.text.split(separator: " ")
            return words.count == 3 && words[2] == "EXISTS" ? Int(words[1]) : nil
        }.last ?? 0
        guard total > 0 else { return [] }

        let replies = try await imap.run("FETCH \(max(1, total - 24)):\(total) (UID INTERNALDATE BODY.PEEK[]<0.32768>)")
        let dates = DateFormatter()
        dates.locale = Locale(identifier: "en_US_POSIX")
        dates.dateFormat = "d-MMM-yyyy HH:mm:ss Z"

        return replies.compactMap { reply -> MailMessage? in
            guard let raw = reply.literals.first,
                  let uidRange = reply.text.range(of: #"UID \d+"#, options: .regularExpression) else { return nil }
            var date: Date?
            if let range = reply.text.range(of: #"INTERNALDATE "[^"]+""#, options: .regularExpression) {
                let value = reply.text[range].dropFirst(14).dropLast()
                date = dates.date(from: value.trimmingCharacters(in: .whitespaces))
            }
            let mime = MIME(raw)
            let person = MIME.decodeHeader(mime.headers[box == .sent ? "to" : "from"] ?? "Nieznany")
            let subject = MIME.decodeHeader(mime.headers["subject"] ?? "")
            return MailMessage(
                id: String(reply.text[uidRange].dropFirst(4)),
                sender: MIME.displayName(person),
                subject: subject.isEmpty ? "(brak tematu)" : subject,
                snippet: mime.preview(),
                date: date)
        }.reversed()
    }

    static func send(to: String, subject: String, body: String, _ credentials: Credentials,
                     server: MailServer = .smtp) async throws {
        let recipients = to.split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let forbidden = CharacterSet(charactersIn: "<> \r\n")
        guard !recipients.isEmpty, recipients.allSatisfy({
            $0.contains("@") && $0.rangeOfCharacter(from: forbidden) == nil
        }) else { throw MailError.address }

        let line = Line(server)
        defer { line.close() }
        try await line.open()

        func expect(_ code: String) async throws {
            var reply = try await line.readLine()
            while reply.dropFirst(3).hasPrefix("-") { reply = try await line.readLine() }
            guard reply.hasPrefix(code) else {
                if reply.hasPrefix("535") { throw MailError.login }
                throw MailError.rejected(reply)
            }
        }
        func command(_ text: String, _ code: String) async throws {
            try await line.write(text + "\r\n")
            try await expect(code)
        }

        try await expect("220")
        try await command("EHLO litemail.local", "250")
        let auth = Data("\u{0}\(credentials.email)\u{0}\(credentials.password)".utf8).base64EncodedString()
        try await command("AUTH PLAIN \(auth)", "235")
        try await command("MAIL FROM:<\(credentials.email)>", "250")
        for recipient in recipients { try await command("RCPT TO:<\(recipient)>", "25") }
        try await command("DATA", "354")
        let content = Data(body.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        let message = [
            "From: <\(credentials.email)>",
            "To: \(recipients.joined(separator: ",\r\n "))",
            "Subject: \(MIME.encodeHeader(subject))",
            "MIME-Version: 1.0",
            "Content-Type: text/plain; charset=UTF-8",
            "Content-Transfer-Encoding: base64",
            "",
            content,
            "."
        ].joined(separator: "\r\n")
        try await command(message, "250")
        try? await line.write("QUIT\r\n")
    }
}

/// Minimalny odczyt MIME: nagłówki i krótki podgląd treści.
struct MIME {
    var headers: [String: String] = [:]
    private var body = ""

    // Latin-1 zachowuje każdy bajt 1:1, więc właściwe kodowanie można zastosować później.
    init(_ data: Data) { self.init(String(data: data, encoding: .isoLatin1) ?? "") }

    private init(_ text: String) {
        let parts = text.components(separatedBy: "\r\n\r\n")
        let head = parts[0].replacingOccurrences(of: "\r\n[ \t]+", with: " ", options: .regularExpression)
        for row in head.components(separatedBy: "\r\n") {
            guard let colon = row.firstIndex(of: ":") else { continue }
            let raw = row[row.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            // Surowe UTF-8 w nagłówkach odzyskujemy z bajtów.
            let value = raw.data(using: .isoLatin1).flatMap { String(data: $0, encoding: .utf8) } ?? raw
            headers[row[..<colon].lowercased()] = value
        }
        body = parts.dropFirst().joined(separator: "\r\n\r\n")
    }

    func preview() -> String {
        String(text(depth: 0).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(160))
    }

    private func parameter(_ name: String, in value: String) -> String? {
        guard let range = value.range(of: name + #"=("[^"]*"|[^; ]+)"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return String(value[range].dropFirst(name.count + 1)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }

    private func text(depth: Int) -> String {
        let type = headers["content-type"] ?? "text/plain"
        let kind = type.lowercased()
        if kind.hasPrefix("multipart/"), depth < 5, let boundary = parameter("boundary", in: type) {
            let parts = body.components(separatedBy: "--" + boundary).dropFirst()
                .filter { !$0.hasPrefix("--") }
                .map { MIME(String($0.drop(while: { $0 == "\r\n" || $0 == " " }))) }
            let plain = parts.first { ($0.headers["content-type"] ?? "text/plain").lowercased().hasPrefix("text/plain") }
            for part in (plain.map { [$0] } ?? []) + parts {
                let result = part.text(depth: depth + 1)
                if !result.isEmpty { return result }
            }
            return ""
        }
        guard kind.hasPrefix("text/") else { return "" }
        let encoding = (headers["content-transfer-encoding"] ?? "").lowercased()
        var bytes = body.data(using: .isoLatin1) ?? Data()
        if encoding == "base64" {
            var clean = body.filter { !$0.isWhitespace }
            clean = String(clean.prefix(clean.count / 4 * 4))
            bytes = Data(base64Encoded: clean) ?? Data()
        } else if encoding == "quoted-printable" {
            bytes = MIME.quotedPrintable(body)
        }
        var result = MIME.string(bytes, charset: parameter("charset", in: type) ?? "utf-8")
        if kind.hasPrefix("text/html") {
            result = result
                .replacingOccurrences(of: #"(?is)<(style|script|head)\b.*?(</\1>|$)"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"<[^>]*>?"#, with: " ", options: .regularExpression)
            for (entity, char) in [("&nbsp;", " "), ("&quot;", "\""), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")] {
                result = result.replacingOccurrences(of: entity, with: char)
            }
        }
        return result
    }

    static func string(_ data: Data, charset: String) -> String {
        let cf = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
        if cf != kCFStringEncodingInvalidId {
            let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
            if let value = String(data: data, encoding: encoding) { return value }
        }
        // Ucięty podgląd może kończyć się w połowie znaku.
        return String(decoding: data, as: UTF8.self)
    }

    static func quotedPrintable(_ text: String) -> Data {
        let input = Array(text.replacingOccurrences(of: "=\r\n", with: "").utf8)
        var output = Data()
        var i = 0
        while i < input.count {
            if input[i] == 61, i + 2 < input.count,
               let byte = UInt8(String(decoding: input[(i + 1)...(i + 2)], as: UTF8.self), radix: 16) {
                output.append(byte)
                i += 3
            } else {
                // Tekst pochodzi z Latin-1: znaki spoza ASCII składamy z powrotem w jeden bajt.
                if input[i] >= 0xC2, input[i] <= 0xC3, i + 1 < input.count {
                    output.append((input[i] & 0x03) << 6 | (input[i + 1] & 0x3F))
                    i += 2
                } else {
                    output.append(input[i])
                    i += 1
                }
            }
        }
        return output
    }

    static func decodeHeader(_ value: String) -> String {
        let joined = value.replacingOccurrences(of: #"\?=\s+=\?"#, with: "?==?", options: .regularExpression)
        guard let regex = try? NSRegularExpression(pattern: #"=\?([^?*]+)(?:\*[^?]*)?\?([bBqQ])\?([^?]*)\?="#) else { return joined }
        let source = joined as NSString
        var result = ""
        var last = 0
        for match in regex.matches(in: joined, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: last, length: match.range.location - last))
            let charset = source.substring(with: match.range(at: 1))
            let payload = source.substring(with: match.range(at: 3))
            let bytes = source.substring(with: match.range(at: 2)).lowercased() == "b"
                ? Data(base64Encoded: payload) ?? Data()
                : quotedPrintable(payload.replacingOccurrences(of: "_", with: " "))
            result += string(bytes, charset: charset)
            last = match.range.location + match.range.length
        }
        return result + source.substring(from: last)
    }

    static func encodeHeader(_ value: String) -> String {
        // Dzielimy po całych znakach, żeby każde słowo MIME miało najwyżej 75 znaków.
        var chunks: [String] = [""]
        for character in value where !character.isNewline {
            if chunks[chunks.count - 1].utf8.count + String(character).utf8.count > 45 { chunks.append("") }
            chunks[chunks.count - 1].append(character)
        }
        return chunks.map { "=?UTF-8?B?\(Data($0.utf8).base64EncodedString())?=" }.joined(separator: "\r\n ")
    }

    static func displayName(_ value: String) -> String {
        let name = value.components(separatedBy: "<")[0].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        return name.isEmpty ? value.trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) : name
    }
}
