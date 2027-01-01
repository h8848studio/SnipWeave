import AppKit

private func testKeyDraft() {
  var form = AIConfiguration()
  form.enabled = true
  var key = AIKeyDraft()
  key.edit("dummy", for: form)
  form.model = "test"
  form.base += "/chat/completions/"
  precondition(!key.needsConfirmation(for: try! form.validated()))
  form.base = "https://"
  expectAIError(.address) { try form.validated() }
  form.base = "https://api.deepseek.com/v1"
  let target = try! form.validated()
  precondition(key.value == "dummy" && key.needsConfirmation(for: target))
  // Cancel, change the URL, and ensure a stale confirmation can't approve the new address.
  form.base += "/other"
  precondition(!key.approve(target, current: form))
  precondition(key.needsConfirmation(for: try! form.validated()))
  form.base = target.base + "/"
  precondition(key.approve(target, current: form))
  precondition(!key.needsConfirmation(for: target) && key.value == "dummy")
  form.provider = .claude
  precondition(key.needsConfirmation(for: try! form.validated()))
  key.edit("", for: form)
  precondition(key.value.isEmpty && !key.needsConfirmation(for: target))
  form.base = ""
  key.edit("replacement", for: form)
  precondition(key.needsConfirmation(for: target))
  print("PASS AI key draft: key first, URL edits, changed protocol, stale approval, clear")
}

private func testSavedKeyDisplay() {
  for provider in AIProvider.allCases {
    let stored = AIConfiguration(enabled: true, provider: provider, base: provider.base, model: "test")
    var form = AISettingsForm(AIProfiles(stored))
    precondition(form.keyMask.isEmpty)
    form.keyPresence[provider] = true
    precondition(form.keyMask == "••••••••" && form.typedKey.value.isEmpty && form.status == .saved)
    form.draft.model = "new"
    form.draft.base += provider.route
    precondition(form.keyMask == "••••••••" && form.status == .edited)
    form.draft.base = "https://other.invalid/v1"
    precondition(form.keyMask.isEmpty && form.status == .missingKey)
    form.draft.base = "https://"
    precondition(form.keyMask.isEmpty)
    form.draft.base = "http://localhost:8080"
    precondition(form.keyMask.isEmpty)
    form.draft = stored
    form.select(provider == .openAI ? .claude : .openAI)
    precondition(form.keyMask.isEmpty && form.typedKey.value.isEmpty)
    form.select(provider)
    form.typedKey.edit("fixture-replacement", for: stored)
    precondition(form.status == .edited && form.keyMask.isEmpty)
    form.typedKey.edit("", for: stored)
    precondition(form.status == .saved && form.keyMask == "••••••••")
    form.keyPresence[provider] = false
    precondition(form.keyMask.isEmpty && form.status == .missingKey)
  }
  print("PASS AI saved mask: both providers, endpoint scope, blank draft, replace, revert and removal")
}

private func testProfileSwitching() {
  let first = AIConfiguration(enabled: true, base: "https://api.deepseek.com/v1", model: "deepseek-flash", target: .japanese)
  var ui = AISettingsForm(AIProfiles(first))
  ui.keyPresence = [.openAI: true, .claude: false]
  precondition(ui.status == .saved)
  let legacy = try! JSONEncoder().encode(first)
  precondition(!String(decoding: legacy, as: UTF8.self).contains("preferAI"))
  precondition(!(try! JSONDecoder().decode(AIConfiguration.self, from: legacy)).aiFirst)
  ui.edit(\.aiFirst, value: true, for: .openAI)
  precondition(ui.status == .edited && !ui.profiles.active.aiFirst)
  ui.select(.claude)
  precondition(!ui.draft.aiFirst)
  ui.select(.openAI)
  precondition(ui.draft.aiFirst)
  ui.edit(\.aiFirst, value: false, for: .openAI)
  precondition(ui.status == .saved)
  ui.select(.claude)
  precondition(ui.draft.base == AIProvider.claude.base && ui.draft.model.isEmpty && ui.status == .missingKey)
  precondition(ui.profiles.active == first)
  ui.select(.openAI)
  precondition(ui.draft == first && ui.status == .saved)
  ui.typedKey.edit("dummy-open", for: ui.draft)
  ui.draft.base = "https://different.invalid/v1"
  ui.draft.model = "unsaved"
  let edited = ui.draft
  ui.select(.claude)
  precondition(ui.typedKey.value.isEmpty && ui.status == .missingKey)
  ui.draft.model = "claude-test"
  ui.draft.target = .german
  ui.typedKey.edit("dummy-claude", for: ui.draft)
  let second = ui.draft
  ui.select(.openAI)
  ui.edit(\.target, value: .french, for: .claude)
  ui.edit(\.model, value: "late-model", for: .claude)
  precondition(ui.draft == edited && ui.profiles.active == first)
  ui.select(.claude)
  precondition(ui.draft.target == .french && ui.draft.model == "late-model")
  ui.edit(\.model, value: second.model, for: .claude)
  ui.edit(\.target, value: second.target, for: .claude)
  print("PASS AI settings: delayed language and model edits stay with originating provider")
  for _ in 0..<5 {
    ui.select(.openAI)
    precondition(ui.draft == edited && ui.typedKey.value == "dummy-open")
    precondition(ui.typedKey.needsConfirmation(for: edited))
    ui.select(.claude)
    precondition(ui.draft == second && ui.typedKey.value == "dummy-claude")
    precondition(!ui.typedKey.needsConfirmation(for: second) && ui.profiles.active == first)
  }
  ui.didSave(second)
  precondition(ui.status == .saved && ui.profiles.active == second)
  ui.select(.openAI)
  precondition(ui.draft == edited && ui.typedKey.value == "dummy-open")
  ui.discardKeys()
  ui.select(.claude)
  precondition(ui.typedKey.value.isEmpty)
  ui.select(.openAI)
  precondition(ui.typedKey.value.isEmpty)
  var reopened = AISettingsForm(ui.profiles)
  reopened.keyPresence = [.openAI:true, .claude:true]
  reopened.select(.openAI)
  precondition(reopened.draft == first && reopened.status == .edited)
  precondition(reopened.profiles.active == second)
  reopened.didSave(first)
  precondition(reopened.profiles.active == first && reopened.status == .saved)
  print("PASS AI settings: switch round trips, draft isolation, address approval, one active provider")
}

