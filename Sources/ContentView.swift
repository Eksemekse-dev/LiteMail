import SwiftUI

private let brandBlue = Color(red: 0.10, green: 0.40, blue: 0.92)

struct ContentView: View {
    @EnvironmentObject private var mail: GmailViewModel

    var body: some View {
        TabView {
            ForEach(Mailbox.allCases) { box in
                MailboxView(box: box)
                    .tabItem { Label(box.title, systemImage: box.icon) }
            }
        }
        .tint(brandBlue)
        .minimizingTabBar()
        .alert("LiteMail", isPresented: Binding(get: { mail.errorMessage != nil }, set: { if !$0 { mail.errorMessage = nil } })) {
            Button("OK") { mail.errorMessage = nil }
        } message: { Text(mail.errorMessage ?? "") }
    }
}

private struct MailboxView: View {
    let box: Mailbox
    @EnvironmentObject private var mail: GmailViewModel
    @State private var search = ""
    @State private var showingCompose = false

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                if mail.isConnected {
                    messageList
                } else {
                    WelcomeView()
                }
            }
            .navigationTitle(mail.isConnected ? box.title : "LiteMail")
            .toolbar {
                if mail.isConnected {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button { Task { await mail.load(box) } } label: {
                                Label("Odśwież", systemImage: "arrow.clockwise")
                            }
                            Button(role: .destructive) { mail.signOut() } label: {
                                Label("Wyloguj", systemImage: "rectangle.portrait.and.arrow.right")
                            }
                        } label: {
                            Image(systemName: "person.crop.circle")
                        }
                        .accessibilityLabel("Konto")
                    }
                }
            }
        }
        .sheet(isPresented: $showingCompose) { ComposeView() }
    }

    private var messageList: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(filteredMessages) { MessageRow(message: $0) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 90)
        }
        .refreshable { await mail.load(box) }
        .searchable(text: $search, prompt: "Szukaj w poczcie")
        .overlay {
            if filteredMessages.isEmpty {
                if mail.loading.contains(box) {
                    ProgressView()
                } else {
                    Text(search.isEmpty ? "Brak wiadomości" : "Brak wyników")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Button { showingCompose = true } label: {
                Image(systemName: "square.and.pencil")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 60, height: 60)
                    .glass(in: Circle(), tint: brandBlue, interactive: true)
            }
            .accessibilityLabel("Nowa wiadomość")
            .padding(20)
        }
        .task { await mail.load(box) }
    }

    private var filteredMessages: [MailMessage] {
        let all = mail.messages[box] ?? []
        guard !search.isEmpty else { return all }
        return all.filter { "\($0.sender) \($0.subject) \($0.snippet)".localizedCaseInsensitiveContains(search) }
    }
}

private struct MessageRow: View {
    let message: MailMessage

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(String(message.sender.prefix(1)).uppercased())
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(brandBlue.gradient, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(message.sender).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer()
                    if let date = message.date {
                        Text(date, format: Calendar.current.isDateInToday(date)
                             ? .dateTime.hour().minute()
                             : .dateTime.day().month(.abbreviated))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(message.subject).font(.subheadline).lineLimit(1)
                Text(message.snippet).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

private struct WelcomeView: View {
    @EnvironmentObject private var mail: GmailViewModel
    @State private var email = ""
    @State private var password = ""
    @State private var imapHost = "imap.gmail.com"
    @State private var smtpHost = "smtp.gmail.com"

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                LiteMailMark(size: 92)
                    .shadow(color: brandBlue.opacity(0.35), radius: 22, y: 12)
                Text("Połącz swoją skrzynkę")
                    .font(.title2.weight(.bold))
                Text("LiteMail używa IMAP do odbierania i SMTP do wysyłania wiadomości. Wpisz hasło aplikacji wygenerowane u dostawcy poczty.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                VStack(alignment: .leading, spacing: 12) {
                    TextField("Adres e-mail", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.emailAddress)
                    SecureField("Hasło aplikacji", text: $password)
                        .textContentType(.password)
                    Divider()
                    Text("Serwery pocztowe").font(.headline)
                    TextField("Serwer IMAP", text: $imapHost)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Serwer SMTP", text: $smtpHost)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("Połączenia TLS: IMAP 993, SMTP 465. Domyślne adresy są ustawione dla Gmaila.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))

                Button {
                    Task {
                        await mail.connect(email: email, password: password, imapHost: imapHost, smtpHost: smtpHost)
                    }
                } label: {
                    HStack {
                        if mail.isConnecting { ProgressView().tint(.white) }
                        Text(mail.isConnecting ? "Łączenie…" : "Połącz konto")
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(brandBlue, in: Capsule())
                }
                .disabled(mail.isConnecting || email.isEmpty || password.isEmpty || imapHost.isEmpty || smtpHost.isEmpty)
            }
            .padding(22)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
    }
}

/// Kolorowe tło, dzięki któremu szkło ma co załamywać.
private struct Backdrop: View {
    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
            Circle().fill(brandBlue.opacity(0.35)).frame(width: 340).blur(radius: 90).offset(x: -130, y: -260)
            Circle().fill(Color.purple.opacity(0.22)).frame(width: 300).blur(radius: 90).offset(x: 150, y: 40)
            Circle().fill(Color.cyan.opacity(0.25)).frame(width: 280).blur(radius: 90).offset(x: -90, y: 320)
        }
        .ignoresSafeArea()
    }
}

/// Liquid Glass na iOS 26, materiał na starszych systemach.
private extension View {
    @ViewBuilder
    func glass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else if let tint {
            background(tint, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
        }
    }

    @ViewBuilder
    func minimizingTabBar() -> some View {
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}

private struct ComposeView: View {
    @EnvironmentObject private var mail: GmailViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var to = ""
    @State private var subject = ""
    @State private var bodyText = ""
    @State private var sending = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Do", text: $to).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                TextField("Temat", text: $subject)
                TextEditor(text: $bodyText).frame(minHeight: 220)
            }
            .navigationTitle("Nowa wiadomość")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        sending = true
                        Task {
                            do {
                                try await mail.send(to: to, subject: subject, body: bodyText)
                                dismiss()
                                await mail.load(.sent)
                            } catch let sendError {
                                self.error = sendError.localizedDescription
                            }
                            sending = false
                        }
                    } label: { if sending { ProgressView() } else { Image(systemName: "paperplane.fill") } }
                    .disabled(to.isEmpty || sending)
                }
            }
            .alert("Nie udało się wysłać", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }
    }
}


private struct LiteMailMark: View {
    var size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.20, green: 0.48, blue: 0.92),
                            Color(red: 0.12, green: 0.30, blue: 0.70)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: "envelope.fill")
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(.white)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "sparkle")
                        .font(.system(size: size * 0.22, weight: .bold))
                        .foregroundStyle(Color(red: 0.98, green: 0.83, blue: 0.42))
                        .offset(x: size * 0.13, y: -size * 0.12)
                }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("LiteMail")
    }
}
