import AVFoundation
import Combine
import SwiftUI

// MARK: - Full player

enum PlayerPane { case art, lyrics, queue }

/// Full screen, on ink with a glow taken from the cover. The cover is a record sleeve: while the song plays, the record
/// slides out and spins; pause and it slides back in. Drag down from anywhere outside the lyrics/queue to close.
struct NowPlayingView: View {
    @Environment(Player.self) private var player
    @Binding var isPresented: Bool
    @AppStorage("coverColor") private var coverColor = true
    @State private var pane = PlayerPane.art
    @State private var showSleep = false
    @State private var drag: CGFloat = 0
    @State private var closing = false
    @GestureState private var dragging = false

    private var bg: Color { coverColor ? player.background : Color(white: 0.3) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
                if pane == .art {
                    CoverDeck(art: player.art, playing: player.isPlaying) {
                        Haptic.tap(.medium)
                        player.toggle()
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 14)
                    .frame(maxHeight: .infinity)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    titleBlock
                        .padding(.horizontal, 24)
                        .transition(.opacity)
                } else {
                    compactHeader
                        .padding(.horizontal, 22)
                        .padding(.top, 12)
                        .padding(.bottom, 8)
                        .transition(.opacity)
                }
            }
            .contentShape(.rect)
            .gesture(dismissDrag)

            if pane != .art {
                Group {
                    if pane == .lyrics {
                        LyricsView(lyrics: player.lyrics, loading: player.lyricsLoading)
                            .id(player.lyrics?.key ?? "none")
                    } else {
                        QueueList()
                    }
                }
                .frame(maxHeight: .infinity)
                .transition(.opacity)
            }

