import XCTest

final class AppBundleTests: XCTestCase {
    func testHostedAppHasExpectedIdentityAndDeploymentTarget() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "com.elaineyxu.Pomelo")
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String, "15.0")
    }
}
