import SwiftUI

// MARK: - Playlist model & storage

struct Playlist: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    /// Stored by file name (`lastPathComponent`) so playlists survive reloads and re-tags.
    var tracks: [String]
    let created: Date

    init(id: UUID = UUID(), name: String, tracks: [String] = [], created: Date = .now) {
        self.id = id
        self.name = name
        self.tracks = tracks
        self.created = created
    }

    nonisolated static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("playlists.json", isDirectory: false)

    nonisolated static func load() -> [Playlist] {
        guard let data = try? Data(contentsOf: file),
              let lists = try? JSONDecoder().decode([Playlist].self, from: data) else { return [] }
        return lists
    }

    nonisolated static func save(_ lists: [Playlist]) {
        guard let data = try? JSONEncoder().encode(lists) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: file, options: .atomic)) != nil else { return }
        var url = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}

// MARK: - Cover collage

/// 2×2 collage for 4+ songs, single cover for 1–3, subtle accent gradient when empty.
struct PlaylistCover: View {
    let tracks: [Track]
    let size: CGFloat
    var radius: CGFloat = 12

    var body: some View {
        Group {
            if tracks.count >= 4 {
                let half = size / 2
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ArtworkView(url: tracks[0].url, size: half, radius: 0)
                        ArtworkView(url: tracks[1].url, size: half, radius: 0)
                    }
                    HStack(spacing: 0) {
                        ArtworkView(url: tracks[2].url, size: half, radius: 0)
                        ArtworkView(url: tracks[3].url, size: half, radius: 0)
                    }
                }
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: radius, style: .continuous))
            } else if let first = tracks.first {
                ArtworkView(url: first.url, size: size, radius: radius)
            } else {
                ZStack {
                    LinearGradient(colors: [.iconTop, .iconBottom],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note.list")
                        .font(.system(size: size * 0.36, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: radius, style: .continuous))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Playlists grid

struct PlaylistsView: View {
    @Environment(Player.self) private var player
    @State private var showNew = false
    @State private var newName = ""
    @State private var renaming: Playlist?
    @State private var renameText = ""
    @State private var deleting: Playlist?

    private let columns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    var body: some View {
        Group {
            if player.playlists.isEmpty {
                ContentUnavailableView {
                    Label("No Playlists", systemImage: "music.note.list")
                } description: {
                    Text("Group your favorite songs together, or add any song from its ⋯ menu.")
                } actions: {
                    Button("New Playlist") {
                        newName = ""
                        showNew = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 22) {
                        ForEach(player.playlists) { playlist in
                            let songs = player.tracks(in: playlist)
                            NavigationLink {
                                PlaylistDetailView(playlistID: playlist.id)
                            } label: {
                                PlaylistCard(playlist: playlist, tracks: songs)
                            }
                            .buttonStyle(CardPressStyle())
                            .contextMenu {
                                if !songs.isEmpty {
                                    Button("Play", systemImage: "play.fill") {
                                        player.playAll(songs, shuffled: false)
                                    }
                                    Button("Shuffle", systemImage: "shuffle") {
                                        player.playAll(songs, shuffled: true)
                                    }
                                    Divider()
                                }
                                Button("Rename…", systemImage: "pencil") {
                                    renameText = playlist.name
                                    renaming = playlist
                                }
                                Button("Delete Playlist", systemImage: "trash", role: .destructive) {
                                    deleting = playlist
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
            }
        }
        .background(Color(.systemBackground))
        .navigationTitle("Playlists")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New Playlist", systemImage: "plus") {
                    newName = ""
                    showNew = true
                }
            }
        }
        .alert("New Playlist", isPresented: $showNew) {
            TextField("Playlist name", text: $newName)
            Button("Create") {
                let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    player.createPlaylist(name: trimmed)
                    Haptic.success()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename Playlist", isPresented: Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        ), presenting: renaming) { p in
            TextField("Playlist name", text: $renameText)
            Button("Save") {
                let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    player.renamePlaylist(p.id, to: trimmed)
                    Haptic.success()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete Playlist?", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { p in
            Button("Delete “\(p.name)”", role: .destructive) {
                player.deletePlaylist(p.id)
                Haptic.warning()
            }
        } message: { _ in
            Text("The songs will stay in your library.")
        }
    }
}

private struct PlaylistCard: View {
    let playlist: Playlist
    let tracks: [Track]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                PlaylistCover(tracks: tracks, size: geo.size.width, radius: 12)
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
            }
            .aspectRatio(1, contentMode: .fit)

            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(tracks.count == 1 ? "1 song" : "\(tracks.count) songs")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contentShape(.rect)
    }
}

// MARK: - Playlist detail

struct PlaylistDetailView: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    let playlistID: UUID

    @State private var showPicker = false
    @State private var showRename = false
    @State private var renameText = ""
    @State private var confirmDelete = false
    @State private var editMode: EditMode = .inactive

    private var playlist: Playlist? {
        player.playlists.first { $0.id == playlistID }
    }

    var body: some View {
        Group {
            if let p = playlist {
                let songs = player.tracks(in: p)
                let currentID = player.current?.id

                List {
                    header(playlist: p, songs: songs)
                        .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 16, trailing: 20))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)

                    if songs.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 34))
                                .foregroundStyle(.secondary)
                            Text("No Songs Yet")
                                .font(.headline)
                            Text("Add songs from your library to start building this playlist.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("Add Songs") { showPicker = true }
                                .buttonStyle(.borderedProminent)
                                .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    } else {
                        ForEach(songs) { track in
                            TrackRow(track: track, list: songs, playing: track.id == currentID,
                                     favorite: player.isFavorite(track))
                                .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 16))
                                .contextMenu {
                                    TrackActions(track: track)
                                    Section {
                                        Button("Remove from Playlist", systemImage: "minus.circle", role: .destructive) {
                                            player.removeFromPlaylist(track, playlistID: p.id)
                                            Haptic.tap()
                                        }
                                    }
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button("Remove", systemImage: "minus.circle", role: .destructive) {
                                        player.removeFromPlaylist(track, playlistID: p.id)
                                        Haptic.tap()
                                    }
                                }
                        }
                        .onMove { from, to in
                            player.moveTracks(in: p.id, from: from, to: to)
                        }
                    }
                }
                .listStyle(.plain)
                .environment(\.editMode, $editMode)
                .onChange(of: songs.isEmpty) { _, empty in if empty { editMode = .inactive } }
                .navigationTitle(p.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if !songs.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            EditButton()
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("Add Songs…", systemImage: "plus") { showPicker = true }
                            Button("Rename…", systemImage: "pencil") {
                                renameText = p.name
                                showRename = true
                            }
                            Divider()
                            Button("Delete Playlist", systemImage: "trash", role: .destructive) {
                                confirmDelete = true
                            }
                        } label: {
                            Label("Playlist Options", systemImage: "ellipsis")
                        }
                        .tint(.primary)
                    }
                }
                .sheet(isPresented: $showPicker) {
                    PlaylistSongPickerSheet(playlistID: p.id)
                }
                .alert("Rename Playlist", isPresented: $showRename) {
                    TextField("Playlist name", text: $renameText)
                    Button("Save") {
                        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            player.renamePlaylist(p.id, to: trimmed)
                            Haptic.success()
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                }
                .confirmationDialog("Delete Playlist?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete “\(p.name)”", role: .destructive) {
                        player.deletePlaylist(p.id)
                        Haptic.warning()
                        dismiss()
                    }
                } message: {
                    Text("The songs will stay in your library.")
                }
            } else {
                ContentUnavailableView("Playlist Not Found", systemImage: "music.note.list")
            }
        }
    }

    private func header(playlist: Playlist, songs: [Track]) -> some View {
        let meta = songs.count == 1 ? "1 song" : "\(songs.count) songs"

        return VStack(spacing: 14) {
            PlaylistCover(tracks: songs, size: 204, radius: 14)
                .shadow(color: .black.opacity(0.22), radius: 16, y: 8)
                .padding(.top, 4)

            VStack(spacing: 4) {
                Text(playlist.name)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Text(meta)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Button {
                    player.playAll(songs, shuffled: false)
                    Haptic.tap()
                } label: {
                    SongList.BigButtonLabel(title: "Play", icon: "play.fill")
                }
                .buttonStyle(RowPressStyle())
                .disabled(songs.isEmpty)
                .opacity(songs.isEmpty ? 0.45 : 1)

                Button {
                    player.playAll(songs, shuffled: true)
                    Haptic.tap()
                } label: {
                    SongList.BigButtonLabel(title: "Shuffle", icon: "shuffle")
                }
                .buttonStyle(RowPressStyle())
                .disabled(songs.isEmpty)
                .opacity(songs.isEmpty ? 0.45 : 1)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Multi-select song picker

struct PlaylistSongPickerSheet: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    let playlistID: UUID

    @State private var query = ""
    @State private var selected: Set<String> = []
    @State private var folded: [URL: (title: String, artist: String)] = [:]

    private var filtered: [Track] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return player.tracks }
        let fq = q.searchFolded
        return player.tracks.filter { t in
            let f = folded[t.url] ?? (t.title.searchFolded, t.artist.searchFolded)
            return f.0.contains(fq) || f.1.contains(fq)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if filtered.isEmpty {
                    ContentUnavailableView.search(text: query)
                        .listRowSeparator(.hidden)
                } else {
                    ForEach(filtered) { track in
                        let key = track.url.lastPathComponent
                        let isOn = selected.contains(key)
                        Button {
                            if isOn { selected.remove(key) } else { selected.insert(key) }
                            Haptic.select()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isOn ? Color.pulse : .secondary)
                                ArtworkView(url: track.url, size: 44, radius: 6)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(track.artist.isEmpty ? "Unknown Artist" : track.artist)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.plain)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search songs")
            .navigationTitle("Add Songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        player.setPlaylistTracks(playlistID, names: selected)
                        Haptic.success()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let p = player.playlists.first(where: { $0.id == playlistID }) {
                    selected = Set(p.tracks)
                }
                folded = Dictionary(player.tracks.map { ($0.url, ($0.title.searchFolded, $0.artist.searchFolded)) },
                                    uniquingKeysWith: { a, _ in a })
            }
        }
    }
}

// MARK: - Add to Playlist sheet & host

/// Mirrors `DeleteConfirm`: attached to both `RootView` (`active: !showNow`) and `NowPlayingView` (`active: true`)
/// so "Add to Playlist…" works from the library and from inside the full-screen player.
struct AddToPlaylistHost: ViewModifier {
    @Environment(Player.self) private var player
    let active: Bool

    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { active ? player.playlistTrack : nil },
            set: { if $0 == nil { player.playlistTrack = nil } }
        )) { track in
            AddToPlaylistSheet(track: track)
                .environment(player)
        }
    }
}

