import SwiftUI
import YabDesign

/// Add Custom Endpoint, a page in Models' place as the key page is
/// (APIKeyPage): Models' tile, which API the endpoint speaks, its name,
/// address and model, and the key. One button checks the key there and
/// keeps it; taken, it is back to Models, where its row says so; turned
/// down, why, under the fields, everything kept there to fix.
struct CustomEndpointPage: View {
    @ObservedObject var browser: Browser
    let page: APIKeys.EndpointPage
    @ObservedObject private var keys = APIKeys.shared
    @ObservedObject private var accounts = PlanAccounts.shared

    @State private var format: CustomEndpoint.Format = .openai
    @State private var name = ""
    @State private var url = ""
    @State private var model = ""
    @State private var key = ""
    @State private var checking = false
    @State private var trouble: String?
    @State private var filled = false

    /// The account it edits, while it is still here.
    private var editing: PlanAccount? { page.editing.flatMap { accounts.account($0) } }

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Every field it needs: the key only when adding.
    private var blank: Bool {
        trimmed(name).isEmpty || trimmed(url).isEmpty || trimmed(model).isEmpty || (editing == nil && trimmed(key).isEmpty)
    }

    private var title: String {
        if checking { return "Checking the key with \(trimmed(name).isEmpty ? "the endpoint" : trimmed(name))…" }
        return editing == nil ? "Add a Custom Endpoint" : "Edit \(editing?.title ?? "Endpoint")"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ArrivalFrame {
                VStack(spacing: 0) {
                    mark
                    Text(title)
                        .font(.system(size: 17, weight: .medium))
                        .padding(.top, 16)
                        .id(title)
                        .transition(.opacity)
                    Text(blurb)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 340)
                        .padding(.top, 6)
                    Picker("API", selection: $format) {
                        ForEach(CustomEndpoint.Format.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 340)
                    .disabled(checking || editing != nil)
                    .padding(.top, 16)
                    VStack(spacing: 8) {
                        field("Name", text: $name, prompt: "magpie")
                        field("Address", text: $url, prompt: format.placeholder)
                        field("Model", text: $model, prompt: format == .openai ? "gpt-5.5" : "claude-sonnet-4-6")
                        SecureField("API Key", text: $key, prompt: Text(keyPrompt))
                            .textFieldStyle(.roundedBorder)
                            .labelsHidden()
                            .multilineTextAlignment(.leading)
                            .frame(width: 340)
                            .disabled(checking)
                            .onSubmit { go() }
                            .onChange(of: key) { _, _ in trouble = nil }
                    }
                    .padding(.top, 12)
                    if let trouble {
                        TroubleLine(words: trouble)
                            .frame(maxWidth: 360)
                            .padding(.top, 12)
                    }
                    if checking {
                        Button("Cancel") { checking = false }
                            .settingsButton(.quiet)
                            .padding(.top, 20)
                    } else {
                        Button(editing == nil ? "Add Endpoint" : "Save") { go() }
                            .settingsButton(.primary)
                            .disabled(blank)
                            .padding(.top, 20)
                    }
                }
                .animation(Motion.settle, value: checking)
                .animation(Motion.settle, value: trouble)
            }
            Button {
                keys.endpoint = nil
            } label: {
                HStack(spacing: 4) {
                    Symbol("chevron.left", size: 11, weight: .semibold)
                    Text("Models")
                }
            }
            .settingsButton(.quiet)
            .keyboardShortcut(.cancelAction)
            .padding(12)
        }
        .onAppear(perform: fill)
    }

    /// Which agent runs it, in the words a person picks the API by.
    private var blurb: String {
        format == .openai
            ? "Codex runs it through the Responses API. Billed by the endpoint, the key kept in this Mac’s keychain."
            : "Claude Code runs it through the Messages API. Billed by the endpoint, the key kept in this Mac’s keychain."
    }

    private var keyPrompt: String {
        guard let editing else { return "API key" }
        return "Leave empty to keep " + (editing.tail ?? "the key")
    }

    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        TextField(label, text: text, prompt: Text(prompt))
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            .multilineTextAlignment(.leading)
            .autocorrectionDisabled()
            .frame(width: 340)
            .disabled(checking)
            .onSubmit { go() }
            .onChange(of: text.wrappedValue) { _, _ in trouble = nil }
    }

    /// Editing: what the account has now.
    private func fill() {
        guard !filled else { return }
        filled = true
        guard let editing, let endpoint = editing.endpoint else { return }
        format = .of(editing.cli)
        name = endpoint.name
        url = endpoint.url
        model = endpoint.model
    }

    /// Models' tile, a seam going round while the endpoint is asked.
    private var mark: some View {
        let size: CGFloat = 56
        return FeatureTile(icon: SettingsPage.models.icon, tint: SettingsPage.models.tint ?? .systemRed, side: size)
            .overlay { Seam(size: size, corner: size * 0.26, working: checking, ticked: false) }
            .accessibilityHidden(true)
    }

    private func go() {
        guard !blank, !checking else { return }
        guard let address = CustomEndpoint.tidy(url, format) else {
            trouble = CustomEndpoint.badAddress
            return
        }
        let endpoint = CustomEndpoint(name: trimmed(name), url: address, model: trimmed(model))
        checking = true
        trouble = nil
        let asked = key
        let chosen = self.format
        let id = editing?.id
        Task {
            let said: String?
            if let id {
                said = await accounts.editEndpoint(id, endpoint, key: asked)
            } else {
                said = await accounts.addEndpoint(endpoint, format: chosen, key: asked)
            }
            // Cancel pressed meanwhile: nothing said, the page stays.
            guard checking else { return }
            checking = false
            if let said { trouble = said } else { keys.endpoint = nil }
        }
    }
}
