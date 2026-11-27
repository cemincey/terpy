#if WIDGET_PALETTE_TESTS
import Foundation

/// Run on any Swift host against the production palette and activity declarations.
/// The R4 verification harness extracts only these declarations (no SwiftUI / ActivityKit runtime).
@main
enum WidgetPaletteTests {
    static func main() throws {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ name: String) {
            precondition(condition(), name)
            passed += 1
        }
        let oldJSON = Data(#"{"background":1,"text":2,"accent":3,"accent2":4}"#.utf8)
        let old = try JSONDecoder().decode(WidgetPalette.self, from: oldJSON)
        check(old.plateStyle == nil && old.alarm == nil && old.variantID == nil, "old snapshots decode without metadata")
        check(!old.usesPlate, "old themes retain their rendering")
        let legacy = WidgetPalette(background: 1, text: 2, accent: 3, accent2: 4)
        check(legacy == old, "old initializer remains source compatible")
        let legacyKeys = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as! [String: Any]
        check(legacyKeys.count == 4, "nil metadata adds no JSON keys")
        let albedo = WidgetPalette(background: 0xECE6D8, text: 0x1B1E25, accent: 0x1B1E25,
                                   accent2: 0x55575A, plateStyle: true, alarm: 0xB3261E, variantID: "Albedo")
        let decoded = try JSONDecoder().decode(WidgetPalette.self, from: JSONEncoder().encode(albedo))
        check(decoded == albedo && decoded.usesPlate, "exact light palette round trips")
        var other = albedo
        other.variantID = "Citrinitas"
        check(other != albedo && Set([other, albedo]).count == 2, "variant changes invalidate snapshot equality and activity hashing")
        other = albedo
        other.plateStyle = false
        check(!other.usesPlate, "capability, never variant identifier, selects plate rendering")
        let states: [(Double, Int)] = [(-1, 0), (0, 0), (0.09, 0), (0.1, 1), (0.9999, 9), (1, 10), (2, 10), (.nan, 0), (.infinity, 0)]
        for (progress, count) in states {
            check(WidgetPalette.filledCells(progress: progress, count: 10) == count, "segmented meter clamps and never completes early")
        }
        check(WidgetPalette.filledCells(progress: 1, count: 0) == 0, "zero-cell meter is safe")
        check(WidgetPalette.filledCells(progress: 1, count: -10) == 0, "negative-cell meter is safe")
        var heat = TerpyActivityAttributes.ContentState(phase: "active", tempF: 500, targetF: 520, progress: 0.4,
            endsAt: nil, profileName: "Balanced", profileColorHex: 0xFF00FF, batteryPct: 50,
            connected: true, statusText: "Connected", boosts: 0)
        let oldHeat = try JSONDecoder().decode(TerpyActivityAttributes.ContentState.self, from: JSONEncoder().encode(heat))
        check(oldHeat.palette == nil, "older heat activity without palette decodes")
        heat.palette = albedo
        let newHeat = try JSONDecoder().decode(TerpyActivityAttributes.ContentState.self, from: JSONEncoder().encode(heat))
        check(newHeat.palette == albedo, "heat activity preserves exact resolved palette")
        var faceoff = FaceoffActivityAttributes.ContentState(round: 1, bestOf: 3, playerScore: 0, botScore: 0,
            status: "Your turn", botLine: "Ready", lastRipScore: nil)
        let oldFaceoff = try JSONDecoder().decode(FaceoffActivityAttributes.ContentState.self, from: JSONEncoder().encode(faceoff))
        check(oldFaceoff.palette == nil, "older faceoff activity without palette decodes")
        faceoff.palette = albedo
        let newFaceoff = try JSONDecoder().decode(FaceoffActivityAttributes.ContentState.self, from: JSONEncoder().encode(faceoff))
        check(newFaceoff.palette == albedo, "faceoff activity preserves exact resolved palette")
        print("PASS: \(passed) widget palette/activity/meter assertions")
    }
}
#endif