            VStack(spacing: 0) {
                WaveScrubber().padding(.top, pane == .art ? 20 : 8)
                transport.padding(.vertical, pane == .art ? 14 : 6)
                VolumeBar()
                dock.padding(.top, 14).padding(.bottom, 6)
            }
            .padding(.horizontal, 24)
            .contentShape(.rect)
            .gesture(dismissDrag)
        }
        .foregroundStyle(Color.paper)
        .environment(\.colorScheme, .dark)
        .background { backdrop }
        .offset(y: drag)
        .onChange(of: dragging) { _, now in
            if !now, !closing { withAnimation(.spring(duration: 0.35)) { drag = 0 } }
        }
        .presentationBackground(.clear)
        .background(StatusBarOwner())
        .modifier(DeleteConfirm(active: true))
        .onAppear { drag = 0; closing = false }
        .onChange(of: player.current) { _, now in
            if now == nil { isPresented = false }
        }
        // A song without lyrics goes back to the cover instead of showing "No Lyrics".
        .onChange(of: player.lyrics == nil && !player.lyricsLoading) { _, none in
            if none, pane == .lyrics, player.current != nil {
                withAnimation(.spring(duration: 0.4, bounce: 0.15)) { pane = .art }
            }
        }
    }

    /// Ink, with the cover's color glowing in from the top left.
    private var backdrop: some View {
        ZStack {
            Color.ink
            Rectangle()
                .fill(RadialGradient(colors: [bg.mix(with: .white, by: 0.05), bg.opacity(0.55), bg.opacity(0)],
                                     center: UnitPoint(x: 0.3, y: 0.12), startRadius: 0, endRadius: 640))
                .animation(.easeInOut(duration: 0.6), value: bg)
        }
        .clipShape(.rect(cornerRadius: drag > 0 ? 40 : 0, style: .continuous))
        .ignoresSafeArea()
    }

    /// Down only. Sliders, buttons and the lists inside keep their own touches.
    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global)
            .updating($dragging) { _, s, _ in s = true }
            .onChanged { v in
                guard !closing else { return }
                if drag > 0 || (v.translation.height > 0 && v.translation.height > abs(v.translation.width)) {
                    drag = max(0, v.translation.height)
                }
            }
            .onEnded { v in
                if drag > 140 || (drag > 20 && v.predictedEndTranslation.height > 450) { close() }
            }
    }

    private func close() {
        closing = true
        withAnimation(.easeOut(duration: 0.25)) { drag = 1100 } completion: {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { isPresented = false }
        }
    }

    private func setPane(_ p: PlayerPane) {
        Haptic.select()
        withAnimation(.spring(duration: 0.4, bounce: 0.15)) { pane = pane == p ? .art : p }
    }

    // MARK: Pieces

    private var topBar: some View {
        HStack(spacing: 0) {
            Button { close() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.paper)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.1), in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(ScaleStyle())
            .accessibilityLabel("Close Player")
            Spacer(minLength: 8)
            VStack(spacing: 3) {
                Text("Now Playing")
                    .font(.mono(11, .bold))
                    .tracking(2.5)
                    .textCase(.uppercase)
                if let s = player.sleepStatus ?? nextUp.map({ "Next · \($0.title)" }) {
                    Text(s)
                        .font(.mono(10, .medium))
                        .tracking(0.8)
                        .textCase(.uppercase)
                        .foregroundStyle(player.sleepActive ? Color.pulse : Color.white.opacity(0.5))
                        .lineLimit(1)
                        .frame(maxWidth: 200)
                        .transition(.opacity)
                }
            }
            .animation(.snappy, value: player.sleepStatus)
            Spacer(minLength: 8)
            if let t = player.current {
                moreMenu(t)
            } else {
                Color.clear.frame(width: 40, height: 40)
            }
        }
    }

    /// What plays after this song, for the peek under NOW PLAYING.
    private var nextUp: Track? {
        if player.repeatMode == .one { return nil }
        return player.upNext.first ?? player.upcoming.first
    }

    /// Only what makes sense for the song that's already playing.
    private func moreMenu(_ t: Track) -> some View {
        Menu {
            Section {
                ShareLink(item: t.url) { Label("Share Song", systemImage: "square.and.arrow.up") }
                Button { showSleep = true } label: {
                    Label("Sleep Timer", systemImage: "moon.zzz")
                    if let s = player.sleepStatus { Text(s) }
                }
            }
            Section { DeleteSongButton(track: t) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color.paper)
                .frame(width: 40, height: 40)
                .background(.white.opacity(0.1), in: .circle)
                .contentShape(.circle)
        }
        .menuOrder(.fixed)
        .tint(.primary)
        .accessibilityLabel("More")
        .confirmationDialog("Sleep Timer", isPresented: $showSleep, titleVisibility: .visible) {
            ForEach([15, 30, 45, 60], id: \.self) { m in
                Button(m == 60 ? "1 Hour" : "\(m) Minutes") { player.setSleepTimer(minutes: m); Haptic.success() }
            }
            Button("End of Song") { player.sleepAtEndOfSong(); Haptic.success() }
            if player.sleepActive {
                Button("Turn Off Timer", role: .destructive) { player.setSleepTimer(minutes: nil); Haptic.tap() }
            }
        } message: {
            Text(player.sleepStatus ?? "The music fades out, then pauses.")
        }
    }

    private var titleBlock: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                MarqueeText(text: player.current?.title ?? "", font: .condensed(30))
                MarqueeText(text: (player.current?.artist ?? "").uppercased(), font: .mono(13, .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 0)
            sideButtons
        }
        .animation(.snappy, value: player.sleepActive)
    }

    /// Small cover next to the title while lyrics or the queue are open. Tap it to go back to the big one.
    private var compactHeader: some View {
        HStack(spacing: 12) {
            Button { setPane(pane) } label: {
                Group {
                    if let art = player.art {
                        Image(uiImage: art).resizable().scaledToFill()
                    } else {
                        ArtPlaceholder(symbolSize: 20)
                    }
                }
                .frame(width: 54, height: 54)
                .clipShape(.rect(cornerRadius: 6))
                .modifier(Hairline(radius: 6))
            }
            .buttonStyle(ScaleStyle())
            .accessibilityLabel("Show Cover")
            VStack(alignment: .leading, spacing: 3) {
                MarqueeText(text: player.current?.title ?? "", font: .condensed(21))
                MarqueeText(text: (player.current?.artist ?? "").uppercased(), font: .mono(11, .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 0)
            sideButtons
        }
        .animation(.snappy, value: player.sleepActive)
    }

    @ViewBuilder private var sideButtons: some View {
        if player.sleepActive {
            Button { showSleep = true } label: {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.pulse)
                    .frame(width: 36, height: 36)
                    .background(Color.pulse.opacity(0.15), in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(ScaleStyle())
            .accessibilityLabel("Sleep Timer")
            .transition(.scale.combined(with: .opacity))
        }
        if let t = player.current {
            let fav = player.isFavorite(t)
            Button {
                if fav { Haptic.tap() } else { Haptic.success() }
                player.toggleFavorite(t)
            } label: {
                Image(systemName: fav ? "star.fill" : "star")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(fav ? Color.pulse : Color.paper.opacity(0.75))
                    .symbolEffect(.bounce, value: fav)
                    .frame(width: 44, height: 44)
                    .background(fav ? Color.pulse.opacity(0.15) : Color.white.opacity(0.08), in: .circle)
                    .contentShape(.circle)
                    .animation(.easeInOut(duration: 0.25), value: fav)
            }
            .buttonStyle(ScaleStyle())
            .accessibilityLabel(fav ? "Unfavorite" : "Favorite")
        }
    }

    /// Shuffle · Previous · the big orange Play · Next · Repeat. A dot under shuffle/repeat when they're on.
    private var transport: some View {
        let big = pane == .art
        return HStack(spacing: 0) {
            modeButton("Shuffle", icon: "shuffle", on: player.shuffle, value: player.shuffle ? "On" : "Off") {
                Haptic.select()
                player.toggleShuffle()
            }
            Button { Haptic.tap(); player.prev() } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: big ? 28 : 24, weight: .bold))
                    .foregroundStyle(Color.paper)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Previous")
            Button { Haptic.tap(.medium); player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: big ? 32 : 25, weight: .black))
                    .foregroundStyle(Color.ink)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: big ? 78 : 62, height: big ? 78 : 62)
                    .background(Color.pulse, in: .circle)
                    .shadow(color: Color.pulse.opacity(0.35), radius: 16, y: 6)
                    .contentShape(.circle)
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            Button { Haptic.tap(); player.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: big ? 28 : 24, weight: .bold))
                    .foregroundStyle(Color.paper)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Next")
            modeButton("Repeat", icon: player.repeatMode.icon, on: player.repeatMode != .off,
                       value: player.repeatMode == .one ? "One" : player.repeatMode == .all ? "All" : "Off") {
                Haptic.select()
                player.cycleRepeat()
            }
        }
        .buttonStyle(ScaleStyle())
    }

    private func modeButton(_ label: String, icon: String, on: Bool, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                Circle().frame(width: 4, height: 4).opacity(on ? 1 : 0)
            }
            .foregroundStyle(on ? Color.pulse : Color.white.opacity(0.5))
            .frame(maxWidth: .infinity, minHeight: 60)
            .contentShape(.rect)
            .animation(.snappy(duration: 0.2), value: on)
        }
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Lyrics · where the sound goes · Queue.
    private var dock: some View {
        let noLyrics = player.lyrics == nil && !player.lyricsLoading && pane != .lyrics
        return HStack(spacing: 8) {
            Button { setPane(.lyrics) } label: {
                DockCell(icon: pane == .lyrics ? "quote.bubble.fill" : "quote.bubble", title: "Lyrics", on: pane == .lyrics)
            }
            .opacity(noLyrics ? 0.35 : 1)
            .disabled(noLyrics)
            .accessibilityLabel("Lyrics")
            .accessibilityAddTraits(pane == .lyrics ? .isSelected : [])
            RouteButton()
            Button { setPane(.queue) } label: {
                DockCell(icon: "list.bullet", title: "Queue", on: pane == .queue)
            }
            .accessibilityLabel("Queue")
            .accessibilityAddTraits(pane == .queue ? .isSelected : [])
        }
        .buttonStyle(ScaleStyle())
    }
}

