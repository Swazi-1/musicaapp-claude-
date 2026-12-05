import SwiftUI
import UniformTypeIdentifiers

/// Reads as little player state as possible, so playing/pausing doesn't redraw the whole app.
/// One library screen: the PULSE bar pinned on top, a big SONGS heading, search and chips, then the songs,
/// with the "deck" (mini player) docked at the bottom.
struct RootView: View {
    @Environment(Player.self) private var player
    @Environment(\.scenePhase) private var phase
    @State private var showNow = false

    var body: some View {
        let playing = player.current != nil
        LibraryView()
            .environment(\.fullPlayerOpen, showNow)
            // A real bar (not an overlay): songs fade out behind it.
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if playing {
                    MiniPlayer()
                        .contentShape(.rect(cornerRadius: 20))
                        .onTapGesture { if !MenuGuard.swallowTap() { showNow = true } }
                        // Swipe left/right to skip, swipe up to open the player.
                        .gesture(DragGesture(minimumDistance: 20).onEnded { v in
                            let dx = v.translation.width, dy = v.translation.height
                            if dy < -40, abs(dy) > abs(dx) {
                                Haptic.tap()
                                showNow = true
                            } else if abs(dx) > 60, abs(dx) > abs(dy) {
                                Haptic.tap()
                                if dx < 0 { player.next() } else { player.prev(restart: false) }
                            }
                        })
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .scrollEdgeEffectStyle(playing ? .hard : .soft, for: .bottom)
            .animation(.snappy, value: playing)
            .background(MenuTouchWatcherInstaller())
            // Full screen: the player's glow runs up under the notch.
            .fullScreenCover(isPresented: $showNow) { NowPlayingView(isPresented: $showNow) }
            .modifier(DeleteConfirm(active: !showNow))
            // Files an import had to skip, so nothing disappears without a word.
            .alert("Not Everything Was Added", isPresented: Binding(get: { player.importNotice != nil },
                                                                   set: { if !$0 { player.importNotice = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(player.importNotice ?? "")
            }
            // "Open with" from Files, AirDrop or the share sheet.
            .onOpenURL { url in Task { await player.importFiles([url]) } }
            .onChange(of: phase) { _, p in
                // Pick up songs that arrived while away (an "Open with" that was still copying).
                if p == .active { Task { await player.reload() } }
                if p == .background { player.saveState() }
            }
    }
}

// MARK: - Library

enum EmptyKind { case library, favorites, search }

struct LibraryView: View {
    @Environment(Player.self) private var player
    @AppStorage("sort") private var sort = SortMode.title
    @AppStorage("favoritesOnly") private var favoritesOnly = false
    @State private var importing = false
    @State private var showSettings = false
    @State private var query = ""

    @State private var sortCache = SortCache()

    private var songs: [Track] {
        // Sorted once per library/sort change; filtering afterwards keeps the order, so typing in search stays fast.
        var list = sortCache.sorted(player.tracks, by: sort)
        if favoritesOnly { list = list.filter { player.isFavorite($0) } }
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            // localizedStandardContains ignores case and accents, like the system search.
            list = list.filter { $0.title.localizedStandardContains(q) || $0.artist.localizedStandardContains(q) }
        }
        return list
    }

    private var emptyKind: EmptyKind {
        if player.tracks.isEmpty { return .library }
        return query.trimmingCharacters(in: .whitespaces).isEmpty ? .favorites : .search
    }

    var body: some View {
        let list = songs
        List {
            LibraryHeader(count: list.count, query: $query, sort: $sort, favoritesOnly: $favoritesOnly)
                .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 16, trailing: 20))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

            // Play / Shuffle play exactly the songs shown (favorites only, search, sort).
            if !list.isEmpty {
                HStack(spacing: 10) {
                    // The tap that closes a song's ⋯ menu must not start playback (same guard as the rows).
                    Button {
                        if !MenuGuard.swallowTap() { Haptic.tap(.medium); player.playAll(list, shuffled: false) }
                    } label: { BigButton(title: "Play", icon: "play.fill", filled: true) }
                    Button {
                        if !MenuGuard.swallowTap() { Haptic.tap(.medium); player.playAll(list, shuffled: true) }
                    } label: { BigButton(title: "Shuffle", icon: "shuffle", filled: false) }
                }
                .buttonStyle(RowPressStyle())
                .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 18, trailing: 20))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            // Mixes and Recently Played, only on the plain library view.
            if query.isEmpty, !favoritesOnly, !player.tracks.isEmpty {
                DiscoverShelf()
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 22, trailing: 0))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            ForEach(list) { t in
                TrackRow(track: t, list: list)
                    .listRowInsets(EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 8))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .contextMenu { TrackActions(track: t) }
                    .tint(.primary) // white menu icons
                    // Swipe right = Play Next. A full swipe triggers it straight away.
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                            player.playNext(t)
                            Haptic.success()
                        }
                        .tint(.pulse)
                    }
                    .swipeActions(edge: .trailing) {
                        Button("Delete", systemImage: "trash") { player.pendingDelete = t }
                            .tint(.red)
                    }
            }

            // Inside the list (not an overlay) so it moves with pull-to-refresh.
            if list.isEmpty {
                EmptyState(kind: emptyKind, query: query) { importing = true }
                    .padding(.top, 40)
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.ink)
        .scrollDismissesKeyboard(.immediately)
        .refreshable {
            // A refresh that ends instantly makes the list jump while your finger is still pulling.
            // Keep the spinner up for a moment, like Apple's apps do.
            let start = ContinuousClock.now
            await player.reload()
            try? await Task.sleep(until: start + .seconds(1), clock: .continuous)
        }
        .safeAreaBar(edge: .top, spacing: 0) {
            LibraryTopBar(add: { importing = true }, settings: { showSettings = true })
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: Player.exts.compactMap { UTType(filenameExtension: $0) }, allowsMultipleSelection: true) { r in
            if case .success(let urls) = r { Task { await player.importFiles(urls) } }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(item: Binding(get: { player.infoTrack }, set: { player.infoTrack = $0 })) { SongStatsView(track: $0) }
        .onChange(of: favoritesOnly) { Haptic.select() }
        .onChange(of: sort) { Haptic.select() }
    }
}

