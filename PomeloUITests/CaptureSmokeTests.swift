import XCTest

@MainActor
final class CaptureSmokeTests: XCTestCase {
  override func setUp() {
    super.setUp()
    continueAfterFailure = false
  }

  func testSettingsNavigationAndShortcutEntry() throws {
    let root = try makeRoot()
    let app = launch(root: root)
    try require(app.buttons["settings.open"], "Settings entry missing")
    app.buttons["settings.open"].click()
    try require(app.buttons["settings.destinations"], "Settings sidebar missing")
    XCTAssertFalse(app.buttons["settings.replacements"].exists, "Replacement rules are managed inside the dictionary.")
    screenshot(app.windows.firstMatch, "settings-general")
    app.buttons["settings.destinations"].click()
    try require(app.buttons["destinations.obsidian"], "Obsidian settings entry missing")
    let missing = app.staticTexts["destinations.default.status"]
    try require(missing, "The selected unconfigured destination needs a visible status")
    expectStatus("Not configured", in: missing)
    screenshot(app.windows.firstMatch, "settings-destinations-overview")
    app.buttons["destinations.obsidian"].click()
    try require(app.buttons["obsidian.select"], "Destination configuration missing")
    screenshot(app.windows.firstMatch, "settings-destinations")
    XCTAssertFalse(app.buttons["destinations.obsidian.test"].isEnabled)
    app.buttons["destinations.back"].click()
    XCTAssertFalse(app.buttons["destinations.backup"].exists)
    app.buttons["settings.general"].click()
    try require(app.buttons["settings.archive"], "Archive sidebar tab missing")
    app.buttons["settings.archive"].click()
    try require(app.descendants(matching: .any)["archive.empty"], "Archive did not show its empty state")
    app.buttons["settings.voice"].click()
    try require(app.staticTexts["Speech recognition is unavailable in this test session."], "Smoke unexpectedly constructed production voice services")
    app.buttons["settings.general"].click()
    XCTAssertTrue(app.buttons["shortcut.change"].firstMatch.exists)
    app.typeKey("w", modifierFlags: .command)
    XCTAssertTrue(app.buttons["settings.general"].waitForNonExistence(timeout: 5))
    app.buttons["settings.open"].click()
    try require(app.buttons["settings.general"], "Settings did not reopen")
    screenshot(app.windows.firstMatch, "settings-reopened")
  }

  func testDestinationConnectionStatusFollowsLiveVerification() throws {
    let root = try makeRoot()
    let vault = root.appendingPathComponent("Smoke Vault", isDirectory: true)
    let marker = vault.appendingPathComponent(".obsidian", isDirectory: true)
    try FileManager.default.createDirectory(at: marker, withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: ["path": vault.path]).write(
      to: root.appendingPathComponent("obsidian-destination.json"))
    let app = launch(root: root)
    let settings = app.buttons["settings.open"]
    try require(settings, "Settings entry missing")
    settings.click()
    app.buttons["settings.destinations"].click()
    let destination = app.buttons["destinations.obsidian"]
    try require(destination, "Obsidian settings entry missing")
    XCTAssertFalse(app.staticTexts["destinations.default.status"].exists)
    destination.click()
    let verify = app.buttons["destinations.obsidian.test"]
    let status = app.staticTexts["destinations.obsidian.status"]
    try require(status, "Connection status missing")
    expectStatus("Not tested", in: status)
    verify.click()
    expectStatus("Verified", in: status)
    screenshot(app.windows.firstMatch, "settings-destination-verified")

    try FileManager.default.removeItem(at: marker)
    verify.click()
    expectStatus("Test failed", in: status)
    screenshot(app.windows.firstMatch, "settings-destination-test-failed")
    app.buttons["destinations.back"].click()
    try require(destination, "Obsidian summary missing")
    XCTAssertTrue(destination.label.contains("Test failed"))
  }