// MARK: - Sleeve and record

/// The cover as a record sleeve with the record behind it. Playing: the record slides out to the right and spins.
/// Paused: it slides back in. Tap the sleeve to play or pause.
struct CoverDeck: View {
    @Environment(Player.self) private var player
    let art: UIImage?
    let playing: Bool
    let tap: () -> Void
    @State private var scratch: Scratch?
    /// Goes false even when the drag is cancelled, which onEnded doesn't report.
    @GestureState private var touching = false

    /// A scratch in progress: the finger's last angle, how far the record has been turned, and where the song was.
    private struct Scratch { var last: Double; var turned: Double; let from: TimeInterval }
    /// One full turn of the record moves the song this many seconds.
    private static let secondsPerTurn: Double = 8

    var body: some View {
        GeometryReader { g in
            let side = max(min(g.size.width / 1.3, g.size.height), 1)
            let d = side * 0.94
            ZStack(alignment: .leading) {
                VinylRecord(art: art, spinning: playing && scratch == nil, diameter: d,
                            extra: (scratch?.turned ?? 0) * 180 / .pi)
                    .contentShape(.circle)
                    .gesture(scratchGesture(d))
                    .offset(x: (side - d) / 2 + side * (playing ? 0.32 : 0.05))
                    .accessibilityHidden(true)
                sleeve(side)
            }
            .frame(width: side * 1.3, height: side, alignment: .leading)
            .overlay(alignment: .top) {
                if let s = scratch {
                    Text(Self.fmt(target(s)))
                        .font(.mono(13, .bold))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.pulse, in: .capsule)
                        .offset(y: -14)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .position(x: g.size.width / 2, y: g.size.height / 2)
            .animation(.spring(response: 0.6, dampingFraction: 0.78), value: playing)
            .animation(.snappy(duration: 0.2), value: scratch == nil)
        }
        .onChange(of: touching) { _, now in if !now { endScratch() } }
    }

    /// Turn the record with your finger like a DJ: clockwise goes forward, counter-clockwise back.
    private func scratchGesture(_ d: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .updating($touching) { _, s, _ in s = true }
            .onChanged { v in
                let a = atan2(Double(v.location.y - d / 2), Double(v.location.x - d / 2))
                guard var s = scratch else {
                    scratch = Scratch(last: a, turned: 0, from: player.time)
                    Haptic.tap()
                    return
                }
                var da = a - s.last
                if da > .pi { da -= 2 * .pi } else if da < -.pi { da += 2 * .pi }
                let step = Double.pi / 4
                let before = (s.turned / step).rounded(.down)
                s.turned += da
                s.last = a
                // A tick every eighth of a turn, like the grooves catching.
                if (s.turned / step).rounded(.down) != before { Haptic.select() }
                scratch = s
            }
            .onEnded { _ in endScratch() }
    }

    private func target(_ s: Scratch) -> TimeInterval {
        min(max(s.from + s.turned / (2 * .pi) * Self.secondsPerTurn, 0), max(player.duration, 0))
    }

    /// Safe to run twice (onEnded and the cancel check).
    private func endScratch() {
        guard let s = scratch else { return }
        scratch = nil
        player.seek(target(s))
    }

    private static func fmt(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.isFinite ? t : 0))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func sleeve(_ side: CGFloat) -> some View {
        Group {
            if let art {
                Image(uiImage: art).resizable().scaledToFill()
            } else {
                ArtPlaceholder(symbolSize: side * 0.3)
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: 6))
        .modifier(Hairline(radius: 6))
        .shadow(color: .black.opacity(0.55), radius: 22, x: 10, y: 14)
        .contentShape(.rect)
        .onTapGesture(perform: tap)
        .accessibilityElement()
        .accessibilityLabel("Cover")
        .accessibilityHint(playing ? "Pauses the song" : "Plays the song")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { tap() }
    }
}

