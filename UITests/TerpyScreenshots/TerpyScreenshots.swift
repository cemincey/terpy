import XCTest

/// R4's one capture run: Alchemy in Citrinitas and Albedo, palette/CRT witnesses, largest text,
/// and five legacy Home captures. No test starts heat; Demo is frozen by the launch harness.
final class TerpyScreenshots: XCTestCase {
    static let screens = ["welcome", "themes", "bluetooth", "scan", "claim", "firstDab",
                          "home", "heat", "ramp", "lights", "faceoff", "settings"]
    override func setUp() { super.setUp(); continueAfterFailure = true }

    @MainActor func testA_AlchemySurfaces() {
        for appearance in ["dark", "light"] {
            for screen in Self.screens { shoot(theme: "alchemy", appearance: appearance, screen: screen) }
        }
    }

    @MainActor func testB_LargestDynamicType() {
        for appearance in ["dark", "light"] {
            for screen in ["home", "settings", "ramp"] {
                shoot(theme: "alchemy", appearance: appearance, screen: screen,
                      extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], suffix: "-axxxl")
            }
        }
    }

    @MainActor func testC_AllPaletteContrast() {
        for palette in ["Citrinitas", "Nigredo", "Albedo", "Rubedo", "Azoth", "Mercurius", "Viriditas", "Vitriol", "Saturnus"] {
            shoot(theme: "alchemy", appearance: palette == "Albedo" ? "light" : "dark", screen: "contrast",
                  extra: ["-variant", palette], suffix: "-" + palette)
        }
    }

    @MainActor func testD_LegacyHomes() {
        for theme in ["glassware", "softClay", "tagged", "sage", "grandaddyPurp"] {
            shoot(theme: theme, appearance: "dark", screen: "home")
        }
    }

    /// V1: primitives preview (layout-system contract) captured once for baseline comparison.
    @MainActor func testG_Primitives() {
        shoot(theme: "signal", appearance: "dark", screen: "primitives")
        shoot(theme: "glassware", appearance: "light", screen: "primitives", suffix: "-light")
    }

    /// V2: Dab is two states now. Capture Prep (idle) and Live (frozen cycle) explicitly, plus Prep
    /// at the largest text size so the one-screenful claim can be judged from images.
    @MainActor func testH_DabStates() {
        shoot(theme: "signal", appearance: "dark", screen: "home",
              extra: ["-dab", "prep"], suffix: "-prep")
        shoot(theme: "signal", appearance: "dark", screen: "home",
              extra: ["-dab", "prep", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"],
              suffix: "-prep-axxxl")
        shoot(theme: "signal", appearance: "dark", screen: "home",
              extra: ["-dab", "live"], suffix: "-live")
    }

    /// Profiles tab root (Heat segment; `-screen studio`) in the slice's required themes, plus one
    /// legacy theme and largest text. `ramp` / `lights` captures show the other two segments.
    @MainActor func testJ_Studio() {
        for theme in ["signal", "foundry", "alchemy"] {
            shoot(theme: theme, appearance: "dark", screen: "studio")
        }
        shoot(theme: "vellum", appearance: "light", screen: "studio")
        shoot(theme: "glassware", appearance: "dark", screen: "studio")
        shoot(theme: "signal", appearance: "dark", screen: "studio",
              extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"],
              suffix: "-axxxl")
    }

    /// Stats tab root (Care / Compare / Race the ghost entries, coach, history), plus largest text.
    @MainActor func testK_Stats() {
        for theme in ["signal", "alchemy"] {
            shoot(theme: theme, appearance: "dark", screen: "stats")
        }
        shoot(theme: "vellum", appearance: "light", screen: "stats")
        shoot(theme: "signal", appearance: "dark", screen: "stats",
              extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"],
              suffix: "-axxxl")
    }

    /// R9: the three new themes on the surfaces that carry their signature. Vellum is the only one
    /// with a light variant, so it is captured both ways.
    @MainActor func testF_NewThemes() {
        for theme in ["signal", "foundry"] {
            for screen in ["home", "settings", "ramp", "lights"] {
                shoot(theme: theme, appearance: "dark", screen: screen)
            }
        }
        for screen in ["home", "settings", "ramp", "lights"] {
            shoot(theme: "vellum", appearance: "light", screen: screen)
        }
        shoot(theme: "vellum", appearance: "dark", screen: "home")
    }

    /// Regression for the Albedo preference override found during R4 review. No cycle controls tapped.
    @MainActor func testE_AlbedoDoesNotLockAppearance() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-screenshotMode", "-theme", "alchemy", "-appearance", "light", "-variant", "Albedo", "-screen", "settings"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["screen.settings"].waitForExistence(timeout: 8))
        let dark = app.buttons["Dark"]
        for _ in 0..<12 {
            if dark.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(dark.isHittable, "Appearance Dark is reachable")
        if dark.isHittable {
            dark.tap()
            XCTAssertTrue(dark.isSelected)
            let active = app.staticTexts["themeVariant.current"]
            XCTAssertEqual(active.label, "Active palette: Citrinitas")
            let system = app.buttons["System"]
            if system.isHittable { system.tap(); XCTAssertTrue(system.isSelected) }
        }
        app.terminate()
    }

    @MainActor private func shoot(theme: String, appearance: String, screen: String,
                                  extra: [String] = [], suffix: String = "") {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-screenshotMode", "-theme", theme, "-appearance", appearance, "-screen", screen] + extra
        app.launch()
        let marker = app.descendants(matching: .any)["screen.\(screen)"]
        XCTAssertTrue(marker.waitForExistence(timeout: 8), "Missing screen.\(screen)")
        Thread.sleep(forTimeInterval: 1.2)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(theme)-\(appearance)-\(screen)\(suffix)"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }
}
