import XCTest
import AppKit
@testable import Pomelo

final class AppBundleTests: XCTestCase {
    @MainActor
    func testBrandResourcesDecodeAndAppIconIsDeclared() throws {
        let logo = try XCTUnwrap(Bundle.main.url(forResource: "logo", withExtension: "svg"))
        XCTAssertNotNil(NSImage(contentsOf: logo))
        let icon = try XCTUnwrap(Bundle.main.url(forResource: "Pomelo", withExtension: "icns"))
        XCTAssertNotNil(NSImage(contentsOf: icon))
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String, "Pomelo.icns")
    }

    func testSettingsChineseLocalizationAndProviderGuidance() throws {
        for language in ["zh-Hans", "zh-Hant"] {
            let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"))
            let bundle = try XCTUnwrap(Bundle(path: path))
            XCTAssertEqual(L10n.text("settings.general", bundle: bundle), "通用")
            let guidance = L10n.text("voice.configure", bundle: bundle)
            XCTAssertFalse(guidance.contains("火山"))
            XCTAssertFalse(guidance.contains("Volcengine"))
            for key in ["settings.destinations", "settings.voice", "settings.dictionary",
                        "voice.manage_replacements", "settings.archive", "archive.description", "archive.status_sent", "archive.export_all", "settings.verify_help", "settings.restart_language"] {
                XCTAssertNotEqual(L10n.text(key, bundle: bundle), key)
            }
        }
    }

    func testHostedAppHasExpectedIdentityAndDeploymentTarget() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "com.elaineyxu.Pomelo")
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String, "15.0")
    }
}
