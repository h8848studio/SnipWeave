import SwiftUI

struct AISettings: View {
  private weak var window: PreferencesWindow?
  @ObservedObject private var keys = AIKeySession.shared
  @State private var form: AISettingsForm
  @State private var pending: Confirmation?
  @State private var feedback = ""
  @State private var reported: AIConfiguration?
  @State private var failed = false
  @State private var job: Task<Void, Never>?
  @State private var confirmClear = false

  init(form: AISettingsForm = AISettingsForm(), window: PreferencesWindow? = nil) {
    self.window = window
    _form = State(initialValue: form)
  }

  private var draft: AIConfiguration { form.draft }
  private var active: AIConfiguration { form.profiles.active }
  private var status: AIConfiguration.FormStatus { form.status }
  private var needsAccess: Bool { status == .saved && keys.needsAccess(draft) }
  private var activeName: String {
    guard active.enabled else { return L("ai.inactive") }
    return L("ai.active") + " " + active.serviceName + " · " + active.model
  }

  private var serviceNote: String {
    guard form.replacesSavedService else { return L("ai.keychainNote") }
    return String(format: L("ai.replaceNote"), form.saved.serviceName)
  }

  private var hint: String {
    switch status {
    case .off: return L("ai.off")
    case .missingKey: return ""
    case .saved: return L(needsAccess ? "ai.error.accessRequired" : "ai.saved")
    case .edited: return L("ai.unsavedHint")
    }
  }

