import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// Faceoff round Live Activity (§7.11): round, scores and the bot's line. A round heats the device, so
// it carries Stop too: the same `StopHeatIntent` the Heat activity uses, unchanged (it only stops heat;
// no intent reachable from here starts it).

struct FaceoffLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FaceoffActivityAttributes.self) { context in
            let p = context.state.palette ?? WidgetStyle.palette
            Group {
                if p.usesPlate {
                    PlateFaceoffLockScreenView(attributes: context.attributes, state: context.state,
                                               style: WidgetInstrumentStyle(palette: p))
                } else {
                    FaceoffLockScreenView(attributes: context.attributes, state: context.state)
                }
            }
            .activityBackgroundTint(p.usesPlate ? Color(terpyHex: p.background) : WidgetStyle.activityTint)
            .activitySystemActionForegroundColor(p.usesPlate ? Color(terpyHex: p.text) : .white)
        } dynamicIsland: { context in
            let s = context.state
            let p = s.palette ?? WidgetStyle.palette
            if p.usesPlate { return plateFaceoffIsland(context, palette: p) }
            let bot = Color(terpyHex: context.attributes.botColorHex)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("YOU").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        Text("\(s.playerScore)").font(.title.weight(.heavy)).foregroundStyle(WidgetStyle.ember)
                    }
                    .padding(.leading, Space.xs)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: Space.xs) {
                        Text(context.attributes.botName.uppercased()).font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary).lineLimit(1)
                        Text("\(s.botScore)").font(.title.weight(.heavy)).foregroundStyle(bot)
                    }
                    .padding(.trailing, Space.xs)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: Space.xs) {
                        Text("Round \(s.round) of \(s.bestOf)").font(.headline)
                        Text(s.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: Space.s) {
                        Text("“\(s.botLine)”").font(.caption).italic().lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        FaceoffStopButton()
                    }
                }
            } compactLeading: {
                Text("\(s.playerScore)").font(.caption.weight(.heavy)).foregroundStyle(WidgetStyle.ember)
                    .accessibilityLabel("You \(s.playerScore)")
            } compactTrailing: {
                Text("\(s.botScore)").font(.caption.weight(.heavy)).foregroundStyle(bot)
                    .accessibilityLabel("\(context.attributes.botName) \(s.botScore)")
            } minimal: {
                Text("\(s.playerScore)–\(s.botScore)").font(.caption2.weight(.heavy))
                    .accessibilityLabel("You \(s.playerScore), \(context.attributes.botName) \(s.botScore)")
            }
            .keylineTint(bot)
        }
    }
}

struct FaceoffLockScreenView: View {
    var attributes: FaceoffActivityAttributes
    var state: FaceoffActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text("1v1 · \(attributes.mode)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text("Round \(state.round) of \(state.bestOf)").font(.caption.weight(.semibold))
            }
            HStack(alignment: .firstTextBaseline) {
                Text("You \(state.playerScore)").font(.title2.weight(.heavy)).foregroundStyle(WidgetStyle.ember)
                Text("–").foregroundStyle(.secondary).accessibilityHidden(true)
                Text("\(state.botScore) \(attributes.botName)").font(.title2.weight(.heavy))
                    .foregroundStyle(Color(terpyHex: attributes.botColorHex)).lineLimit(1)
                Spacer(minLength: 0)
                if let rip = state.lastRipScore {
                    Text("Rip \(rip)").font(.subheadline.weight(.bold))
                }
            }
            // Status and the bot's line on the left, Stop on the right: the activity has a fixed height,
            // so Stop shares a row rather than adding one.
            HStack(alignment: .center, spacing: Space.s) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(state.status).font(.subheadline).lineLimit(1)
                    Text("“\(state.botLine)”").font(.caption).italic().foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                FaceoffStopButton()
            }
        }
        .foregroundStyle(.white)
        .padding(Space.m)
    }
}

