import SwiftUI

/// Accesso al server Navidrome.
///
/// È l'unica schermata che si discosta dall'originale: al posto dell'account
/// servono indirizzo del server, utente e password. L'impianto resta però
/// quello del login di Spotify: logo in alto, titolo grande, campi con
/// etichetta sopra e un unico pulsante verde pieno.
struct LoginView: View {

    @EnvironmentObject private var session: AppSession

    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isPasswordVisible = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case server, username, password
    }

    private var canSubmit: Bool {
        !server.trimmingCharacters(in: .whitespaces).isEmpty
            && !username.trimmingCharacters(in: .whitespaces).isEmpty
            && !password.isEmpty
            && !isSubmitting
    }

    var body: some View {
        ZStack {
            Theme.Color.black.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    AppMark(size: 56)
                        .padding(.top, 44)
                        .padding(.bottom, 28)

                    Text("Accedi al tuo server")
                        .font(Typography.system(28, .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 32)

                    VStack(spacing: 18) {
                        LoginField(
                            label: "Indirizzo del server",
                            placeholder: "musica.esempio.com",
                            text: $server,
                            contentType: .URL,
                            keyboard: .URL,
                            submitLabel: .next
                        )
                        .focused($focusedField, equals: .server)
                        .onSubmit { focusedField = .username }

                        LoginField(
                            label: "Nome utente",
                            placeholder: "Il tuo utente Navidrome",
                            text: $username,
                            contentType: .username,
                            submitLabel: .next
                        )
                        .focused($focusedField, equals: .username)
                        .onSubmit { focusedField = .password }

                        LoginField(
                            label: "Password",
                            placeholder: "La tua password",
                            text: $password,
                            contentType: .password,
                            submitLabel: .go,
                            isSecure: !isPasswordVisible,
                            trailing: {
                                Button {
                                    isPasswordVisible.toggle()
                                } label: {
                                    Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                                        .font(Typography.system(16))
                                        .foregroundStyle(Theme.Color.textSecondary)
                                }
                                .accessibilityLabel(isPasswordVisible ? "Nascondi password" : "Mostra password")
                            }
                        )
                        .focused($focusedField, equals: .password)
                        .onSubmit { submit() }
                    }
                    .padding(.horizontal, 32)

                    if let errorMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(Typography.system(14))
                            Text(errorMessage)
                                .font(Typography.subtitle)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Theme.Color.error)
                        .padding(.horizontal, 32)
                        .padding(.top, 16)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    Button(action: submit) {
                        ZStack {
                            Capsule().fill(Theme.Color.accentBright)
                            if isSubmitting {
                                ProgressView()
                                    .progressViewStyle(.circular)
                                    .tint(Theme.Color.onAccent)
                            } else {
                                Text("Accedi")
                                    .font(Typography.system(16, .bold))
                                    .foregroundStyle(Theme.Color.onAccent)
                            }
                        }
                        .frame(height: 50)
                    }
                    .disabled(!canSubmit)
                    .opacity(canSubmit ? 1 : 0.45)
                    .padding(.horizontal, 32)
                    .padding(.top, 30)

                    Text("Le credenziali restano su questo dispositivo, protette dal portachiavi, e vengono inviate solo al server che indichi.")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                        .padding(.top, 26)
                        .padding(.bottom, 40)
                }
                // Toccando fuori dai campi la tastiera scende.
                .contentShape(Rectangle())
                .onTapGesture { focusedField = nil }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .tint(Theme.Color.accent)
        .animation(Theme.Motion.control, value: errorMessage)

    }

    private func submit() {
        guard canSubmit else { return }
        focusedField = nil
        isSubmitting = true
        errorMessage = nil

        Task {
            do {
                try await session.signIn(
                    server: server.trimmingCharacters(in: .whitespaces),
                    username: username.trimmingCharacters(in: .whitespaces),
                    password: password
                )
            } catch {
                errorMessage = (error as? SubsonicError)?.errorDescription ?? error.localizedDescription
                isSubmitting = false
            }
        }
    }
}

/// Campo di testo con etichetta sopra e bordo sottile, che si accende quando
/// il campo è attivo.
private struct LoginField<Trailing: View>: View {

    let label: String
    let placeholder: String
    @Binding var text: String
    var contentType: UITextContentType?
    var keyboard: UIKeyboardType = .default
    var submitLabel: SubmitLabel = .next
    var isSecure: Bool = false
    @ViewBuilder var trailing: () -> Trailing

    @FocusState private var isFocused: Bool

    init(
        label: String,
        placeholder: String,
        text: Binding<String>,
        contentType: UITextContentType? = nil,
        keyboard: UIKeyboardType = .default,
        submitLabel: SubmitLabel = .next,
        isSecure: Bool = false,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.label = label
        self.placeholder = placeholder
        self._text = text
        self.contentType = contentType
        self.keyboard = keyboard
        self.submitLabel = submitLabel
        self.isSecure = isSecure
        self.trailing = trailing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label)
                .font(Typography.system(13, .bold))
                .foregroundStyle(Theme.Color.textPrimary)

            HStack(spacing: 10) {
                Group {
                    if isSecure {
                        SecureField("", text: $text, prompt: promptText)
                    } else {
                        TextField("", text: $text, prompt: promptText)
                    }
                }
                .font(Typography.system(15))
                .foregroundStyle(Theme.Color.textPrimary)
                .tint(Theme.Color.accent)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(contentType)
                .keyboardType(keyboard)
                .submitLabel(submitLabel)
                .focused($isFocused)

                trailing()
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Theme.Color.field)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(
                                isFocused ? Theme.Color.textPrimary : Theme.Color.textPrimary.opacity(0.15),
                                lineWidth: 1
                            )
                    )
            )
            .animation(Theme.Motion.control, value: isFocused)
        }
    }

    private var promptText: Text {
        Text(t(placeholder)).foregroundStyle(Theme.Color.textTertiary)
    }
}
