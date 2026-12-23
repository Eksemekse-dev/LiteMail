import Foundation

let imap = MailServer(host: "127.0.0.1", port: 1143, tls: false)
let smtp = MailServer(host: "127.0.0.1", port: 2525, tls: false)
let me = Credentials(email: "me@gmail.com", password: "secret")

func check(_ ok: Bool, _ name: String) {
    print(ok ? "OK  " : "BŁĄD", name)
    if !ok { exit(1) }
}

try await MailClient.verify(me, server: imap)
check(true, "logowanie")

do {
    try await MailClient.verify(Credentials(email: "me@gmail.com", password: "zle"), server: imap)
    check(false, "złe hasło")
} catch MailError.login {
    check(true, "złe hasło")
}

for box in [Mailbox.inbox, .sent] {
    let list = try await MailClient.fetch(box, me, server: imap)
    check(list.count == 1 && list[0].id == "7", "pobranie \(box)")
    check(list[0].subject == "Cześć", "temat")
    check(list[0].snippet == "Gęś OK", "podgląd: \(list[0].snippet)")
    check(list[0].date != nil, "data")
    if box == .inbox { check(list[0].sender == "Zażółć", "nadawca: \(list[0].sender)") }
}

try await MailClient.send(to: "a@example.com, b@example.com", subject: "Zażółć", body: "Test\n.\nkoniec", me, server: smtp)
check(true, "wysyłanie")

do {
    try await MailClient.send(to: "a@b.pl\r\nBcc: x@y.pl", subject: "", body: "", me, server: smtp)
    check(false, "wstrzyknięcie nagłówka")
} catch MailError.address {
    check(true, "wstrzyknięcie nagłówka")
}

let long = String(repeating: "żółw ", count: 30)
check(MIME.decodeHeader(MIME.encodeHeader(long).replacingOccurrences(of: "\r\n", with: "")) == long, "długi temat")