private func testFormatSettings() {
  let stored = AIConfiguration(enabled: true, base: "https://api.deepseek.com/v1", model: "deepseek-flash")
  let archive = try! JSONEncoder().encode(AIProfiles(stored))
  let profiles = try! JSONDecoder().decode(AIProfiles.self, from: archive)
  var form = AISettingsForm(profiles)
  form.keyPresence = [.openAI: true, .claude: false]
  precondition(AIProvider.allCases == [.openAI, .claude])
  precondition(form.draft == stored && form.status == .saved && form.canSubmit && !form.keyMask.isEmpty)
  form.select(.claude)
  precondition(form.draft.base == AIProvider.claude.base && form.keyMask.isEmpty && !form.canSubmit)
  form.draft.base = ""
  form.draft.model = "vision"
  precondition(!form.canSubmit)
  form.draft.base = "http://localhost:8080/v1"
  precondition(form.canSubmit)
  form.draft.base = "https://example.invalid/v1"
  precondition(!form.canSubmit)
  form.typedKey.edit("test-claude", for: form.draft)
  precondition(form.canSubmit)
  form.select(.openAI)
  precondition(form.draft == stored && form.typedKey.value.isEmpty && !form.keyMask.isEmpty)
  for base in [AIProvider.openAI.base, "https://api.deepseek.com.example.invalid/v1"] {
    form.draft.base = base
    precondition(form.replacesSavedService && !form.canSubmit && form.status == .missingKey && form.keyMask.isEmpty)
    precondition(String(format: L("ai.replaceNote"), form.saved.serviceName).contains("api.deepseek.com"))
  }
  form.draft.base = stored.endpoint + "/"
  precondition(!form.replacesSavedService && form.canSubmit && form.status == .saved)
  form.draft.model = " "
  precondition(!form.canSubmit)
  form.select(.claude)
  precondition(form.typedKey.value == "test-claude" && form.profiles.active == stored)
  form.discardKeys()
  precondition(!form.canSubmit && form.typedKey.value.isEmpty)
  print("PASS two API formats: Build 50 profile, draft isolation, address binding, required fields and replacement notice")
}

func testAIConfiguration() {
  testFormatSettings()
  testKeyDraft()
  testSavedKeyDisplay()
  testProfileSwitching()
  let stored = AIConfiguration(enabled: true, base: "https://stub.invalid/v1", model: "stub")
  var edit = stored
  func status(_ input: String = "", _ hasKey: Bool = true) -> AIConfiguration.FormStatus {
    edit.formStatus(saved: stored, hasSavedKey: hasKey, input: input)
  }
  precondition(status() == .saved && status("dummy") == .edited)
  edit.base += "/"
  precondition(status() == .saved && status("", false) == .missingKey)
  edit.model = "new-model"
  precondition(status() == .edited)
  edit.model = stored.model
  precondition(status() == .saved)
  edit.base = "https://another.invalid/v1"
  precondition(status() == .missingKey && status("dummy") == .edited)
  edit.base = "http://localhost:8000/v1"
  precondition(status("", false) == .edited)
  edit.enabled = false
  precondition(status() == .off)
  let empty = AIConfiguration()
  precondition(!empty.canClear(saved: empty, hasSavedKey: false, input: ""))
  precondition(empty.canClear(saved: stored, hasSavedKey: false, input: ""))
  precondition(empty.canClear(saved: empty, hasSavedKey: true, input: ""))
  precondition(empty.canClear(saved: empty, hasSavedKey: false, input: "dummy"))
  print("PASS AI form: unchanged save, edits, revert, keyless, disabled, reset eligibility")
}
