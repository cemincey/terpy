import SwiftUI
import TerpyKit

@main
struct TerpyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        VStack(spacing: 12) {
            Text("Terpy")
                .font(.largeTitle.bold())
            Text("TerpyKit v\(TerpyKit.version)")
                .foregroundStyle(.secondary)
            Text("M0 pipeline works.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .padding()
    }
}

#Preview {
    ContentView()
}
