import AVFoundation
import AVKit
import Combine
import MediaPlayer
import SwiftUI
import UIKit.UIGestureRecognizerSubclass
import UniformTypeIdentifiers

/// One place for all haptics, so the Settings switch turns every one of them off.
@MainActor enum Haptic {
    private static var on: Bool { UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true }
    static func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        if on { UIImpactFeedbackGenerator(style: style).impactOccurred() }
    }
    static func select() { if on { UISelectionFeedbackGenerator().selectionChanged() } }
    static func success() { if on { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
    static func warning() { if on { UINotificationFeedbackGenerator().notificationOccurred(.warning) } }
}

/// iOS lets a tap that closes a menu "fall through" to whatever is under it.
/// A watcher on the window sees every touch as it starts (without blocking it) and notes whether
/// a menu was on screen right then. If so, that touch is the one closing the menu and rows ignore it.
@MainActor enum MenuGuard {
    fileprivate static var touchClosesMenu = false

    /// True if the current tap is the one that closed a menu (so it should do nothing).
    static func swallowTap() -> Bool {
        // One tap only: a VoiceOver or keyboard press afterwards (no new touch) must still work.
        defer { touchClosesMenu = false }
        return touchClosesMenu
    }

    /// Menus (⋯, long press, toolbar) show inside a "ContextMenu" container view near the top of the window.
    fileprivate static func menuOnScreen(in w: UIWindow) -> Bool {
        // The toolbar ⋯ menu leaves its container behind (hidden or see-through) after it closes,
        // so only a container that's actually showing something counts.
        func shown(_ v: UIView) -> Bool { !v.isHidden && v.alpha > 0.01 && v.layer.opacity > 0.01 }
        func isMenu(_ v: UIView) -> Bool {
            NSStringFromClass(type(of: v)).contains("ContextMenu") && shown(v) && v.subviews.contains(where: shown)
        }
        for a in w.subviews where shown(a) {
            if isMenu(a) { return true }
            for b in a.subviews where shown(b) {
                if isMenu(b) { return true }
                for c in b.subviews where isMenu(c) { return true }
            }
        }
        return false
    }
}

/// Never recognizes anything and never delays or cancels touches: it only looks at where each one starts.
private final class MenuTouchWatcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
    static func make() -> MenuTouchWatcher {
        let g = MenuTouchWatcher(target: nil, action: nil)
        g.cancelsTouchesInView = false
        g.delaysTouchesBegan = false
        g.delaysTouchesEnded = false
        g.delegate = g
        return g
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let w = view as? UIWindow { MenuGuard.touchClosesMenu = MenuGuard.menuOnScreen(in: w) }
        state = .failed
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Puts the watcher on the app's window once.
struct MenuTouchWatcherInstaller: UIViewRepresentable {
    final class Hook: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let w = window, !(w.gestureRecognizers ?? []).contains(where: { $0 is MenuTouchWatcher }) else { return }
            w.addGestureRecognizer(MenuTouchWatcher.make())
        }
    }
    func makeUIView(context: Context) -> Hook {
        let h = Hook()
        h.isUserInteractionEnabled = false
        return h
    }
    func updateUIView(_ v: Hook, context: Context) {}
}

/// Remembers the last sort so it isn't redone on every redraw (each key typed in search, each sheet opening).
final class SortCache {
    private var source: [Track] = []
    private var mode: SortMode?
    private var result: [Track] = []

    func sorted(_ tracks: [Track], by m: SortMode) -> [Track] {
        if m == mode, tracks == source { return result } // same array storage: instant check
        source = tracks
        mode = m
        switch m {
        case .title:
            result = tracks // the library is already sorted by title
        case .artist:
            result = tracks.sorted {
                let c = $0.artist.localizedStandardCompare($1.artist)
                return c == .orderedSame ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : c == .orderedAscending
            }
        case .recent:
            result = tracks.sorted { $0.added > $1.added }
        }
        return result
    }
}

/// The same actions in the row's ⋯ menu, its long-press menu and the full player's ⋯ menu.
struct TrackActions: View {
    @Environment(Player.self) private var player
    let track: Track