/// Pinned on top: the PULSE wordmark with its live dot, Settings and the orange +.
private struct LibraryTopBar: View {
    let add: () -> Void
    let settings: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Text("PULSE")
                    .font(.display(30))
                    .tracking(1.5)
                    .foregroundStyle(Color.paper)
                LiveDot().offset(y: 1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Pulse")
            .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: settings) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.paper)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.09), in: .circle)
                    .contentShape(.circle)
            }
            .accessibilityLabel("Settings")
            Button(action: add) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.ink)
                    .frame(width: 40, height: 40)
                    .background(Color.pulse, in: .rect(cornerRadius: 12, style: .continuous))
                    .contentShape(.rect(cornerRadius: 12))
            }
            .accessibilityLabel("Add Songs")
        }
        .buttonStyle(ScaleStyle())
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}

/// The big heading with the song count, the search field and the filter/sort chips.
private struct LibraryHeader: View {
    let count: Int
    @Binding var query: String
    @Binding var sort: SortMode
    @Binding var favoritesOnly: Bool
    @FocusState private var searching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Your Library")
                    .font(.mono(11, .bold))
                    .tracking(2.5)
                    .textCase(.uppercase)
                    .foregroundStyle(.white.opacity(0.45))
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(favoritesOnly ? "FAVORITES" : "SONGS")
                        .font(.display(68))
                        .foregroundStyle(Color.paper)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.opacity)
                    Text("\(count)")
                        .font(.mono(15, .bold))
                        .foregroundStyle(Color.pulse)
                        .contentTransition(.numericText())
                        .accessibilityLabel(count == 1 ? "1 song" : "\(count) songs")
                }
                .animation(.snappy, value: favoritesOnly)
                .animation(.snappy, value: count)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            searchField

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Chip(title: "Favorites", icon: favoritesOnly ? "star.fill" : "star", on: favoritesOnly) {
                        favoritesOnly.toggle()
                    }
                    .accessibilityLabel("Favorites Only")
                    Rectangle()
                        .fill(.white.opacity(0.14))
                        .frame(width: 1, height: 20)
                        .padding(.horizontal, 2)
                    ForEach(SortMode.allCases) { m in
                        Chip(title: m.short, icon: nil, on: sort == m) { sort = m }
                            .accessibilityLabel("Sort by \(m.rawValue)")
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(searching ? Color.pulse : .white.opacity(0.45))
            TextField("Search", text: $query, prompt: Text("Search songs, artists").foregroundStyle(.white.opacity(0.35)))
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.paper)
                .focused($searching)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.4))
                        .frame(width: 30, height: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Search")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 46)
        .background(Color.panel, in: .rect(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(searching ? Color.pulse : Color.white.opacity(0.07), lineWidth: searching ? 1.5 : 1)
        }
        .animation(.snappy(duration: 0.2), value: searching)
    }
}

