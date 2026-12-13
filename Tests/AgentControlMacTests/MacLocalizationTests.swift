@testable import AgentControlMacRuntime
import XCTest

final class MacLocalizationTests: XCTestCase {
    func testChineseMenuTextUsesChineseSystemMenuLabels() {
        let text = MacApplicationMenuText(language: .simplifiedChinese)

        XCTAssertEqual(text.commandMenuTitle, "控制")
        XCTAssertEqual(text.openMainWindow, "打开主窗口")
        XCTAssertEqual(text.refresh, "刷新")
        XCTAssertEqual(text.stopGateway, "停止 Mac 本地桥")
    }

    func testEnglishMenuTextUsesEnglishSystemMenuLabels() {
        let text = MacApplicationMenuText(language: .english)

        XCTAssertEqual(text.commandMenuTitle, "Control")
        XCTAssertEqual(text.openMainWindow, "Open Main Window")
        XCTAssertEqual(text.refresh, "Refresh")
        XCTAssertEqual(text.stopGateway, "Stop Mac Bridge")
    }

    func testSystemLanguageUsesChineseOnlyWhenPrimaryLanguageIsChinese() {
        XCTAssertEqual(AppLanguage.system(preferredLanguages: ["zh-Hans-US", "en-US"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.system(preferredLanguages: ["en-US", "zh-Hans-US"]), .english)
        XCTAssertEqual(AppLanguage.system(preferredLanguages: []), .english)
    }

    func testLanguagePreferenceResolvesManualOverrideOrSystem() {
        XCTAssertEqual(AppLanguagePreference.system.resolved(systemLanguage: .simplifiedChinese), .simplifiedChinese)
        XCTAssertEqual(AppLanguagePreference.english.resolved(systemLanguage: .simplifiedChinese), .english)
        XCTAssertEqual(AppLanguagePreference.simplifiedChinese.resolved(systemLanguage: .english), .simplifiedChinese)
    }

    func testAppTextLocalizesCoreNavigationLabels() {
        let english = AppText(language: .english)
        let chinese = AppText(language: .simplifiedChinese)

        XCTAssertEqual(english.sectionTitle(.dashboard), "Dashboard")
        XCTAssertEqual(chinese.sectionTitle(.dashboard), "总览")
        XCTAssertEqual(english.sectionTitle(.localNetwork), "Bridge")
        XCTAssertEqual(chinese.sectionTitle(.localNetwork), "本地桥")
        XCTAssertEqual(english.languagePreferenceName(.system), "System")
        XCTAssertEqual(chinese.languagePreferenceName(.system), "跟随系统")
    }
}