    var body: some View {
        let fav = player.isFavorite(track)
        Section {
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { player.playNext(track); Haptic.success() }
            Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") { player.addToQueue(track); Haptic.success() }
        }
        Section {
            Button(fav ? "Unfavorite" : "Favorite", systemImage: fav ? "star.slash" : "star.fill") {
                player.toggleFavorite(track)
                if fav { Haptic.tap() } else { Haptic.success() }
            }
            Button("Song Stats", systemImage: "chart.bar.xaxis") { player.infoTrack = track }
            ShareLink(item: track.url) { Label("Share Song", systemImage: "square.and.arrow.up") }
        }
        Section { DeleteSongButton(track: track) }
    }
}

/// Menus paint every icon with the tint, so the trash comes pre-colored red to match its red text.
struct DeleteSongButton: View {
    @Environment(Player.self) private var player
    let track: Track
    private static let trash = UIImage(systemName: "trash")?.withTintColor(.systemRed, renderingMode: .alwaysOriginal) ?? UIImage()

    var body: some View {
        Button(role: .destructive) { player.pendingDelete = track } label: {
            Label { Text("Delete from Library") } icon: { Image(uiImage: Self.trash) }
        }
    }
}

/// Every Delete goes through here, because it removes the file for good.
struct DeleteConfirm: ViewModifier {
    @Environment(Player.self) private var player
    let active: Bool

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Delete from Library?",
            isPresented: Binding(get: { active && player.pendingDelete != nil },
                                 set: { if !$0 { player.pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: player.pendingDelete
        ) { t in
            Button("Delete Song", role: .destructive) { player.delete(t); Haptic.warning() }
        } message: { t in
            Text("“\(t.title)” will be removed from this iPhone.")
        }
    }
}

extension EnvironmentValues {
    /// True while the full player covers the list, so list animations can rest.
    @Entry var fullPlayerOpen = false
}

struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// Small cover art that loads lazily and only at the pixel size it's shown at.
struct ArtworkView: View {
    let url: URL?
    let size: CGFloat
    let radius: CGFloat
    @Environment(\.displayScale) private var scale
    @State private var img: UIImage?
    @State private var loadedURL: URL?

    var body: some View {
        let px = size * scale
        // Cached art draws on the very first frame (no flash when rows redraw or get reused).
        // .some(nil) = song has no art, nil = still loading.
        // No URL at all (e.g. an artist whose songs were all deleted) = placeholder, not an endless gray tile.
        let art: UIImage?? = url.map { (u: URL) -> UIImage?? in
            Artwork.cached(u, px: px) ?? (loadedURL == u ? .some(img) : nil)
        } ?? .some(nil)
        ZStack {
            switch art {
            case .some(.some(let i)): Image(uiImage: i).resizable().scaledToFill()
            case .some(.none): ArtPlaceholder(symbolSize: size * 0.4)
            case .none: Color.gray.opacity(0.2)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius))
        .task(id: url) {
            guard let url, Artwork.cached(url, px: px) == nil else { return }
            let loaded = await Artwork.load(url, px: px)
            guard !Task.isCancelled else { return }
            img = loaded
            loadedURL = url
        }
    }
}

/// A line that slides along when it's too long to fit, like Apple Music's player: waits, glides through once with a
/// copy following, waits again. Short text just sits still (no timer at all then).
struct MarqueeText: View {
    let text: String
    let font: Font
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var offset: CGFloat = 0
    private let gap: CGFloat = 40

    private struct Run: Hashable { let text: String; let over: Bool; let width: CGFloat }

