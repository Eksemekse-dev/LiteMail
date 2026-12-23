import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var mail: GmailViewModel
    @State private var showingCompose = false
    @State private var search = ""
    @State private var selectedTab = "Odebrane"

    private let blue = Color(red: 0.10, green: 0.33, blue: 0.78)

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                searchBar
                if !mail.isConnected {
                    Spacer()
                    LiteMailMark(size: 78)
                    Text("Twoja poczta, bez zbędnego ciężaru")
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.top, 12)
                    Text("Połącz konto Google, aby zobaczyć wiadomości i wysyłać e-maile.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 34)
                        .padding(.top, 5)
                    Button(action: mail.signIn) {
                        HStack {
                            Image(systemName: "g.circle.fill")
                            Text("Zaloguj się przez Google")
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                        .background(blue, in: Capsule())
                    }
                    .padding(.top, 24)
                    Spacer()
                } else {
                    HStack {
                        Text(selectedTab).font(.headline)
                        Spacer()
                        Button { Task { await mail.loadInbox() } } label: {
                            Image(systemName: "arrow.clockwise").foregroundStyle(.secondary)
                        }
                    }.padding(.horizontal, 20).padding(.vertical, 14)
                    if mail.isLoading { ProgressView().padding(.top, 20) }
                    List(filteredMessages) { message in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(message.sender).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Spacer()
                                Text(message.date).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Text(message.subject).font(.subheadline).lineLimit(1)
                            Text(message.snippet).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }.padding(.vertical, 5)
                    }
                    .listStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) { bottomBar }
            .alert("LiteMail", isPresented: Binding(get: { mail.errorMessage != nil }, set: { if !$0 { mail.errorMessage = nil } })) {
                Button("OK") { mail.errorMessage = nil }
            } message: { Text(mail.errorMessage ?? "") }
            .sheet(isPresented: $showingCompose) { ComposeView() }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "line.3.horizontal").font(.title3).foregroundStyle(.secondary)
            LiteMailMark(size: 34)
            Text("LiteMail").font(.system(size: 25, weight: .semibold, design: .rounded)).foregroundStyle(Color(red: 0.20, green: 0.24, blue: 0.31))
            Spacer()
            Button {} label: { Image(systemName: "questionmark.circle").font(.title3).foregroundStyle(.secondary) }
            Circle().fill(Color(red: 0.20, green: 0.48, blue: 0.83)).frame(width: 32, height: 32)
                .overlay(Text(mail.isConnected ? "G" : "L").foregroundStyle(.white).fontWeight(.semibold))
        }.padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Szukaj w poczcie", text: $search)
                .font(.subheadline)
            Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary)
        }
        .padding(15)
        .background(Color(red: 0.94, green: 0.95, blue: 0.97), in: RoundedRectangle(cornerRadius: 28))
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    private var bottomBar: some View {
        HStack {
            tab("Odebrane", icon: "tray.fill")
            Spacer()
            tab("Oznaczone", icon: "star")
            Spacer()
            tab("Wysłane", icon: "paperplane")
        }
        .padding(.horizontal, 35).padding(.vertical, 12)
        .background(.white.shadow(.drop(color: .black.opacity(0.08), radius: 5, y: -2)))
    }

    private func tab(_ name: String, icon: String) -> some View {
        Button { selectedTab = name } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18))
                Text(name).font(.caption2)
            }
            .foregroundStyle(selectedTab == name ? blue : .secondary)
        }
    }

    private var filteredMessages: [MailMessage] {
        guard !search.isEmpty else { return mail.messages }
        return mail.messages.filter { "\($0.sender) \($0.subject) \($0.snippet)".localizedCaseInsensitiveContains(search) }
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