/// A filter/sort pill: orange when it's on.
private struct Chip: View {
    let title: String
    let icon: String?
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .bold)) }
                Text(title).font(.mono(11.5, .bold)).tracking(1).textCase(.uppercase)
            }
            .foregroundStyle(on ? Color.ink : Color.paper.opacity(0.8))
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(on ? Color.pulse : Color.white.opacity(0.07), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(ScaleStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
        .animation(.snappy(duration: 0.2), value: on)
    }
}

/// Play / Shuffle: a solid orange block and an outlined one.
struct BigButton: View {
    let title: String
    let icon: String
    let filled: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 14, weight: .black))
            Text(title).font(.mono(13, .bold)).tracking(1.5).textCase(.uppercase)
        }
        .foregroundStyle(filled ? Color.ink : Color.paper)
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(filled ? Color.pulse : Color.panel, in: .rect(cornerRadius: 14, style: .continuous))
        .overlay {
            if !filled { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 1) }
        }
        .contentShape(.rect(cornerRadius: 14))
    }
}

private struct EmptyState: View {
    let kind: EmptyKind
    let query: String
    let add: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Color.pulse)
                .accessibilityHidden(true)
            Text(title)
                .font(.display(42))
                .foregroundStyle(Color.paper)
            Text(message)
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
            if kind == .library {
                Button(action: add) { BigButton(title: "Add Songs", icon: "plus", filled: true) }
                    .buttonStyle(RowPressStyle())
                    .padding(.top, 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var icon: String {
        switch kind {
        case .library: "waveform"
        case .favorites: "star"
        case .search: "magnifyingglass"
        }
    }

    private var title: String {
        switch kind {
        case .library: "NO MUSIC YET"
        case .favorites: "NO FAVORITES YET"
        case .search: "NO RESULTS"
        }
    }

    private var message: String {
        switch kind {
        case .library: "Tap + to add songs from Files, or AirDrop them and pick “Open with”."
        case .favorites: "Tap the star in the player, or a song's ⋯ menu, to add it here."
        case .search: "Nothing matches “\(query.trimmingCharacters(in: .whitespaces))”."
        }
    }
}

// MARK: - Discover

/// One-tap mixes built from your own listening, then the songs you played last.
/// Reads the stats itself, so only this row redraws when they change.
private struct DiscoverShelf: View {
    @Environment(Player.self) private var player

    private struct Mix: Identifiable {
        let id: String
        let title: String
        let icon: String
        let songs: [Track]
    }

    var body: some View {
        let s = player.stats
        let all = player.tracks
        let key = { (t: Track) in t.url.lastPathComponent }
        let onRepeat = all.filter { (s.songPlays[key($0)] ?? 0) > 0 }
            .sorted { (s.songPlays[key($0)] ?? 0) > (s.songPlays[key($1)] ?? 0) }.prefix(25)
        let monthAgo = Date.now.addingTimeInterval(-30 * 86400)
        let fresh = all.filter { $0.added > monthAgo }.sorted { $0.added > $1.added }
        let deep = all.filter { (s.songPlays[key($0)] ?? 0) <= 1 }
        let favs = all.filter { player.isFavorite($0) }
        let mixes = [Mix(id: "repeat", title: "On Repeat", icon: "flame.fill", songs: Array(onRepeat)),
                     Mix(id: "fresh", title: "Fresh Adds", icon: "sparkles", songs: fresh),
                     Mix(id: "deep", title: "Deep Cuts", icon: "binoculars.fill", songs: deep),
                     Mix(id: "favs", title: "Starred", icon: "star.fill", songs: favs)]
            .filter { $0.songs.count >= 2 }
        let recent = all.filter { s.lastPlayed[key($0)] != nil }
            .sorted { (s.lastPlayed[key($0)] ?? .distantPast) > (s.lastPlayed[key($1)] ?? .distantPast) }
            .prefix(12)

        VStack(alignment: .leading, spacing: 22) {
            if !mixes.isEmpty {
                shelf("Mixes for You") {
                    ForEach(Array(mixes.enumerated()), id: \.element.id) { i, m in
                        Button {
                            if !MenuGuard.swallowTap() { Haptic.tap(.medium); player.playAll(m.songs, shuffled: true) }
                        } label: { MixCard(title: m.title, icon: m.icon, songs: m.songs, hot: i == 0) }
                        .buttonStyle(CardPressStyle())
                        .accessibilityLabel("Shuffle \(m.title), \(m.songs.count) songs")
                    }
                }
            }
            if !recent.isEmpty {
                let list = Array(recent)
                shelf("Recently Played") {
                    ForEach(list) { t in
                        Button {
                            if !MenuGuard.swallowTap() { player.play(t, in: list) }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ArtworkView(url: t.url, size: 104, radius: 6).modifier(Hairline(radius: 6))
                                Text(t.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.paper)
                                    .lineLimit(1)
                                    .frame(width: 104, alignment: .leading)
                            }
                        }
                        .buttonStyle(CardPressStyle())
                        .contextMenu { TrackActions(track: t) }
                    }
                }
            }
        }
    }

    private func shelf<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Rectangle().fill(Color.pulse).frame(width: 14, height: 2)
                Text(title).font(.mono(12, .bold)).tracking(2.2).textCase(.uppercase)
                    .foregroundStyle(Color.paper.opacity(0.85))
            }
            .padding(.horizontal, 22)
            .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) { content() }
                    .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// A mix: up to four covers as a collage, the name in big letters, and how many songs.