    var body: some View {
        let over = boxWidth > 0 && textWidth > boxWidth + 1
        Text(text)
            .font(font)
            .lineLimit(1)
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
            .overlay(alignment: .leading) {
                HStack(spacing: gap) {
                    Text(text)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
                    if over { Text(text).accessibilityHidden(true) }
                }
                .font(font)
                .lineLimit(1)
                .fixedSize()
                .offset(x: offset)
            }
            // Soft edges only while it slides, so the text never looks cut by a hard line.
            .mask {
                LinearGradient(stops: [.init(color: over && offset < 0 ? .clear : .black, location: 0),
                                       .init(color: .black, location: over ? 0.05 : 0),
                                       .init(color: .black, location: over ? 0.92 : 1),
                                       .init(color: over ? .clear : .black, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .task(id: Run(text: text, over: over, width: textWidth)) {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { offset = 0 }
                guard over else { return }
                let dist = textWidth + gap
                let dur = Double(dist / 32)
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2.5))
                    guard !Task.isCancelled else { return }
                    withAnimation(.linear(duration: dur)) { offset = -dist }
                    try? await Task.sleep(for: .seconds(dur))
                    guard !Task.isCancelled else { return }
                    // The copy now sits exactly where the text started: jump back without a visible move.
                    withTransaction(t) { offset = 0 }
                }
            }
    }
}

/// The full player owns the status bar while it's open. Otherwise closing the AirPlay / Bluetooth list
/// hands it to the song list behind for a moment, and the time, Wi-Fi and battery blink off.
struct StatusBarOwner: UIViewControllerRepresentable {
    final class Probe: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            claim()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            claim()
        }

        private func claim() {
            var top: UIViewController = self
            while let p = top.parent { top = p }
            guard top.presentingViewController != nil else { return }
            // The player is always dark, so it's dark for UIKit too: white status bar text (and dark menus/dialogs)
            // even with the phone in Light Mode, where the clock and battery used to be black on the dark player.
            if top.overrideUserInterfaceStyle != .dark { top.overrideUserInterfaceStyle = .dark }
            if !top.modalPresentationCapturesStatusBarAppearance { top.modalPresentationCapturesStatusBarAppearance = true }
            top.setNeedsStatusBarAppearanceUpdate()
        }
    }
    func makeUIViewController(context: Context) -> Probe {
        let p = Probe()
        p.view.backgroundColor = .clear
        p.view.isUserInteractionEnabled = false
        return p
    }
    func updateUIViewController(_ vc: Probe, context: Context) {}
}

/// Where the sound is going (iPhone, AirPods, a Bluetooth speaker…), shown like Apple Music's AirPlay button.
struct AudioRoute: Equatable {
    let icon: String
    let name: String?

    static func current() -> AudioRoute {
        guard let o = AVAudioSession.sharedInstance().currentRoute.outputs.first else { return AudioRoute(icon: "airplay.audio", name: nil) }
        let n = o.portName, l = n.lowercased()
        let icon: String
        switch o.portType {
        case .builtInSpeaker, .builtInReceiver: return AudioRoute(icon: sym("airplay.audio"), name: nil)
        case .headphones: icon = "headphones"
        case .airPlay: icon = "airplay.audio"
        case .carAudio: icon = "car.fill"
        case .HDMI: icon = "tv"
        default:
            icon = l.contains("airpods max") ? "airpods.max" : l.contains("airpods pro") ? "airpods.pro"
                : l.contains("airpods") ? "airpods" : l.contains("beats") ? "beats.headphones" : "hifispeaker.fill"
        }
        return AudioRoute(icon: sym(icon), name: n)
    }

    /// Falls back if a symbol name doesn't exist on this iOS version.
    private static func sym(_ name: String) -> String { UIImage(systemName: name) != nil ? name : "hifispeaker.fill" }
}

struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .clear
        v.activeTintColor = .clear
        v.prioritizesVideoDevices = false
        return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}

/// The queue inside the player: shuffle and repeat on top, then Playing Next and Up Next.
/// Hold a song's ≡ handle and drag it up or down to play it earlier or later. Built by hand (not List's edit mode)
/// so the song you hold gets a soft see-through highlight and only moves up and down, like Apple Music.
struct QueueList: View {
    @Environment(Player.self) private var player
    @State private var drag: QueueDrag?
    @State private var target = 0
    @State private var geo = QueueScroll()
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var autoScroll: Task<Void, Never>?
    /// Goes false even when the drag is cancelled (player closed, a call), which onEnded doesn't report.
    @GestureState private var holding = false
    /// The song changed mid-drag and the drag was dropped: ignore that finger until it lifts.
    @State private var dragCancelled = false
    static let rowHeight: CGFloat = 56

