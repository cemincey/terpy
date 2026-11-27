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
            FaceoffLockScreenView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(WidgetStyle.activityTint)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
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