private struct MixCard: View {
    let title: String
    let icon: String
    let songs: [Track]
    /// The first card is solid orange.
    let hot: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 3) {
                ForEach(Array(songs.prefix(4).enumerated()), id: \.offset) { _, t in
                    ArtworkView(url: t.url, size: 30, radius: 4)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: icon).font(.system(size: 14, weight: .bold))
            Text(title.uppercased())
                .font(.display(26))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Text("\(songs.count) songs").font(.mono(10, .bold)).textCase(.uppercase).opacity(0.7)
        }
        .foregroundStyle(hot ? Color.ink : Color.paper)
        .padding(12)
        .frame(width: 150, height: 176, alignment: .leading)
        .card(16, fill: hot ? .pulse : .panel)
    }
}

// MARK: - Rows

/// Reads its own player state: only the playing row redraws on play/pause.
struct TrackRow: View {
    @Environment(Player.self) private var player
    let track: Track
    /// The list this row sits in: it's what plays after this song.
    var list: [Track]? = nil

    var body: some View {
        let now = player.current == track
        let fav = player.isFavorite(track)
        HStack(spacing: 0) {
            Button { if !MenuGuard.swallowTap() { player.play(track, in: list) } } label: {
                HStack(spacing: 14) {
                    ArtworkView(url: track.url, size: 52, radius: 6)
                        .overlay { if now { PlayingBadge() } }
                        .modifier(Hairline(radius: 6))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(track.title)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(now ? Color.pulse : Color.paper)
                            if fav {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Color.pulse)
                                    .accessibilityLabel("Favorite")
                            }
                        }
                        if !track.artist.isEmpty {
                            Text(track.artist)
                                .font(.mono(11))
                                .tracking(0.6)
                                .textCase(.uppercase)
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(RowPressStyle())
            .accessibilityValue(Text(now ? "Now Playing" : ""))
            Menu {
                TrackActions(track: track)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 40, height: 44)
                    .contentShape(.rect)
            }
            .menuOrder(.fixed)
            .tint(.primary)
        }
        // A small orange tick beside the song that's playing.
        .background(alignment: .leading) {
            if now {
                Capsule().fill(Color.pulse).frame(width: 3, height: 26).offset(x: -11)
            }
        }
    }
}