    var body: some View {
        let up = player.upcoming
        ScrollView {
            // A plain VStack (Up Next is capped at 100 rows): a lazy one dropped the held row once auto-scroll carried
            // it off screen, which cancelled the drag halfway and dropped the song in the wrong place.
            VStack(alignment: .leading, spacing: 0) {
                // Shuffle and repeat live in the player's transport row now.
                if !player.upNext.isEmpty {
                    HStack {
                        QueueHeader(text: "Playing Next", count: player.upNext.count)
                        Spacer()
                        Button("Clear") { Haptic.tap(); player.clearQueue() }
                            .font(.mono(11, .bold))
                            .tracking(1.5)
                            .textCase(.uppercase)
                            .foregroundStyle(Color.pulse)
                    }
                    .padding(.leading, 24).padding(.trailing, 20).padding(.top, 8).padding(.bottom, 6)
                    ForEach(Array(player.upNext.enumerated()), id: \.offset) { i, t in
                        row(t, index: i, part: .next, count: player.upNext.count) { player.playFromQueue(t, at: i) }
                    }
                }

                QueueHeader(text: player.shuffle ? "Up Next · Shuffled" : "Up Next")
                    .padding(.leading, 24).padding(.top, player.upNext.isEmpty ? 8 : 18).padding(.bottom, 6)
                ForEach(Array(up.enumerated()), id: \.offset) { i, t in
                    row(t, index: i, part: .upcoming, count: up.count) { player.jump(to: t) }
                }
            }
            .padding(.bottom, 12)
        }
        .scrollPosition($scroll)
        // Rows fade out softly at the top and bottom instead of being sliced off under the header.
        // The top fade only kicks in once scrolled, so it never dims the shuffle/repeat pills.
        .mask {
            LinearGradient(stops: [.init(color: geo.y > 2 ? .clear : .black, location: 0), .init(color: .black, location: 0.05),
                                   .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .onScrollGeometryChange(for: QueueScroll.self) {
            QueueScroll(y: $0.contentOffset.y, view: $0.containerSize.height, content: $0.contentSize.height)
        } action: { _, g in geo = g }
        .scrollDisabled(drag != nil)
        .coordinateSpace(.named("queue"))
        .buttonStyle(RowPressStyle())
        .tint(.white)
        .onChange(of: holding) { _, now in if !now { dragCancelled = false; drop() } }
        // The song changed under your finger: the list moved on, so let go.
        .onChange(of: player.current) {
            autoScroll?.cancel()
            if drag != nil, holding { dragCancelled = true }
            drag = nil
        }
        .onDisappear { autoScroll?.cancel() }
    }

    private func row(_ t: Track, index i: Int, part: QueuePart, count: Int, play: @escaping () -> Void) -> some View {
        let held = drag?.part == part && drag?.from == i
        let y = offset(part, i)
        let song = Button { Haptic.tap(); play() } label: { QueueRow(track: t) }
            .accessibilityActions {
                if i > 0 { Button("Move Up") { commit(part, from: i, to: i - 1, track: t) } }
                if i < count - 1 { Button("Move Down") { commit(part, from: i, to: i + 1, track: t) } }
            }
        return HStack(spacing: 0) {
            if part == .next {
                song.contextMenu {
                    Button("Remove from Queue", systemImage: "minus.circle") {
                        Haptic.tap()
                        player.removeFromQueue(t, at: i)
                    }
                }
            } else {
                song
            }
            Image(systemName: "line.3.horizontal")
                .font(.body)
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 44, height: Self.rowHeight)
                .contentShape(.rect)
                .gesture(handleDrag(part, i, count, t))
                .accessibilityHidden(true)
        }
        .padding(.leading, 24)
        .padding(.trailing, 14)
        .frame(height: Self.rowHeight)
        .background {
            // The lifted song gets a solid card (a see-through one let the rows it passed show through its text),
            // and only the card casts the shadow, not every letter and icon.
            if held {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.raised)
                    .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.pulse.opacity(0.8), lineWidth: 1.5) }
                    .shadow(color: .black.opacity(0.4), radius: 12, y: 5)
                    .padding(.horizontal, 10)
            }
        }
        .offset(y: y)
        // The held song sticks to your finger; the others slide out of its way.
        .animation(held && drag?.dropping != true ? nil : .snappy(duration: 0.22), value: y)
        .zIndex(held ? 1 : 0)
    }

    private func offset(_ part: QueuePart, _ i: Int) -> CGFloat {
        guard let d = drag, d.part == part else { return 0 }
        if i == d.from { return d.moved + geo.y - d.startY }
        if d.from < target, i > d.from, i <= target { return -Self.rowHeight }
        if target < d.from, i >= target, i < d.from { return Self.rowHeight }
        return 0
    }

    private func handleDrag(_ part: QueuePart, _ i: Int, _ count: Int, _ t: Track) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("queue"))
            .updating($holding) { _, s, _ in s = true }
            .onChanged { v in
                if drag == nil {
                    // Don't start a new drag (with the old finger's whole movement) on whatever row is here now.
                    guard !dragCancelled else { return }
                    drag = QueueDrag(part: part, from: i, track: t, startY: geo.y)
                    target = i
                    Haptic.tap()
                    startAutoScroll(count)
                }
                guard var d = drag, d.part == part, d.from == i, !d.dropping else { return }
                d.moved = v.translation.height
                d.finger = v.location.y
                drag = d
                updateTarget(count)
            }
            .onEnded { _ in drop() }
    }

    private func updateTarget(_ count: Int) {
        guard let d = drag, !d.dropping else { return }
        let shift = d.moved + geo.y - d.startY
        let t = min(max(d.from + Int((shift / Self.rowHeight).rounded()), 0), max(count - 1, 0))
        if t != target { target = t; Haptic.select() }
    }

    /// Holding a song near the top or bottom edge scrolls the list, faster the closer you get.
    private func startAutoScroll(_ count: Int) {
        autoScroll?.cancel()
        autoScroll = Task { @MainActor in
            while !Task.isCancelled, let d = drag, !d.dropping {
                let edge: CGFloat = 60
                var step: CGFloat = 0
                if d.finger < edge { step = -(edge - max(d.finger, 0)) / edge * 9 }
                else if d.finger > geo.view - edge { step = (min(d.finger, geo.view) - (geo.view - edge)) / edge * 9 }
                let y = min(max(geo.y + step, 0), max(0, geo.content - geo.view))
                if abs(y - geo.y) > 0.1 {
                    scroll.scrollTo(y: y)
                    geo.y = y
                    updateTarget(count)
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    /// Lands the song in its gap, then makes the move for real (no jump: everything is already in place).
    private func drop() {
        autoScroll?.cancel()
        guard var d = drag, !d.dropping else { return }
        let to = target
        d.dropping = true
        d.moved = CGFloat(to - d.from) * Self.rowHeight - (geo.y - d.startY)
        withAnimation(.snappy(duration: 0.22)) { drag = d }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(240))
            guard drag?.dropping == true else { return }
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                if to != d.from { commit(d.part, from: d.from, to: to, track: d.track) }
                drag = nil
            }
        }
    }

    private func commit(_ part: QueuePart, from: Int, to: Int, track t: Track) {
        let list = part == .next ? player.upNext : player.upcoming
        // The queue moved on since this row was drawn: never move a different song.
        guard list.indices.contains(from), list[from] == t else { return }
        // The list can get shorter during the drop animation: never move past its end.
        let dest = min(to > from ? to + 1 : to, list.count)
        if part == .next { player.moveQueue(IndexSet(integer: from), dest) } else { player.moveUpcoming(IndexSet(integer: from), dest) }
    }
}