/// A black record with grooves, a fixed glint, and the cover as its label (ringed in orange). 33⅓ rpm.
/// Only the label turns, and only while playing; the timeline stops when paused or off screen.
struct VinylRecord: View {
    let art: UIImage?
    let spinning: Bool
    let diameter: CGFloat
    /// Extra turn in degrees while you scratch it.
    var extra: Double = 0

    var body: some View {
        let d = diameter
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.15), Color(white: 0.05), Color(white: 0.02)],
                                     center: .center, startRadius: d * 0.2, endRadius: d * 0.5))
            ForEach(0..<8, id: \.self) { i in
                Circle()
                    .strokeBorder(.white.opacity(i.isMultiple(of: 2) ? 0.06 : 0.03), lineWidth: 0.8)
                    .padding(d * (0.04 + CGFloat(i) * 0.04))
            }
            // Light catching the grooves. It stays put while the record turns, like on a real one.
            Circle()
                .fill(AngularGradient(colors: [.clear, .white.opacity(0.12), .clear, .clear, .white.opacity(0.08), .clear, .clear],
                                      center: .center))
                .padding(d * 0.02)
            TimelineView(.animation(paused: !spinning)) { ctx in
                // One turn every 1.8 s.
                let turn = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                label(d * 0.38).rotationEffect(.degrees(turn * 360 + extra))
            }
            Circle().fill(Color.ink).frame(width: d * 0.03, height: d * 0.03)
        }
        .frame(width: d, height: d)
        .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
    }

    private func label(_ s: CGFloat) -> some View {
        Group {
            if let art {
                Image(uiImage: art).resizable().scaledToFill()
            } else {
                ArtPlaceholder(symbolSize: s * 0.3)
            }
        }
        .frame(width: s, height: s)
        .clipShape(.circle)
        .overlay { Circle().strokeBorder(Color.pulse, lineWidth: max(2, s * 0.025)) }
    }
}

