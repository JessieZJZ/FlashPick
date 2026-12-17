import XCTest
@testable import FlashPick

final class UpdatePolicyTests: XCTestCase {

    func testVersionsCompareNumberByNumber() {
        XCTAssertEqual(AppVersion.compare("1.0", "1.0.0"), 0)
        XCTAssertGreaterThan(AppVersion.compare("1.2.10", "1.2.9"), 0)
        XCTAssertLessThan(AppVersion.compare("1.9", "1.10"), 0)
        XCTAssertGreaterThan(AppVersion.compare("2.0.0-beta", "1.9.9"), 0)
        XCTAssertEqual(AppVersion.compare(" 1.2.0 ", "1.2.0-rc1"), 0)
    }

    func testBlankAndZeroVersionsAreNotSet() {
        XCTAssertFalse(AppVersion.isSet(""))
        XCTAssertFalse(AppVersion.isSet("0"))
        XCTAssertFalse(AppVersion.isSet("0.0.0"))
        XCTAssertTrue(AppVersion.isSet("0.1"))
    }

    func testNothingConfiguredMeansNoPrompt() {
        XCTAssertNil(UpdatePolicy.evaluate(currentVersion: "1.0.0", config: UpdateConfig()))
    }

    func testBelowMinimumIsForcedAndNamesLatest() {
        let prompt = UpdatePolicy.evaluate(
            currentVersion: "1.0.0",
            config: UpdateConfig(minVersion: "1.1", latestVersion: "1.3", storeURL: "https://apps.apple.com/app/id1")
        )
        XCTAssertEqual(prompt, UpdatePrompt(forced: true, targetVersion: "1.3", storeURL: "https://apps.apple.com/app/id1"))
    }

    func testForcedShowsEvenWithoutStoreURL() {
        let prompt = UpdatePolicy.evaluate(currentVersion: "1.0.0", config: UpdateConfig(minVersion: "1.1"))
        XCTAssertEqual(prompt, UpdatePrompt(forced: true, targetVersion: "1.1", storeURL: ""))
    }

    func testAtMinimumButBelowLatestIsOptional() {
        let prompt = UpdatePolicy.evaluate(
            currentVersion: "1.1.0",
            config: UpdateConfig(minVersion: "1.1", latestVersion: "1.2", storeURL: "https://apps.apple.com/app/id1")
        )
        XCTAssertEqual(prompt, UpdatePrompt(forced: false, targetVersion: "1.2", storeURL: "https://apps.apple.com/app/id1"))
    }

    func testOptionalNeedsStoreURL() {
        XCTAssertNil(UpdatePolicy.evaluate(currentVersion: "1.0.0", config: UpdateConfig(latestVersion: "1.2")))
    }

    func testUpToDateMeansNoPrompt() {
        let config = UpdateConfig(minVersion: "1.0", latestVersion: "1.2", storeURL: "https://apps.apple.com/app/id1")
        XCTAssertNil(UpdatePolicy.evaluate(currentVersion: "1.2", config: config))
        XCTAssertNil(UpdatePolicy.evaluate(currentVersion: "1.3", config: config))
    }

    private let json = """
    {
      "zh": { "force_title": "必须更新到 {version}", "update_button": "马上更新" },
      "en": { "force_title": "Please update to {version}" }
    }
    """

    func testChineseDevicesGetZhTextsWithFallbacks() {
        let texts = UpdateTexts.resolve(json: json, deviceLanguage: "zh-Hans-CN", version: "1.3", current: "1.0")
        XCTAssertEqual(texts.forceTitle, "必须更新到 1.3")
        XCTAssertEqual(texts.updateButton, "马上更新")
        XCTAssertEqual(texts.laterButton, "稍后再说")
        XCTAssertEqual(texts.forceMessage, "当前版本 1.0 已停止支持，请更新到 1.3 后继续使用。")
    }

    func testOtherLanguagesGetEnglish() {
        let texts = UpdateTexts.resolve(json: json, deviceLanguage: "fr-FR", version: "1.3", current: "1.0")
        XCTAssertEqual(texts.forceTitle, "Please update to 1.3")
        XCTAssertEqual(texts.updateButton, "Update now")
    }

    func testBrokenJSONFallsBackToBuiltInTexts() {
        let texts = UpdateTexts.resolve(json: "{not json", deviceLanguage: "zh", version: "2.0", current: "1.0")
        XCTAssertEqual(texts.optionalTitle, "发现新版本 2.0")
        XCTAssertEqual(UpdateTexts.resolve(json: "", deviceLanguage: "en", version: "2.0", current: "1.0").laterButton, "Not now")
    }
}