enum QueuePart { case next, upcoming }

struct QueueDrag {
    let part: QueuePart
    let from: Int
    /// The song being moved, checked again before the move is made.
    let track: Track
    /// Scroll position when the drag began: the list can scroll under your finger while you hold.
    let startY: CGFloat
    var moved: CGFloat = 0
    /// Finger height inside the visible list, for scrolling at the edges.
    var finger: CGFloat = 0
    var dropping = false
}

struct QueueScroll: Equatable {
    var y: CGFloat = 0
    var view: CGFloat = 0
    var content: CGFloat = 0
}

/// Thin bar that grows while you drag it. Absolute: jumps to where you touch.
/// Relative: moves from where it was by how far you drag, so you can grab it anywhere.
struct SliderBar: View {
    let value: Double
    var relative = false
    var label = ""
    /// Animate changes that don't come from your finger (volume buttons).
    var glide = false
    let onChange: (Double) -> Void
    var onEnd: (Double) -> Void = { _ in }
    @State private var start: Double?
    @State private var live: Double?
    /// Goes false even when the drag is cancelled (sheet swipe, a call), which onEnded doesn't report.
    @GestureState private var touching = false

    var body: some View {
        GeometryReader { g in
            let w = max(g.size.width, 1)
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.22))
                // Fill and track always get thinner together when you let go (the fill used to snap thin first).
                // Only the fill's length may glide, for volume button presses.
                // Lights up in the accent while your finger is on it.
                Rectangle().fill(live == nil ? Color.paper.opacity(0.75) : Color.pulse)
                    .mask(alignment: .leading) {
                        Rectangle()
                            .frame(width: w * min(max(live ?? value, 0), 1), height: 40)
                            .animation(glide && live == nil ? .easeOut(duration: 0.3) : nil, value: value)
                    }
            }
            // Thin like Apple Music's, fattens while you drag.
            .frame(height: live == nil ? 6 : 11)
            .clipShape(.capsule)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .updating($touching) { _, s, _ in s = true }
                .onChanged { v in
                    let s = start ?? (relative ? value : v.startLocation.x / w)
                    start = s
                    let n = min(max(s + v.translation.width / w, 0), 1)
                    live = n
                    onChange(n)
                }
                .onEnded { _ in finish() })
        }
        .frame(height: 28)
        .onChange(of: touching) { _, now in if !now { finish() } }
        .animation(.spring(duration: 0.25), value: live == nil)
        // VoiceOver: swipe up/down to move it 5%.
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { dir in
            let n = min(max(value + (dir == .increment ? 0.05 : -0.05), 0), 1)
            onChange(n)
            onEnd(n)
        }
    }

    /// Safe to run twice (onEnded and the cancel check), so onEnd fires once.
    private func finish() {
        if let live { onEnd(live) }
        start = nil
        live = nil
    }
}