  func testArchiveShowsOlderCapturesWhenScrolled() throws {
    let root = try makeRoot()
    let captures: [[String: Any]] = (0..<52).map { index in
      let block: [String: Any] = [
        "id": UUID().uuidString, "kind": "body", "checked": false, "ordinal": 1,
        "runs": [["text": "Archive page sample \(index)", "marks": 0]]
      ]
      return [
        "id": UUID().uuidString, "date": index, "generationID": UUID().uuidString,
        "document": ["blocks": [block]], "destination": "obsidian", "status": "sent"
      ]
    }
    try JSONSerialization.data(withJSONObject: captures).write(
      to: root.appendingPathComponent("capture-archive.json"))
    let app = launch(root: root)
    let settings = app.buttons["settings.open"]
    try require(settings, "Settings entry missing")
    settings.click()
    let archive = app.buttons["settings.archive"]
    try require(archive, "Archive sidebar entry missing")
    archive.click()
    let previews = app.descendants(matching: .any).matching(identifier: "archive.preview")
    let newest = previews.matching(NSPredicate(format: "value == %@", "Archive page sample 51")).firstMatch
    let oldest = previews.matching(NSPredicate(format: "value == %@", "Archive page sample 0")).firstMatch
    try require(newest, "The newest migrated capture should be visible")
    XCTAssertFalse(oldest.exists, "History beyond the first page should load on demand")
    let history = app.scrollViews.containing(.any, identifier: "archive.preview").firstMatch
    try require(history, "Archive scroll view missing")
    for _ in 0..<4 {
      history.scroll(byDeltaX: 0, deltaY: -10_000)
      if oldest.exists && oldest.isHittable { break }
    }
    try require(oldest, "Scrolling did not load the next archive page")
    XCTAssertTrue(oldest.isHittable)
    screenshot(app.windows.firstMatch, "settings-archive-older-page")
  }

  func testSettingsLanguageOverrideOnLaunch() throws {
    for (language, general, destinations) in [("zh-Hans", "通用", "目的地"), ("zh-Hant", "通用", "目的地")] {
      let app = launch(root: try makeRoot(), language: language)
      try require(app.buttons["settings.open"], "Localized Settings entry missing")
      app.buttons["settings.open"].click()
      let generalButton = app.buttons["settings.general"]
      try require(generalButton, "Localized sidebar missing")
      XCTAssertTrue(generalButton.label.contains(general))
      screenshot(app.windows.firstMatch, "settings-\(language)-general")
      let destinationsButton = app.buttons["settings.destinations"]
      XCTAssertTrue(destinationsButton.label.contains(destinations))
      destinationsButton.click()
      try require(app.buttons["destinations.obsidian"], "Localized Obsidian settings entry missing")
      app.buttons["destinations.obsidian"].click()
      try require(app.buttons["obsidian.select"], "Localized destination control missing")
      screenshot(app.windows.firstMatch, "settings-\(language)-destinations")
      app.terminate()
    }
  }

