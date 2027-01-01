import AppKit

extension AIOverlayFixture {
  func networkFallback() async throws {
    for failure: Error in [AIError.timeout, AIError.server, URLError(.notConnectedToInternet)] {
      var attempts = 0
      let backup = prepare { _,_,_ in attempts += 1; throw failure }
      let controls = backup.ai!
      press(controls, 1)
      await controls.job?.value
      precondition(attempts == 1 && controls.operation == nil && controls.methods.selectedSegment == 0)
      precondition(backup.copyButton.isEnabled && backup.output.string == localFixture && !backup.title.isHidden)
      try snapshot("recovered", view: backup.title.superview!)
      press(controls, 2)
      await controls.job?.value
      precondition(controls.operation == .translate && !backup.copyButton.isEnabled && attempts == 2)
      backup.dismiss()
    }
    print("PASS manual OCR recovery: transient failures restore local text once, no substitute for translation")
    var lateCalls = 0
    let lateLocal = ResultOverlay(host: host, canvas: canvas, image: page, qr: false) { _,_,_ in
      lateCalls += 1
      throw URLError(.networkConnectionLost)
    }
    lateLocal.job?.cancel()
    let lateControls = lateLocal.ai!
    press(lateControls, 1)
    await lateControls.job?.value
    precondition(lateControls.operation == nil && !lateLocal.copyButton.isEnabled)
    lateLocal.show(localFixture, qr: false)
    precondition(lateLocal.copyButton.isEnabled && lateLocal.output.string == localFixture && lateCalls == 1)
    lateLocal.dismiss()
    print("PASS late local result after manual OCR network failure, one attempt")
  }

  func retryAndCache() async throws {
    var calls = 0
    let switching = prepare { _, op, _ in
      calls += 1
      if calls == 1 { throw AIError.auth }
      return op == .ocr ? "OCR" : "Translation"
    }
    let modes = switching.ai!
    press(modes, 1)
    await modes.job?.value
    precondition(!switching.copyButton.isEnabled && switching.output.string == AIError.auth.message)
    precondition(!switching.title.isHidden && switching.title.stringValue == L("ai.ocrFailed"))
    try snapshot("error")
    press(modes, 0)
    precondition(switching.output.string == localFixture && switching.title.isHidden)
    for i in [1, 2, 1, 2] {
      press(modes, i)
      await modes.job?.value
      precondition(switching.output.string == (i == 1 ? "OCR" : "Translation"))
    }
    precondition(calls == 3)
    switching.dismiss()
  }

  func cancellation() async throws {
    for dismiss in [false, true] {
      var resume: CheckedContinuation<String, Never>?
      let late = prepare { _,_,_ in
        await withCheckedContinuation { resume = $0 }
      }
      press(late.ai!, 2)
      guard let task = late.ai!.job else { preconditionFailure("request not scheduled") }
      let deadline = ProcessInfo.processInfo.systemUptime + 5
      while resume == nil && ProcessInfo.processInfo.systemUptime < deadline { await Task.yield() }
      guard let started = resume else { preconditionFailure("request never started") }
      if dismiss { late.dismiss() } else { late.cancelOperation(nil) }
      precondition(task.isCancelled)
      started.resume(returning: "late")
      await task.value
      precondition(late.ai?.job == nil && late.output.string != "late")
      if !dismiss { precondition(late.output.string == localFixture); late.dismiss() }
    }
  }

  func deniedAccess() async throws {
    var deniedReads = 0
    let deniedPanel = prepare { _,_,_ in deniedReads += 1; throw AIError.accessRequired }
    press(deniedPanel.ai!, 2)
    await deniedPanel.ai?.job?.value
    precondition(deniedPanel.output.string == AIError.accessRequired.message && !deniedPanel.copyButton.isEnabled)
    press(deniedPanel.ai!, 0)
    precondition(deniedReads == 1 && deniedPanel.copyButton.isEnabled && deniedPanel.output.string == localFixture)
    deniedPanel.dismiss()
    print("PASS Keychain refusal: no automatic retry, local result retained and copy enabled")
  }

  func staleConfiguration() async throws {
    var cfg = configuration
    let stale = prepare { _,_,_ in fatalError("Must not send to changed destination") }
    var other = cfg
    other.base = "https://other.invalid/v1"
    try other.persist()
    press(stale.ai!, 1)
    precondition(stale.ai?.job == nil && stale.output.string == AIError.disabled.message)
    cfg.enabled = false
    try cfg.persist()
    press(stale.ai!, 2)
    precondition(stale.ai?.job == nil && !stale.copyButton.isEnabled)
    stale.dismiss()
  }
}
