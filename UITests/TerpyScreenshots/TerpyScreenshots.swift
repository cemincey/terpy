import XCTest

/// Captures every key shell screen per theme × appearance in Demo mode (§9.3, §10).
/// Each shot relaunches the app with launch arguments (see `AppModel`), so no taps are needed
/// and a flaky tap can't poison later shots. Attachments are exported by screenshots.yml.
final class TerpyScreenshots: XCTestCase {
    /// Five themes in one run. Dark-only themes (Tagged, Sage, Grandaddy Purp) shoot dark only,
    /// halving their matrix: 7 variants × 10 screens = 70 shots.
    static let variants: [(theme: String, appearance: String)] = [
        ("glassware", "dark"), ("glassware", "light"),
        ("softClay", "light"), ("softClay", "dark"),
        ("tagged", "dark"),
        ("sage", "dark"),
        ("grandaddyPurp", "dark"),
    ]

    static let screens = ["welcome", "themes", "bluetooth", "scan",
                          "home", "heat", "ramp", "lights", "faceoff", "settings"]

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    @MainActor
    func testA_AllThemesAllScreens() {
        for variant in Self.variants {
            for screen in Self.screens {
                shoot(theme: variant.theme, appearance: variant.appearance, screen: screen)
            }
        }
    }

    /// Dynamic Type at the largest accessibility size on data screens.
    @MainActor
    func testB_LargestDynamicType() {
        // Sage added for its serif titles at the largest size.
        let pairs: [(String, String)] = [("glassware", "dark"), ("tagged", "dark"), ("sage", "dark")]
        for (theme, appearance) in pairs {
            for screen in ["home", "settings"] {
                shoot(theme: theme, appearance: appearance, screen: screen,
                      extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"],
                      suffix: "-axxxl")
            }
        }
    }

    @MainActor
    private func shoot(theme: String, appearance: String, screen: String,
                       extra: [String] = [], suffix: String = "") {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-screenshotMode",
                               "-theme", theme, "-appearance", appearance,
                               "-screen", screen] + extra
        app.launch()
        let marker = app.descendants(matching: .any)["screen.\(screen)"]
        if !marker.waitForExistence(timeout: 8) {
            XCTContext.runActivity(named: "marker screen.\(screen) not found; shooting anyway") { _ in }
        }
        // Let glass / material settle after first render.
        Thread.sleep(forTimeInterval: 1.2)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(theme)-\(appearance)-\(screen)\(suffix)"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }
}
