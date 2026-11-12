import ActivityKit
import SwiftUI
import WidgetKit

// Faceoff round Live Activity (§7.11): round, scores and the bot's line.

struct FaceoffLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FaceoffActivityAttributes.self) { context in
            FaceoffLockScreenView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(Color(terpyHex: 0x141018).opacity(0.82))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            let bot = Color(terpyHex: context.attributes.botColorHex)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("YOU").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        Text("\(s.playerScore)").font(.title.weight(.heavy)).foregroundStyle(WidgetStyle.ember)
                    }
                    .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(context.attributes.botName.uppercased()).font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary).lineLimit(1)
                        Text("\(s.botScore)").font(.title.weight(.heavy)).foregroundStyle(bot)
                    }
                    .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text("Round \(s.round) of \(s.bestOf)").font(.headline)
                        Text(s.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("“\(s.botLine)”").font(.caption).italic().lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .center)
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
        VStack(alignment: .leading, spacing: 8) {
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
            Text(state.status).font(.subheadline)
            Text("“\(state.botLine)”").font(.caption).italic().foregroundStyle(.secondary).lineLimit(2)
        }
        .foregroundStyle(.white)
        .padding(14)
    }
}