struct PlayingBadge: View {
    @Environment(Player.self) private var player
    @Environment(\.fullPlayerOpen) private var covered

    var body: some View {
        ZStack {
            Color.black.opacity(0.58)
            // Bars follow the song's actual loudness, ~12 times a second, only while playing and visible.
            TimelineView(.animation(minimumInterval: 1.0 / 12, paused: !player.isPlaying || covered)) { _ in
                let lv = player.meter()
                // The lock screen's wave: 7 thin bars, bass on the left to treble on the right, growing up and down
                // from the center. A band with nothing in it is a dot (paused: all dots).
                HStack(spacing: 2) {
                    ForEach(0..<7, id: \.self) { i in
                        Capsule().frame(width: 2.2, height: 2.2 + 17 * CGFloat(lv[i]))
                    }
                }
                .foregroundStyle(Color.pulse)
                .frame(height: 20)
                .animation(.smooth(duration: 0.18), value: lv)
            }
        }
        .clipShape(.rect(cornerRadius: 6))
        .onDisappear { player.stopMeter() }
        .onChange(of: covered) { _, now in if now { player.stopMeter() } }
    }
}

// MARK: - Deck (mini player)

/// The deck docked at the bottom: cover, title over artist, a big orange play button and skip,
/// with the song's progress as a thin orange line along the bottom.
struct MiniPlayer: View {
    @Environment(Player.self) private var player

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: player.current?.url, size: 44, radius: 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(player.current?.title ?? "")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.paper)
                if let a = player.current?.artist, !a.isEmpty {
                    Text(a)
                        .font(.mono(10.5))
                        .tracking(0.6)
                        .textCase(.uppercase)
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Button { if !MenuGuard.swallowTap() { player.toggle() } } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 17, weight: .black))
                    .foregroundStyle(Color.ink)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 42, height: 42)
                    .background(Color.pulse, in: .circle)
                    .contentShape(.circle)
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            Button { if !MenuGuard.swallowTap() { player.next() } } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.paper)
                    .frame(width: 40, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Next")
        }
        .buttonStyle(ScaleStyle())
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: 64)
        .background(Color.raised, in: .rect(cornerRadius: 20, style: .continuous))
        .overlay(alignment: .bottom) { MiniProgress().padding(.horizontal, 20) }
        .modifier(Hairline(radius: 20))
        .shadow(color: .black.opacity(0.45), radius: 16, y: 8)
    }
}

/// Song progress on the deck. Once a second at most, and not at all while paused.
private struct MiniProgress: View {
    @Environment(Player.self) private var player

    var body: some View {
        // Redraw after a seek even while paused (the timeline is stopped then).
        let _ = player.seekCount
        TimelineView(.animation(minimumInterval: 1, paused: !player.isPlaying)) { _ in
            let d = player.duration
            let f = d > 0 ? min(max(player.time / d, 0), 1) : 0
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.1))
                Capsule().fill(Color.pulse).frame(width: g.size.width * f)
            }
            .frame(height: 2)
        }
        .accessibilityHidden(true)
    }
}