// MARK: - Scrubber

/// Song progress as a waveform of thin bars, orange up to where you are. Every song gets its own shape.
/// Touch anywhere to jump there. Redraws twice a second at most, and not at all while paused or dragging.
struct WaveScrubber: View {
    @Environment(Player.self) private var player
    @State private var scrub: Double?
    /// Goes false even when the drag is cancelled (sheet swipe, a call), which onEnded doesn't report.
    @GestureState private var touching = false

    var body: some View {
        // Redraw after a seek even while paused (the timeline is stopped then).
        let _ = player.seekCount
        let seed = player.current?.url.lastPathComponent ?? ""
        TimelineView(.animation(minimumInterval: 0.5, paused: !player.isPlaying || scrub != nil)) { _ in
            let dur = max(player.duration, 0.01)
            let frac = min(max(scrub ?? player.time / dur, 0), 1)
            VStack(spacing: 6) {
                GeometryReader { g in
                    let w = max(g.size.width, 1)
                    WaveBars(seed: seed, progress: frac, active: scrub != nil)
                        .contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 0)
                            .updating($touching) { _, s, _ in s = true }
                            .onChanged { v in
                                if scrub == nil { Haptic.select() }
                                scrub = min(max(v.location.x / w, 0), 1)
                            }
                            .onEnded { _ in finish() })
                }
                .frame(height: 38)
                HStack {
                    Text(fmt(frac * dur))
                    Spacer()
                    Text("-" + fmt(dur - frac * dur))
                }
                .font(.mono(11, .semibold))
                .foregroundStyle(scrub != nil ? Color.pulse : Color.white.opacity(0.5))
            }
        }
        .onChange(of: touching) { _, now in if !now { finish() } }
        // VoiceOver: swipe up/down to move 5%.
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue(Text("\(fmt(player.time)) of \(fmt(player.duration))"))
        .accessibilityAdjustableAction { dir in
            player.seek(player.time + (dir == .increment ? 1 : -1) * max(player.duration, 0.01) * 0.05)
        }
    }

    /// Safe to run twice (onEnded and the cancel check), so the seek happens once.
    private func finish() {
        if let s = scrub { player.seek(s * max(player.duration, 0.01)) }
        scrub = nil
    }

    private func fmt(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.isFinite ? t : 0))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct WaveBars: View {
    let seed: String
    let progress: Double
    let active: Bool

    var body: some View {
        Canvas { ctx, size in
            let barW: CGFloat = 2.6
            let n = max(Int(size.width / 4.6), 2)
            let gap = (size.width - barW) / CGFloat(n - 1)
            let h = WaveShape.heights(seed, n)
            let p = CGFloat(progress) * size.width
            for i in 0..<n {
                let x = CGFloat(i) * gap
                let bh = max(3, size.height * h[i] * (active ? 1 : 0.8))
                let r = CGRect(x: x, y: (size.height - bh) / 2, width: barW, height: bh)
                ctx.fill(Path(roundedRect: r, cornerRadius: barW / 2),
                         with: .color(x + barW / 2 <= p ? Color.pulse : Color.white.opacity(0.22)))
            }
            // The playhead.
            let px = min(max(p, 1), size.width - 1)
            ctx.fill(Path(roundedRect: CGRect(x: px - 1, y: 0, width: 2, height: size.height), cornerRadius: 1),
                     with: .color(Color.paper))
        }
    }
}