/// Stop for the round activity. Reuses `StopHeatIntent` as is; label colour chosen for contrast on the fill.
struct FaceoffStopButton: View {
    var body: some View {
        Button(intent: StopHeatIntent()) {
            Label("Stop", systemImage: "stop.fill")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(WidgetStyle.label(onHex: WidgetStyle.lowHex))
                .frame(minHeight: 28)   // space-ok: tap target height
        }
        .buttonStyle(.borderedProminent)
        .tint(WidgetStyle.low)
        .accessibilityLabel("Stop heat")
    }
}

private struct PlateFaceoffLockScreenView: View {
    var attributes: FaceoffActivityAttributes
    var state: FaceoffActivityAttributes.ContentState
    var style: WidgetInstrumentStyle

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text("1v1 · \(attributes.mode)").lineLimit(1)
                Spacer(minLength: 0)
                Text("Round \(state.round) / \(state.bestOf)")
            }
            .font(WidgetInstrumentStyle.mono(.caption)).foregroundStyle(style.secondary)
            HStack(spacing: Space.s) {
                Text("You \(state.playerScore)")
                Text("—").accessibilityHidden(true)
                WidgetPlateSwatch(hex: attributes.botColorHex, style: style)
                Text("\(state.botScore) \(attributes.botName)").lineLimit(1)
            }
            .font(WidgetInstrumentStyle.mono(.headline, weight: .semibold))
            Text(state.status).font(WidgetInstrumentStyle.mono(.caption)).lineLimit(1)
            Text("“\(state.botLine)”").font(WidgetInstrumentStyle.mono(.caption2))
                .foregroundStyle(style.secondary).lineLimit(1)
            // No reliable heating phase is in the faceoff payload. Keep Stop available throughout.
            WidgetPlateStopButton(style: style)
        }
        .foregroundStyle(style.ink)
        .padding(Space.m)
        .overlay { WidgetPlateFrame().stroke(style.ink.opacity(0.48), lineWidth: 1).padding(Space.xs) }
    }
}

@MainActor
private func plateFaceoffIsland(_ context: ActivityViewContext<FaceoffActivityAttributes>, palette: WidgetPalette) -> DynamicIsland {
    let s = context.state
    let style = WidgetInstrumentStyle(palette: palette).island
    return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
            Text("You \(s.playerScore)").font(WidgetInstrumentStyle.mono(.headline, weight: .semibold))
                .foregroundStyle(style.ink)
        }
        DynamicIslandExpandedRegion(.trailing) {
            HStack(spacing: Space.xs) {
                WidgetPlateSwatch(hex: context.attributes.botColorHex, style: style)
                Text("\(context.attributes.botName) \(s.botScore)")
                    .font(WidgetInstrumentStyle.mono(.caption, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(style.ink)
        }
        DynamicIslandExpandedRegion(.center) {
            Text("Round \(s.round) / \(s.bestOf)").font(WidgetInstrumentStyle.mono(.caption))
                .foregroundStyle(style.ink)
        }
        DynamicIslandExpandedRegion(.bottom) {
            VStack(spacing: Space.s) {
                Text(s.status).font(WidgetInstrumentStyle.mono(.caption)).foregroundStyle(style.ink).lineLimit(1)
                WidgetPlateStopButton(style: style)
            }
        }
    } compactLeading: {
        Text("\(s.playerScore)").font(WidgetInstrumentStyle.mono(.caption, weight: .semibold))
            .foregroundStyle(style.ink).accessibilityLabel("You \(s.playerScore)")
    } compactTrailing: {
        Text("\(s.botScore)").font(WidgetInstrumentStyle.mono(.caption, weight: .semibold))
            .foregroundStyle(style.ink).accessibilityLabel("\(context.attributes.botName) \(s.botScore)")
    } minimal: {
        Text("\(s.playerScore)–\(s.botScore)").font(WidgetInstrumentStyle.mono(.caption2, weight: .semibold))
            .foregroundStyle(style.ink)
            .accessibilityLabel("You \(s.playerScore), \(context.attributes.botName) \(s.botScore)")
    }
    .keylineTint(style.ink)
}
