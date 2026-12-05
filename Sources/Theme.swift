import SwiftUI

// MARK: - Pulse's look
//
// Dark "studio" style: warm off-black ink, cream text, one loud signal-orange accent.
// Tall compressed type for headings, monospaced labels, square-ish covers, and a vinyl record in the player.

extension Color {
    /// The one accent: signal orange.
    static let pulse = Color(red: 1, green: 0.36, blue: 0.12)
    /// The app's background.
    static let ink = Color(red: 0.047, green: 0.047, blue: 0.055)
    /// Cards and panels on the ink.
    static let panel = Color(red: 0.094, green: 0.094, blue: 0.105)
    /// A step up from panels: the mini player, a lifted queue row.
    static let raised = Color(red: 0.135, green: 0.135, blue: 0.15)
    /// Warm cream for text.
    static let paper = Color(red: 0.96, green: 0.94, blue: 0.9)
}

extension Font {
    /// Tall, tight, black: big headings.
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .black).width(.compressed) }
    /// Narrow and heavy: song titles in the player.
    static func condensed(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy).width(.condensed) }
    /// Small labels, numbers and times.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

@main
struct MusicPlayerApp: App {
    @State private var player = Player()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(player)
                .tint(.pulse)
                .foregroundStyle(Color.paper)
                // Pulse is always dark: it's made for listening, often at night.
                .preferredColorScheme(.dark)
        }
    }
}

/// The small spaced-out title in a sheet's bar.
struct NavCaption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.mono(13, .bold))
            .tracking(2.5)
            .textCase(.uppercase)
            .foregroundStyle(Color.paper)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A song without a cover: dark tile with an orange waveform.
struct ArtPlaceholder: View {
    var symbolSize: CGFloat
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.17), Color(white: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "waveform")
                .font(.system(size: symbolSize, weight: .bold))
                .foregroundStyle(Color.pulse)
        }
    }
}

/// The dot after the PULSE wordmark: orange and sending out rings while music plays, gray when it doesn't.
struct LiveDot: View {
    @Environment(Player.self) private var player
    @Environment(\.fullPlayerOpen) private var covered

    var body: some View {
        let on = player.isPlaying
        Circle()
            .fill(on ? Color.pulse : Color.white.opacity(0.25))
            .frame(width: 8, height: 8)
            .background { if on && !covered { Ring() } }
            .animation(.snappy, value: on)
            .accessibilityHidden(true)
    }

    private struct Ring: View {
        @State private var out = false
        var body: some View {
            Circle()
                .stroke(Color.pulse, lineWidth: 1.5)
                .scaleEffect(out ? 2.8 : 1)
                .opacity(out ? 0 : 0.9)
                .onAppear { withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { out = true } }
        }
    }
}

/// A thin hairline around cards.
struct Hairline: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(.white.opacity(0.07), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

extension View {
    /// A panel-colored card with a hairline edge.
    func card(_ radius: CGFloat = 18, fill: Color = .panel) -> some View {
        background(fill, in: .rect(cornerRadius: radius, style: .continuous)).modifier(Hairline(radius: radius))
    }
}

extension SortMode {
    /// Chip labels in the library.
    var short: String {
        switch self {
        case .title: "A–Z"
        case .artist: "Artist"
        case .recent: "New"
        }
    }
}