/// A made-up but steady waveform for a song: the same file always gets the same shape, softer at the start and end.
enum WaveShape {
    static func heights(_ seed: String, _ n: Int) -> [CGFloat] {
        // FNV-1a: stable between launches (Swift's own hash isn't).
        var s: UInt64 = 1469598103934665603
        for b in seed.utf8 { s = (s ^ UInt64(b)) &* 1099511628211 }
        var raw = [CGFloat](repeating: 0, count: n)
        for i in 0..<n {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            raw[i] = CGFloat((s >> 33) % 1000) / 1000
        }
        return (0..<n).map { i in
            let a = raw[max(i - 1, 0)], b = raw[i], c = raw[min(i + 1, n - 1)]
            let x = CGFloat(i) / CGFloat(max(n - 1, 1))
            let env = min(1, x * 6, (1 - x) * 8)
            return 0.15 + 0.85 * ((a + 2 * b + c) / 4 * 0.75 + 0.25) * (0.35 + 0.65 * env)
        }
    }
}

// MARK: - Dock

/// A square-ish tab in the player's bottom row: icon over a small spaced-out label. Orange when it's open.
struct DockCell: View {
    let icon: String
    let title: String
    let on: Bool

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .frame(height: 20)
            Text(title)
                .font(.mono(9.5, .bold))
                .tracking(1.2)
                .textCase(.uppercase)
                .lineLimit(1)
        }
        .foregroundStyle(on ? Color.pulse : Color.white.opacity(0.65))
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(on ? Color.pulse.opacity(0.15) : Color.white.opacity(0.06), in: .rect(cornerRadius: 14, style: .continuous))
        .contentShape(.rect(cornerRadius: 14))
        .animation(.snappy(duration: 0.2), value: on)
    }
}

/// Where the sound is going (iPhone, AirPods, a Bluetooth speaker…), with the device's name.
struct RouteButton: View {
    @State private var route = AudioRoute.current()
    var body: some View {
        DockCell(icon: route.icon, title: route.name ?? "AirPlay", on: false)
            // The real system picker sits on top, invisible, so a tap opens the AirPlay / Bluetooth list.
            .overlay { RoutePicker() }
            .accessibilityLabel(route.name.map { "Output: \($0)" } ?? "AirPlay")
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)) { _ in
                route = AudioRoute.current()
            }
    }
}

// MARK: - Queue pieces

