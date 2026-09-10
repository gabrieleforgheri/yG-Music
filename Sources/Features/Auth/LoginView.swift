import SwiftUI

/// Accesso al server Navidrome.
/// È l'unica schermata che si discosta dall'originale: al posto di e-mail e password
/// dell'account servono indirizzo del server, utente e password.
struct LoginView: View {

    @EnvironmentObject private var session: AppSession

    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isPasswordVisible = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    @FocusState private var focusedField: Field?

    private enum Field: Hashable { case server, username, password }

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
                        .padding(.top, 48)
                        .padding(.bottom, 32)

                    Text("Accedi al tuo server")
                        .font(Typography.displayLarge)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 36)

                    VStack(spacing: 20) {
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
                            keyboard: .default,
                            submitLabel: .next
                        )
                        .focused($focusedField, equals: .username)
                        .onSubmit { focusedField = .password }

                        LoginField(
                            label: "Password",
                            placeholder: "La tua password",
                            text: $password,
                            contentType: .password,
                            keyboard: .default,
                            submitLabel: .go,
                            isSecure: !isPasswordVisible,
                            trailing: {
                                Button {
                                    isPasswordVisible.toggle()
                                } label: {
                                    Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                                        .font(.system(size: 16))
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
                                .font(.system(size: 14))
                            Text(errorMessage)
                                .font(Typography.subtitle)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Color(hex: 0xF15E6C))
                        .padding(.horizontal, 32)
                        .padding(.top, 18)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    Button(action: submit) {
                        ZStack {
                            Capsule().fill(Theme.Color.accentBright)
                            if isSubmitting {
                                ProgressView()
                                    .progressViewStyle(.circular)
                                    .tint(.black)
                            } else {
                                Text("Accedi")
                                    .font(Typography.button)
                                    .foregroundStyle(.black)
                            }
                        }
                        .frame(height: 50)
                    }
                    .disabled(!canSubmit)
                    .opacity(canSubmit ? 1 : 0.45)
                    .padding(.horizontal, 32)
                    .padding(.top, 32)

                    Text("Le credenziali restano sul dispositivo, protette dal portachiavi di sistema, e vengono inviate solo al server che indichi.")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                        .padding(.top, 28)
                        .padding(.bottom, 48)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(Theme.Motion.control, value: errorMessage)
        .onAppear { focusedField = .server }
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

/// Campo di testo con etichetta sopra, sfondo scuro e bordo sottile.
private struct LoginField<Trailing: View>: View {

    let label: String
    let placeholder: String
    @Binding var text: String
    var contentType: UITextContentType?
    var keyboard: UIKeyboardType = .default
    var submitLabel: SubmitLabel = .next
    var isSecure: Bool = false
    @ViewBuilder var trailing: () -> Trailing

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
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(Typography.cardTitle)
                .foregroundStyle(Theme.Color.textPrimary)

            HStack(spacing: 10) {
                Group {
                    if isSecure {
                        SecureField("", text: $text, prompt: promptText)
                    } else {
                        TextField("", text: $text, prompt: promptText)
                    }
                }
                .font(Typography.rowTitle)
                .foregroundStyle(Theme.Color.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(contentType)
                .keyboardType(keyboard)
                .submitLabel(submitLabel)

                trailing()
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Theme.Color.field)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
                    )
            )
        }
    }

    private var promptText: Text {
        Text(placeholder).foregroundStyle(Theme.Color.textTertiary)
    }
}