struct AddToPlaylistSheet: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    let track: Track

    @State private var showNew = false
    @State private var newName = ""

    var body: some View {
        let key = track.url.lastPathComponent
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        ArtworkView(url: track.url, size: 48, radius: 6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.headline)
                                .lineLimit(1)
                            Text(track.artist.isEmpty ? "Unknown Artist" : track.artist)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section {
                    Button {
                        newName = ""
                        showNew = true
                    } label: {
                        HStack(spacing: 12) {
                            IconTile(systemImage: "plus", colors: [.iconTop, .iconBottom])
                            Text("New Playlist…")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                        }
                    }
                }

                if !player.playlists.isEmpty {
                    Section("Playlists") {
                        ForEach(player.playlists) { playlist in
                            let songs = player.tracks(in: playlist)
                            let contains = playlist.tracks.contains(key)
                            Button {
                                if contains {
                                    player.removeFromPlaylist(track, playlistID: playlist.id)
                                    Haptic.tap()
                                } else {
                                    player.addToPlaylist(track, playlistID: playlist.id)
                                    Haptic.success()
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    PlaylistCover(tracks: songs, size: 44, radius: 6)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(playlist.name)
                                            .font(.body)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(songs.count == 1 ? "1 song" : "\(songs.count) songs")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if contains {
                                        Image(systemName: "checkmark")
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(Color.pulse)
                                    }
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("Add to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .alert("New Playlist", isPresented: $showNew) {
                TextField("Playlist name", text: $newName)
                Button("Create & Add") {
                    let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        player.createPlaylist(name: trimmed, with: [track])
                        Haptic.success()
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
    }
}