struct QueueHeader: View {
    let text: String
    var count: Int? = nil
    var body: some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.mono(11, .bold))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(Color.pulse)
            if let count, count > 0 {
                Text("\(count)").font(.mono(11, .bold)).foregroundStyle(.white.opacity(0.4))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct QueueRow: View {
    let track: Track
    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: track.url, size: 44, radius: 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.paper)
                if !track.artist.isEmpty {
                    Text(track.artist)
                        .font(.mono(10.5))
                        .tracking(0.5)
                        .textCase(.uppercase)
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}

// MARK: - Song stats

/// A song's ⋯ → Song Stats: how much you've listened to it, plus file details.
struct SongStatsView: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    let track: Track
    @State private var duration: Double?
    @State private var size: Int?

    var body: some View {
        let s = player.stats
        let key = track.url.lastPathComponent
        let secs = s.songs[key] ?? 0
        let plays = s.songPlays[key] ?? 0
        // Same order as Top Songs: plays first, then time.
        let ranked = s.songs.sorted { (s.songPlays[$0.key] ?? 0, $0.value) > (s.songPlays[$1.key] ?? 0, $1.value) }
        let rank: Int? = secs >= 1 ? ranked.firstIndex(where: { $0.key == key }).map { $0 + 1 } : nil
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 16) {
                        ArtworkView(url: track.url, size: 96, radius: 8)
                            .modifier(Hairline(radius: 8))
                            .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(track.title).font(.condensed(26)).lineLimit(3)
                            if !track.artist.isEmpty {
                                Text(track.artist)
                                    .font(.mono(12))
                                    .tracking(0.6)
                                    .textCase(.uppercase)
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                            if player.isFavorite(track) {
                                Label("Favorite", systemImage: "star.fill")
                                    .font(.mono(11, .bold))
                                    .tracking(1)
                                    .textCase(.uppercase)
                                    .foregroundStyle(Color.pulse)
                                    .padding(.top, 4)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)

                    HStack(spacing: 10) {
                        LibraryStat(icon: "play.fill", value: "\(plays)", label: plays == 1 ? "Play" : "Plays")
                        LibraryStat(icon: "clock.fill", value: secs < 1 ? "None yet" : StatsView.big(secs), label: "Listened")
                        LibraryStat(icon: "trophy.fill", value: rank.map { "#\($0)" } ?? "–",
                                    label: rank != nil ? "of \(ranked.count) songs" : "Rank")
                    }

                    InfoCard("Listening", rows: listeningRows(s, key: key, secs: secs))
                    InfoCard("File", rows: fileRows(key))
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 30)
            }
            .background(Color.ink)
            .navigationTitle("Song Stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { NavCaption("Song Stats") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.ink)
        // Count the song that's playing right now too.
        .onAppear { player.logListening() }
        .task {
            size = try? track.url.resourceValues(forKeys: [.fileSizeKey]).fileSize
            if let t = try? await AVURLAsset(url: track.url).load(.duration), t.seconds.isFinite { duration = t.seconds }
        }
    }

    private func listeningRows(_ s: ListenStats, key: String, secs: Double) -> [(String, String)] {
        var rows: [(String, String)] = []
        if s.seconds > 0, secs >= 1 {
            rows.append(("Share of All Listening", (secs / s.seconds).formatted(.percent.precision(.fractionLength(0...1)))))
        }
        if let d = duration, d > 0, secs >= 1 {
            rows.append(("Full Listens", (secs / d).formatted(.number.precision(.fractionLength(1))) + "×"))
        }
        rows.append(("First Played", s.firstPlayed[key].map { $0.formatted(date: .abbreviated, time: .omitted) }
                     ?? (secs >= 1 ? "Before this update" : "Never")))
        if let last = s.lastPlayed[key] {
            rows.append(("Last Played", last.formatted(.relative(presentation: .named))))
        }
        return rows
    }

    private func fileRows(_ key: String) -> [(String, String)] {
        var rows: [(String, String)] = []
        if track.added != .distantPast {
            rows.append(("Added", track.added.formatted(date: .abbreviated, time: .omitted)))
        }
        if let d = duration { rows.append(("Length", Duration.seconds(d).formatted(.time(pattern: .minuteSecond)))) }
        rows.append(("Format", track.url.pathExtension.uppercased()))
        if let size { rows.append(("Size", Int64(size).formatted(.byteCount(style: .file)))) }
        rows.append(("File Name", key))
        return rows
    }
}

/// Label on the left, value in mono on the right, one card per group.
private struct InfoCard: View {
    let title: String
    let rows: [(String, String)]
    init(_ title: String, rows: [(String, String)]) {
        self.title = title
        self.rows = rows
    }

    var body: some View {
        SettingsGroup(title) {
            SettingsCard {
                ForEach(rows.indices, id: \.self) { i in
                    if i > 0 { CardDivider(inset: 0) }
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(rows[i].0).foregroundStyle(.white.opacity(0.6))
                        Spacer(minLength: 8)
                        Text(rows[i].1)
                            .font(.mono(13.5, .semibold))
                            .foregroundStyle(Color.paper)
                            .multilineTextAlignment(.trailing)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                    .font(.system(size: 15))
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