  func testCaptureCanTypeHideReopenAndRecoverAfterQuit() throws {
    executionTimeAllowance = 120
    let root = try makeRoot()
    let app = launch(root: root)
    let open = app.buttons["capture.open"]
    let editor = app.textViews["capture.editor"]
    let close = app.buttons["capture.close"]
    let first = "Pomelo QA sample"
    let final = first + " with edits"

    try XCTContext.runActivity(named: "Open from the main window and type without clicking the editor") { _ in
      try require(open, "Main window did not load")
      open.click()
      try require(editor, "Capture editor did not appear")
      app.typeText(first)
      try expectValue(first, in: editor, "Initial input did not reach the editor")
      screenshot(editor, "capture-first-input")
    }

    try XCTContext.runActivity(named: "Close, reopen and keep editing the same draft") { _ in
      try require(close, "Capture close button did not appear")
      close.click()
      XCTAssertTrue(editor.waitForNonExistence(timeout: 5), "Closing did not hide the editor")
      XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("capture-draft.json").path),
                    "Closing did not commit the draft control file in the isolated test directory")
      open.click()
      try require(editor, "Capture editor did not reopen")
      try expectValue(first, in: editor, "Reopening lost the draft")
      app.typeKey(.downArrow, modifierFlags: .command)
      app.typeText(" with edits")
      try expectValue(final, in: editor, "Reopened editor did not accept input")
      close.click()
      XCTAssertTrue(editor.waitForNonExistence(timeout: 5), "Edited draft did not finish saving")
    }

    try XCTContext.runActivity(named: "Quit normally, relaunch and verify the persisted draft") { _ in
      app.typeKey("q", modifierFlags: .command)
      XCTAssertTrue(app.wait(for: .notRunning, timeout: 8), "App did not exit after Command-Q")
      app.launch()
      try require(open, "Main window did not return after relaunch")
      open.click()
      try require(editor, "Capture editor did not reopen after relaunch")
      try expectValue(final, in: editor, "Relaunch did not recover the persisted draft")
      screenshot(editor, "capture-recovered-draft")
    }

    try XCTContext.runActivity(named: "Find the unsent capture in Archive and export its Markdown") { _ in
      close.click()
      XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
      app.buttons["settings.open"].click()
      let archive = app.buttons["settings.archive"]
      try require(archive, "Archive sidebar entry missing")
      archive.click()
      let preview = app.descendants(matching: .any).matching(identifier: "archive.preview").firstMatch
      try require(preview, "Archive did not show the saved capture")
      XCTAssertEqual(preview.value as? String, final)
      screenshot(app.windows.firstMatch, "settings-archive")
      let export = app.buttons["archive.export_all"]
      try require(export, "Archive export action missing")
      export.click()
      let save = app.buttons["OKButton"].firstMatch
      try require(save, "Export did not open a save panel")
      save.click()
      let exported = root.appendingPathComponent("Pomelo-Archive.md")
      let written = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
        FileManager.default.fileExists(atPath: exported.path)
      }, object: nil)
      XCTAssertEqual(XCTWaiter.wait(for: [written], timeout: 5), .completed,
        "Export not found. Directory contains \((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [])")
      XCTAssertTrue(try String(contentsOf: exported, encoding: .utf8).contains(final))

      let filters = app.buttons["archive.filters"]
      let search = app.textFields["archive.search_body"]
      try require(filters, "Archive filter entry missing")
      XCTAssertFalse(search.exists, "Archive filters should start collapsed")
      filters.click()
      try require(search, "Archive search missing from the filter panel")
      try require(app.popUpButtons["archive.destination_filter"], "Destination is missing from the filter panel")
      try require(app.popUpButtons["archive.status_filter"], "Status is missing from the filter panel")
      let from = app.checkBoxes["archive.from_date"]
      let through = app.checkBoxes["archive.to_date"]
      try require(from, "Start date is missing from the filter panel")
      try require(through, "End date is missing from the filter panel")
      from.click()
      through.click()
      let clear = app.buttons["archive.clear_filters"]
      try require(clear, "Active date filter did not expose reset")
      XCTAssertTrue(filters.label.contains("(1)"), "The date range counts as one filter")
      screenshot(app.windows.firstMatch, "settings-archive-filters")
      clear.click()
      XCTAssertTrue(clear.waitForNonExistence(timeout: 5))
      search.click()
      search.typeText("no matching capture")
      let empty = app.descendants(matching: .any)["archive.empty"].firstMatch
      try require(empty, "Search did not show an empty result")
      XCTAssertFalse(export.isEnabled)
      search.click()
      search.typeKey("a", modifierFlags: .command)
      search.typeText("QA sample")
      try require(preview, "Matching archived record did not return")
      filters.click()
      XCTAssertTrue(search.waitForNonExistence(timeout: 5))
      XCTAssertTrue(filters.label.contains("(1)"), "A collapsed filter should still show that it is active")
      XCTAssertTrue(preview.exists)
      app.buttons["archive.selection_mode"].click()
      app.buttons["archive.select_all_results"].click()
      let selected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
        export.isEnabled && export.label.contains("(1)")
      }, object: nil)
      XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed)

      let recordExport = app.buttons["archive.export_single"].firstMatch
      try require(recordExport, "Single record export missing")
      recordExport.click()
      let cancelSave = app.buttons["CancelButton"].firstMatch
      try require(cancelSave, "Single record export did not open a save panel")
      cancelSave.click()
      XCTAssertTrue(cancelSave.waitForNonExistence(timeout: 5))
      XCTAssertTrue(export.label.contains("(1)"), "Canceling should preserve the selected result")
      let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
      XCTAssertEqual(files.filter { $0.hasSuffix(".md") }, ["Pomelo-Archive.md"])
    }
  }

  func testShortcutSettingsCancelSaveAndRestoreAfterConflict() throws {
    let root = try makeRoot()
    let app = launch(root: root)
    let change = app.buttons["shortcut.change"]
    let cancel = app.buttons["shortcut.cancel"]
    let initial = "⌃Q enabled"
    let saved = "⌃⌥J enabled"
    let restored = "⌃⌥J restored"
    let conflict = "Shortcut unavailable. Another app may be using it. Set a new shortcut."

    try require(app.staticTexts[initial], "The default shortcut did not load")
    change.click()
    try require(cancel, "Change did not enter shortcut recording")
    cancel.click()
    try require(app.staticTexts["⌃Q restored"], "Cancel did not restore the default shortcut")

    change.click()
    try require(cancel, "Shortcut recorder did not reopen")
    app.typeKey("j", modifierFlags: [.control, .option])
    try require(app.staticTexts[saved], "Valid shortcut did not become enabled")

    let preferences = root.appendingPathComponent("shortcut-preferences.json")
    let committed = try Data(contentsOf: preferences)
    change.click()
    try require(cancel, "Shortcut recorder did not reopen for conflict")
    app.typeKey("k", modifierFlags: [.control, .option])
    screenshot(app.windows.firstMatch, "shortcut-conflict")
    let status = app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@ AND value CONTAINS %@", conflict, restored)).firstMatch
    try require(status, "Conflict did not explain the failure and restore the previous shortcut")
    XCTAssertEqual(try Data(contentsOf: preferences), committed, "Rejected shortcut overwrote the saved preference")

    app.typeKey("q", modifierFlags: .command)
    XCTAssertTrue(app.wait(for: .notRunning, timeout: 8), "App did not exit after Command-Q")
    app.launch()
    try require(app.staticTexts[saved], "Relaunch did not load the saved shortcut")
  }

  func testInvalidRootShowsErrorAndNeverOffersCapture() throws {
    let root = try makeRoot()
    let app = launch(root: root.appendingPathComponent("missing"))
    let error = app.staticTexts["Smoke requires an existing, writable test directory."]
    try require(error, "Invalid root did not show the isolation error")
    XCTAssertFalse(app.buttons["capture.open"].exists, "Invalid root still exposed the capture workflow")
    screenshot(app.windows.firstMatch, "invalid-isolation-root")
  }

  private func makeRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("PomeloSmoke-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: root) }
    return root
  }

  private func launch(root: URL, language: String = "en") -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["POMELO_SMOKE_ROOT"] = root.path
    app.launchArguments = ["-AppleLanguages", "(en)", "-pomelo.interfaceLanguage", language]
    addTeardownBlock { @MainActor in app.terminate() }
    app.launch()
    app.activate()
    return app
  }

  private func require(
    _ element: XCUIElement, _ message: String, file: StaticString = #filePath, line: UInt = #line
  ) throws {
    try XCTUnwrap(element.waitForExistence(timeout: 5) ? element : nil, message, file: file, line: line)
  }

  private func expectStatus(_ text: String, in element: XCUIElement,
    file: StaticString = #filePath, line: UInt = #line
  ) {
    let readable = NSPredicate(format: "label == %@ OR value == %@", text, text)
    let expectation = XCTNSPredicateExpectation(predicate: readable, object: element)
    XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed,
      "Expected status \(text), observed \(element.label) / \(String(describing: element.value))", file: file, line: line)
  }

  private func expectValue(
    _ text: String, in element: XCUIElement, _ message: String,
    file: StaticString = #filePath, line: UInt = #line
  ) throws {
    let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: element)
    XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed,
                   "\(message). Expected \(text.debugDescription), observed \(String(describing: element.value))",
                   file: file, line: line)
  }

  private func screenshot(_ element: XCUIElement, _ name: String) {
    // Screenshots aid diagnosis. Some desktop sessions deny image creation even
    // when XCTest can still interact with the UI and verify its behavior.
    let options = XCTExpectedFailure.Options()
    options.isStrict = false
    options.issueMatcher = { issue in
      issue.compactDescription.contains("Failed to create screenshot. Image creation failed.")
    }
    XCTExpectFailure("Desktop screenshot unavailable for \(name)", options: options) {
      let attachment = XCTAttachment(screenshot: element.screenshot())
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
    }
  }
}
