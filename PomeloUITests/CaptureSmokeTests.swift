import XCTest

@MainActor
final class CaptureSmokeTests: XCTestCase {
  override func setUp() {
    super.setUp()
    continueAfterFailure = false
  }

  func testCaptureCanTypeHideReopenAndRecoverAfterQuit() throws {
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

  private func launch(root: URL) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["POMELO_SMOKE_ROOT"] = root.path
    app.launchArguments = ["-AppleLanguages", "(en)"]
    addTeardownBlock { @MainActor in app.terminate() }
    app.launch()
    return app
  }

  private func require(
    _ element: XCUIElement, _ message: String, file: StaticString = #filePath, line: UInt = #line
  ) throws {
    try XCTUnwrap(element.waitForExistence(timeout: 5) ? element : nil, message, file: file, line: line)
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
    let attachment = XCTAttachment(screenshot: element.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