/// Our own bar drives the real system volume through a hidden MPVolumeView,
/// which also keeps the volume pop-up from covering the player.
/// Smooth like Apple Music: while you drag, the system's own (slightly late) volume reports are ignored so the
/// bar never jumps back under your finger, and button presses make the bar glide instead of snap.
struct VolumeBar: View {
    @State private var volume: Double?
    @State private var dragging = false
    /// Bumped by every drag, so an older drag's delayed "stop ignoring" can't cut into a newer one.
    @State private var dragGen = 0
    @State private var host = VolumeHost()

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill")
            SliderBar(value: volume ?? Double(AVAudioSession.sharedInstance().outputVolume), relative: true, label: "Volume", glide: true) { v in
                // A tick when you hit silent or full, like the system slider.
                let old = volume ?? 0.5
                if (v <= 0 && old > 0) || (v >= 1 && old < 1) { Haptic.select() }
                dragging = true
                dragGen &+= 1
                volume = v
                host.set(Float(v))
            } onEnd: { v in
                volume = v
                host.set(Float(v))
                dragGen &+= 1
                let gen = dragGen
                // Late reports from the drag can still arrive for a moment: keep ignoring them briefly.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    if gen == dragGen { dragging = false }
                }
            }
            Image(systemName: "speaker.wave.3.fill")
        }
        .font(.caption)
        .foregroundStyle(.white.opacity(0.55))
        .background {
            HiddenVolumeView(host: host)
                .frame(width: 1, height: 1)
                .clipped()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        // Volume changes may arrive on a background thread: hop to main explicitly (a main-only closure would trap).
        .onReceive(AVAudioSession.sharedInstance().publisher(for: \.outputVolume)) { @Sendable v in
            Task { @MainActor in if !dragging { volume = Double(v) } }
        }
    }
}

final class VolumeHost {
    weak var view: MPVolumeView?
    func set(_ v: Float) {
        (view?.subviews.first { $0 is UISlider } as? UISlider)?.value = v
    }
}

struct HiddenVolumeView: UIViewRepresentable {
    let host: VolumeHost
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        v.alpha = 0.0001 // effectively invisible, but still counts as on screen
        v.clipsToBounds = true
        v.isUserInteractionEnabled = false
        host.view = v
        return v
    }
    func updateUIView(_ v: MPVolumeView, context: Context) {}
}

struct ScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

/// The exported stats file.
struct StatsDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