  private func field<T>(_ path: WritableKeyPath<AIConfiguration, T>) -> Binding<T> {
    let provider = draft.provider
    return Binding(get: { form.configuration(for: provider)[keyPath: path] },
                   set: { form.edit(path, value: $0, for: provider) })
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Toggle(L("ai.enable"), isOn: Binding(get: { draft.enabled }, set: setEnabled))
          .toggleStyle(.switch)
        Spacer()
        Text(verbatim: activeName).lineLimit(1).truncationMode(.middle)
          .font(.callout).foregroundStyle(.secondary).help(activeName)
      }
      Text(L(draft.aiFirst ? "ai.privacyAI" : "ai.privacy")).font(.callout).fixedSize(horizontal: false, vertical: true)
      GroupBox {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
          GridRow {
            Text(L("ai.protocol"))
            Picker(L("ai.protocol"), selection: Binding(get: { draft.provider }, set: { provider in
              pending = nil
              feedback = ""
              failed = false
              form.select(provider)
            })) {
              Text(L("ai.openAI")).tag(AIProvider.openAI)
              Text(L("ai.claude")).tag(AIProvider.claude)
            }.labelsHidden().pickerStyle(.segmented)
          }
          GridRow {
            Text(L("ai.base"))
            TextField(draft.provider.base, text: field(\.base))
              .accessibilityLabel(Text(L("ai.base"))).disableAutocorrection(true).id(draft.provider)
          }
          GridRow {
            Text(L("ai.model"))
            TextField(L("ai.modelHint"), text: field(\.model)).id(draft.provider)
          }
          GridRow {
            Text(L("ai.key"))
            SecureField("", text: Binding(
              get: { [provider = draft.provider] in provider == draft.provider ? form.typedKey.value : "" },
              set: { [provider = draft.provider] value in
                guard provider == draft.provider else { return }
                form.typedKey.edit(value, for: draft)
              }
            ), prompt: Text(verbatim: form.keyMask).foregroundColor(.primary))
              .accessibilityLabel(Text(L("ai.key")))
              .disableAutocorrection(true).id(draft.provider)
          }
          GridRow {
            Text(L("ai.defaultRecognition"))
            Picker(L("ai.defaultRecognition"), selection: field(\.aiFirst)) {
              Text(L("ai.local")).tag(false)
              Text(L("ai.ocr")).tag(true)
            }.labelsHidden().pickerStyle(.segmented).id(draft.provider)
          }
        }.textFieldStyle(.roundedBorder).padding(7)
      }
      Text(verbatim: serviceNote).font(.caption)
        .foregroundStyle(form.replacesSavedService ? Color.primary : Color.secondary)
        .fixedSize(horizontal: false, vertical: true)
      HStack {
        Button(L("ai.clear"), role: .destructive) { confirmClear = true }
          .disabled(!form.canClear)
          .alert(L("ai.confirmClear"), isPresented: $confirmClear) {
            Button(L("ai.clearAction"), role: .destructive) { perform(.clear) }
            Button(L("tool.cancel"), role: .cancel) {}
          } message: {
            Text(L("ai.clearDetail"))
          }
        Spacer()
        if job != nil { ProgressView().controlSize(.small) }
        Button(L("ai.test")) { perform(.test) }.disabled(!form.canSubmit)
        if needsAccess {
          Button(L("ai.authorize")) { perform(.authorize) }.buttonStyle(.borderedProminent)
        } else {
          Button(L("ai.save")) { perform(.save) }.buttonStyle(.borderedProminent)
            .disabled(status != .edited || !form.canSubmit)
        }
      }
      Text(feedback.isEmpty ? hint : feedback)
        .font(.callout).foregroundStyle(failed ? Color.red : Color.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .disabled(job != nil)
    .task {
      let found = await Task.detached {
        let vault = AIKeychain()
        var presence = [AIProvider: Bool]()
        for provider in AIProvider.allCases { presence[provider] = try? vault.containsKey(for: provider) }
        return presence
      }.value
      if !Task.isCancelled { form.keyPresence.merge(found) { current, _ in current } }
    }
    .onChange(of: draft) { _, _ in
      if draft != reported { feedback = ""; failed = false }
      reported = nil
    }
    .onChange(of: form.typedKey.value) { _, key in
      if !key.isEmpty || feedback != L("ai.cleared") { feedback = ""; failed = false }
    }
    .alert(item: $pending) { request in
      let testing = request.action == .test
      let note = L(testing ? "ai.confirmTestKey" : "ai.confirmSaveKey")
      return Alert(title: Text(L("ai.destinationChanged")),
                   message: Text(verbatim: note + "\n\n" + request.destination.endpoint),
                   primaryButton: .default(Text(L(testing ? "ai.test" : "ai.save"))) {
                     guard form.typedKey.approve(request.destination, current: draft) else { return }
                     perform(request.action)
                   }, secondaryButton: .cancel(Text(L("tool.cancel"))))
    }
    .onDisappear { job?.cancel(); job = nil; pending = nil; form.discardKeys() }
  }

  private func setEnabled(_ on: Bool) {
    feedback = ""
    failed = false
    if !on && active.enabled {
      var current = active
      current.enabled = false
      do {
        try current.persist()
        form.profiles.activate(current)
      } catch {
        failed = true
        feedback = AIError.describe(error)
        return
      }
    }
    form.draft.enabled = on
    if !on {
      AIKeySession.shared.invalidate()
      form.discardKeys()
    }
  }

  private enum Action { case save, test, clear, authorize }
  private struct Confirmation: Identifiable {
    let id = UUID()
    let action: Action
    let destination: AIConfiguration
  }

  private func perform(_ action: Action) {
    guard job == nil else { return }
    if action == .test || action == .save { guard form.canSubmit else { return } }
    guard action != .save || status == .edited else { return }
    guard action != .authorize || needsAccess else { return }
    let input = draft, secret = form.typedKey.value
    feedback = ""
    failed = false
    if action != .clear && !secret.isEmpty {
      do {
        let destination = try input.validated()
        _ = try destination.authorize(secret)
        if form.typedKey.needsConfirmation(for: destination) {
          pending = Confirmation(action: action, destination: destination)
          return
        }
      } catch {
        failed = true
        feedback = AIError.describe(error)
        return
      }
    }
    // A connection test uses silent reads only. Never bring Settings forward
    // in response to a network completion.
    let restore = action == .test ? nil : window?.beginKeychainInteraction()
    job = Task { @MainActor in
      defer { reported = draft; job = nil; restore?() }
      do {
        let vault = AIKeychain()
        switch action {
        case .authorize:
          try await keys.authorizeInSettings(input, vault: vault)
          feedback = L("ai.authorized")
        case .clear:
          keys.clearAccessState()
          try await Task.detached { try vault.clearConfiguration() }.value
          form = AISettingsForm(AIProfiles())
          form.keyPresence = [.openAI: false, .claude: false]
          feedback = L("ai.cleared")
        case .test:
          let answer = try await AIClient().run(input, operation: .probe, image: nil, draftKey: secret)
          try Task.checkCancellation()
          guard answer.lowercased().contains("blue") else { throw AIError.response }
          feedback = L(status == .saved ? "ai.connected" : "ai.testOK")
        case .save:
          let config = try input.validated()
          let changingKey = !secret.isEmpty || config.binding != active.binding
          let verifyAccess = changingKey || !active.enabled || keys.needsAccess(config)
          if changingKey { keys.invalidate() }
          try await Task.detached { try vault.save(config, input: secret) }.value
          if changingKey { keys.invalidate() }
          form.didSave(config)
          try Task.checkCancellation()
          if verifyAccess { try await keys.authorizeInSettings(config, vault: vault) }
        }
      } catch {
        guard !Task.isCancelled else { return }
        failed = true
        feedback = AIError.describe(error)
      }
    }
  }
}
