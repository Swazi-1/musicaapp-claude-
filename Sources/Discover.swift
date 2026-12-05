import SwiftUI

// MARK: - Discover tab

/// A greeting for the time of day with today's listening, Surprise Me, your mixes, what you played last,
/// and every artist in your library. Tap an artist for their page.
struct DiscoverView: View {
    @Environment(Player.self) private var player

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    DiscoverHeader().padding(.horizontal, 20)
                    if player.tracks.isEmpty {
                        Text("Add some songs in Listen and this page fills up with mixes and artists.")
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.horizontal, 20)
                    } else {
                        DiscoverShelf()
                        ArtistsGrid()
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Color.ink)
            .navigationTitle("Discover")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ArtistLink.self) { ArtistView(artist: $0.name) }
        }
    }
}

struct ArtistLink: Hashable { let name: String }

/// The Unknown Artist bucket matches how the stats count songs without an artist.
func artistName(_ t: Track) -> String { t.artist.isEmpty ? "Unknown Artist" : t.artist }

private struct DiscoverHeader: View {
    @Environment(Player.self) private var player

    var body: some View {
        let today = player.stats.days[ListenStats.dayKey(.now)] ?? 0
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.mono(11, .bold))
                    .tracking(1.6)
                    .textCase(.uppercase)
                    .foregroundStyle(.white.opacity(0.6))
                Text(greeting)
                    .font(.display(56))
                    .foregroundStyle(Color.paper)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                Text(today < 60 ? "Nothing played yet today." : "\(StatsView.time(today)) of music today.")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(today < 60 ? Color.white.opacity(0.6) : Color.pulse)
            }
            .accessibilityElement(children: .combine)
            if !player.tracks.isEmpty {
                HStack(spacing: 10) {
                    Button {
                        guard !MenuGuard.swallowTap(), let t = player.tracks.randomElement() else { return }
                        Haptic.tap(.medium)
                        player.play(t)
                    } label: { BigButton(title: "Surprise Me", icon: "dice.fill", filled: true) }
                    Button {
                        guard !MenuGuard.swallowTap() else { return }
                        Haptic.tap(.medium)
                        player.playAll(player.tracks, shuffled: true)
                    } label: { BigButton(title: "Shuffle All", icon: "shuffle", filled: false) }
                }
                .buttonStyle(RowPressStyle())
            }
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "GOOD MORNING"
        case 12..<17: "GOOD AFTERNOON"
        case 17..<22: "GOOD EVENING"
        default: "LATE NIGHT"
        }
    }
}

/// Every artist as a round photo (their most-played cover), most listened first.
private struct ArtistsGrid: View {
    @Environment(Player.self) private var player

    private struct Artist { let name: String; let cover: URL?; let count: Int }

    var body: some View {
        let artists = list()
        content(artists)
    }

    private func list() -> [Artist] {
        let s = player.stats
        let groups = Dictionary(grouping: player.tracks, by: artistName)
        return groups.map { name, songs in
            Artist(name: name,
                   cover: songs.max { (s.songs[$0.url.lastPathComponent] ?? 0) < (s.songs[$1.url.lastPathComponent] ?? 0) }?.url,
                   count: songs.count)
        }
        .sorted {
            let a = s.artists[$0.name] ?? 0, b = s.artists[$1.name] ?? 0
            return a != b ? a > b : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func content(_ artists: [Artist]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Rectangle().fill(Color.pulse).frame(width: 14, height: 2)
                Text("Artists").font(.mono(12, .bold)).tracking(1.5).textCase(.uppercase)
                    .foregroundStyle(Color.paper.opacity(0.85))
                Text("\(artists.count)").font(.mono(12, .bold)).foregroundStyle(.white.opacity(0.55))
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12, alignment: .top)], spacing: 20) {
                ForEach(artists, id: \.name) { a in
                    NavigationLink(value: ArtistLink(name: a.name)) {
                        VStack(spacing: 7) {
                            ArtworkView(url: a.cover, size: 96, radius: 48)
                                .overlay { Circle().strokeBorder(.white.opacity(0.08), lineWidth: 1) }
                            Text(a.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.paper)
                                .lineLimit(1)
                            Text(a.count == 1 ? "1 song" : "\(a.count) songs")
                                .font(.mono(11))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(.rect)
                    }
                    .buttonStyle(CardPressStyle())
                }
            }
        }
        .padding(.horizontal, 20)
    }
}

// MARK: - Artist page

/// One artist: big round photo and name, how long you've listened, Play / Shuffle, then their songs.
struct ArtistView: View {
    @Environment(Player.self) private var player
    let artist: String

    var body: some View {
        let s = player.stats
        let songs = player.tracks.filter { artistName($0) == artist }
        let photo = songs.max { (s.songs[$0.url.lastPathComponent] ?? 0) < (s.songs[$1.url.lastPathComponent] ?? 0) }?.url
        let heard = s.artists[artist] ?? 0
        List {
            VStack(alignment: .leading, spacing: 16) {
                ArtworkView(url: photo, size: 150, radius: 75)
                    .overlay { Circle().strokeBorder(Color.pulse, lineWidth: 3) }
                    .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
                    .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Artist")
                        .font(.mono(11, .bold))
                        .tracking(1.6)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.pulse)
                    Text(artist.uppercased())
                        .font(.display(48))
                        .foregroundStyle(Color.paper)
                        .lineLimit(2)
                        .minimumScaleFactor(0.5)
                    Text((songs.count == 1 ? "1 song" : "\(songs.count) songs")
                         + (heard >= 60 ? " · \(StatsView.time(heard)) listened" : ""))
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.62))
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                if !songs.isEmpty {
                    HStack(spacing: 10) {
                        Button {
                            if !MenuGuard.swallowTap() { Haptic.tap(.medium); player.playAll(songs, shuffled: false) }
                        } label: { BigButton(title: "Play", icon: "play.fill", filled: true) }
                        Button {
                            if !MenuGuard.swallowTap() { Haptic.tap(.medium); player.playAll(songs, shuffled: true) }
                        } label: { BigButton(title: "Shuffle", icon: "shuffle", filled: false) }
                    }
                    .buttonStyle(RowPressStyle())
                }
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 18, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)

            ForEach(songs) { t in
                TrackRow(track: t, list: songs)
                    .listRowInsets(EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 8))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .contextMenu { TrackActions(track: t) }
                    .tint(.primary)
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
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.ink)
        .navigationTitle(artist)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { NavCaption("Artist") } }
    }
}
