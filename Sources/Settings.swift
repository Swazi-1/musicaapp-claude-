import SwiftUI
import UniformTypeIdentifiers

// MARK: - Settings

/// The You tab. Your listening as a big orange block on top, then each group of options as a dark card,
/// with small live previews (crossfade, player color) so every setting shows what it does.
struct SettingsView: View {
    @Environment(Player.self) private var player
    @AppStorage("alwaysShuffle") private var alwaysShuffle = false
    @AppStorage("crossfade") private var crossfade = 0.0
    @AppStorage("haptics") private var haptics = true
    @AppStorage("coverColor") private var coverColor = true
    @AppStorage("accent") private var accent = Accent.signal.rawValue
    @State private var exporting = false
    @State private var exportDoc: StatsDocument?
    @State private var importing = false
    @State private var pendingImport: ListenStats?
    @State private var importFailed = false
    @State private var storage: Int64?

    /// Shown in the "From Cover" preview when nothing is playing.
    private static let sampleColor = Color(hue: 0.58, saturation: 0.55, brightness: 0.42)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Your music, your way")
                            .font(.mono(11, .bold))
                            .tracking(1.6)
                            .textCase(.uppercase)
                            .foregroundStyle(.white.opacity(0.6))
                        Text("YOU").font(.display(56)).foregroundStyle(Color.paper)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)

                    NavigationLink { StatsView() } label: { ListeningCard(stats: player.stats) }
                        .buttonStyle(CardPressStyle())
                        .accessibilityHint("Opens Listening Stats")

                    SettingsGroup("Playback") {
                        SettingsCard {
                            SettingsToggle(icon: "shuffle", title: "Always Shuffle",
                                           subtitle: "Every song you tap plays shuffled", isOn: $alwaysShuffle)
                            CardDivider()
                            CrossfadeControl(seconds: $crossfade)
                        }
                    }

                    SettingsGroup("Look and Feel") {
                        SettingsCard {
                            PlayerLookPicker(coverColor: $coverColor,
                                             sample: player.current == nil ? Self.sampleColor : player.background)
                            CardDivider()
                            SettingsToggle(icon: "hand.tap.fill", title: "Haptics",
                                           subtitle: "Little taps on buttons and swipes", isOn: $haptics)
                        }
                    }

                    SettingsGroup("Accent", footer: "Recolors buttons, the waveform, the record's ring and every highlight.") {
                        SettingsCard {
                            HStack(spacing: 0) {
                                ForEach(Accent.allCases) { a in
                                    let on = accent == a.rawValue
                                    Button { accent = a.rawValue } label: {
                                        VStack(spacing: 8) {
                                            Circle()
                                                .fill(a.color)
                                                .frame(width: 34, height: 34)
                                                .overlay { if on { Image(systemName: "checkmark").font(.system(size: 13, weight: .black)).foregroundStyle(Color.ink) } }
                                                .padding(4)
                                                .overlay { Circle().strokeBorder(on ? a.color : .clear, lineWidth: 2) }
                                            Text(a.name)
                                                .font(.mono(10.5, .bold))
                                                .textCase(.uppercase)
                                                .foregroundStyle(on ? Color.paper : Color.white.opacity(0.6))
                                        }
                                        .frame(maxWidth: .infinity)
                                        .contentShape(.rect)
                                    }
                                    .buttonStyle(ScaleStyle())
                                    .accessibilityLabel(a.name)
                                    .accessibilityAddTraits(on ? .isSelected : [])
                                }
                            }
                            .padding(.vertical, 16)
                        }
                    }

                    SettingsGroup("Backup", footer: "Export saves your listening stats as a file (Files, iCloud Drive, AirDrop). Import brings them back, on this iPhone or a new one.") {
                        HStack(spacing: 10) {
                            Button {
                                player.logListening()
                                exportDoc = StatsDocument(data: player.stats.exported())
                                exporting = true
                            } label: {
                                ActionTile(icon: "square.and.arrow.up", title: "Export Stats", subtitle: "Save a backup file")
                            }
                            .buttonStyle(CardPressStyle())
                            .fileExporter(isPresented: $exporting, document: exportDoc, contentType: .json,
                                          defaultFilename: "Pulse Listening Stats \(Date.now.formatted(.iso8601.year().month().day()))") { r in
                                if case .success = r { Haptic.success() }
                            }

                            Button { importing = true } label: {
                                ActionTile(icon: "square.and.arrow.down", title: "Import Stats", subtitle: "Add to or replace yours")
                            }
                            .buttonStyle(CardPressStyle())
                            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
                                guard case .success(let url) = r else { return }
                                let ok = url.startAccessingSecurityScopedResource()
                                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                                if let data = try? Data(contentsOf: url), let s = ListenStats.imported(from: data) {
                                    pendingImport = s
                                } else {
                                    importFailed = true
                                }
                            }
                        }
                    }

                    SettingsGroup("Library") {
                        HStack(spacing: 10) {
                            LibraryStat(icon: "music.note", value: "\(player.tracks.count)",
                                        label: player.tracks.count == 1 ? "Song" : "Songs")
                            LibraryStat(icon: "star.fill", value: "\(player.favorites.count)",
                                        label: player.favorites.count == 1 ? "Favorite" : "Favorites")
                            LibraryStat(icon: "internaldrive.fill",
                                        value: storage.map { $0.formatted(.byteCount(style: .file)) } ?? "–",
                                        label: "Storage")
                        }
                    }

                    AboutFooter()
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .background(Color.ink)
            .navigationTitle("You")
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog("Import Listening Stats?",
                                isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
                                titleVisibility: .visible, presenting: pendingImport) { s in
                Button("Add to My Stats") { player.importStats(s, merge: true); Haptic.success() }
                Button("Replace My Stats", role: .destructive) { player.importStats(s, merge: false); Haptic.success() }
            } message: { s in
                Text("This file has \(StatsView.time(s.seconds)) of listening and \(s.plays) plays.")
            }
            .alert("Can't Import", isPresented: $importFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("That file isn't a Pulse listening stats export.")
            }
        }
        .tint(.pulse)
        .onAppear { player.logListening() }
        .task(id: player.tracks.count) { storage = await player.storageUsed() }
        .onChange(of: alwaysShuffle) { _, on in
            Haptic.select()
            if on, !player.shuffle { player.toggleShuffle() }
        }
        .onChange(of: haptics) { Haptic.select() }
        // A new crossfade length counts for the song that's playing too, not only from the next one.
        .onChange(of: crossfade) { Haptic.select(); player.refreshPlan() }
        .onChange(of: coverColor) { Haptic.select() }
        .onChange(of: accent) { Haptic.success() }
    }
}

// MARK: - Building blocks

/// A short orange rule and a spaced-out mono heading over a card or a row of tiles, with optional small print under it.
struct SettingsGroup<Content: View>: View {
    let title: String
    let footer: String?
    let content: Content

    init(_ title: String, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Rectangle().fill(Color.pulse).frame(width: 14, height: 2)
                Text(title)
                    .font(.mono(12, .bold))
                    .tracking(1.5)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.paper.opacity(0.85))
            }
            .padding(.leading, 2)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            content
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.58))
                    .padding(.horizontal, 2)
            }
        }
    }
}

struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 16)
            .card()
    }
}

/// Lines up with the text, not the icon.
struct CardDivider: View {
    var inset: CGFloat = 46
    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.07))
            .frame(height: 1)
            .padding(.leading, inset)
    }
}

/// A small square with an orange symbol.
struct IconTile: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(Color.pulse)
            .frame(width: 32, height: 32)
            .background(Color.pulse.opacity(0.14), in: .rect(cornerRadius: 9, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct SettingsToggle: View {
    let icon: String
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 14) {
                IconTile(systemImage: icon)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16, weight: .medium))
                    Text(subtitle).font(.footnote).foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .tint(.pulse)
        .padding(.vertical, 12)
    }
}

/// Cards dip slightly when pressed.
struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

// MARK: - Listening card

/// Lifetime listening, the streak and this week as little bars (today on the right). Opens Listening Stats.
private struct ListeningCard: View {
    let stats: ListenStats

    var body: some View {
        let cal = Calendar.current
        let week: [Double] = (0..<7).map { i in
            let d = cal.date(byAdding: .day, value: i - 6, to: .now) ?? .now
            return stats.days[ListenStats.dayKey(d)] ?? 0
        }
        let top = max(week.max() ?? 0, 60)
        let streak = StatsView.streak(stats)
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your Listening")
                    .font(.mono(11, .bold))
                    .tracking(1.4)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.ink.opacity(0.7))
                Text(stats.seconds < 1 ? "NOTHING YET" : StatsView.big(stats.seconds).uppercased())
                    .font(.display(46))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Label(streak == 1 ? "1 day streak" : "\(streak) day streak", systemImage: "flame.fill")
                    .font(.mono(11, .bold))
                    .textCase(.uppercase)
                    .foregroundStyle(Color.ink.opacity(0.75))
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(0..<7, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.ink.opacity(i == 6 ? 1 : 0.3))
                        .frame(width: 8, height: CGFloat(max(6, 58 * week[i] / top)))
                }
            }
            .frame(height: 58, alignment: .bottom)
            .accessibilityHidden(true)
            Image(systemName: "arrow.up.right")
                .font(.system(size: 14, weight: .black))
                .foregroundStyle(Color.ink)
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.pulse)
                .overlay(alignment: .topTrailing) {
                    Circle().stroke(Color.ink.opacity(0.08), lineWidth: 18).frame(width: 170, height: 170).offset(x: 60, y: -80)
                }
                .clipShape(.rect(cornerRadius: 24, style: .continuous))
        }
        .contentShape(.rect(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Crossfade

private struct CrossfadeControl: View {
    @Binding var seconds: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                IconTile(systemImage: "wave.3.right")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Crossfade").font(.system(size: 16, weight: .medium))
                    Text(seconds < 1 ? "Off: songs play back to back, gapless" : "Each song blends into the next")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 8)
                Text(seconds < 1 ? "GAPLESS" : "\(Int(seconds)) S")
                    .font(.mono(12, .bold))
                    .foregroundStyle(Color.pulse)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.pulse.opacity(0.15), in: .capsule)
                    .contentTransition(.numericText())
            }
            CrossfadeDiagram(seconds: seconds)
            Slider(value: $seconds, in: 0...12, step: 1) { Text("Crossfade") }
                .tint(.pulse)
        }
        .padding(.vertical, 14)
        .animation(.snappy, value: seconds)
    }
}

/// Two songs on a timeline: the end of the first fades out over the start of the second by the crossfade length.
private struct CrossfadeDiagram: View {
    let seconds: Double

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let overlap = w * 0.3 * CGFloat(min(max(seconds, 0), 12)) / 12
            let gap: CGFloat = seconds < 1 ? 6 : 0
            let bar = max((w + overlap - gap) / 2, 1)
            let fade = min(overlap / bar, 1)
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(LinearGradient(stops: [.init(color: .paper, location: 0),
                                                 .init(color: .paper, location: 1 - fade),
                                                 .init(color: .paper.opacity(0.1), location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: bar, height: 12)
                Capsule()
                    .fill(LinearGradient(stops: [.init(color: .pulse.opacity(0.1), location: 0),
                                                 .init(color: .pulse, location: fade),
                                                 .init(color: .pulse, location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: bar, height: 12)
                    .offset(x: bar - overlap + gap, y: 20)
            }
        }
        .frame(height: 32)
        .accessibilityHidden(true)
    }
}

// MARK: - Player color

/// Two little players side by side: pick the look by tapping it.
private struct PlayerLookPicker: View {
    @Binding var coverColor: Bool
    let sample: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                IconTile(systemImage: "paintpalette.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Player Color").font(.system(size: 16, weight: .medium))
                    Text("The glow behind the full player").font(.footnote).foregroundStyle(.white.opacity(0.6))
                }
            }
            HStack(spacing: 12) {
                option("From Cover", color: sample, selected: coverColor) { coverColor = true }
                option("Plain", color: Color(white: 0.3), selected: !coverColor) { coverColor = false }
            }
        }
        .padding(.vertical, 14)
    }

    private func option(_ title: String, color: Color, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                PlayerPreview(color: color)
                    .frame(height: 110)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(selected ? Color.pulse : Color.white.opacity(0.08), lineWidth: selected ? 2.5 : 1)
                    }
                HStack(spacing: 6) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.pulse : Color.white.opacity(0.68))
                    Text(title)
                        .font(.mono(11, .bold))
                        .tracking(1)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.paper)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(CardPressStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(.snappy(duration: 0.2), value: selected)
    }
}

/// A tiny drawing of the full player: the glow, the sleeve with its record, the waveform and the play button.
private struct PlayerPreview: View {
    let color: Color
    private static let bars: [CGFloat] = [6, 10, 7, 13, 9, 15, 11, 8, 12, 6, 10, 7, 5, 4]

    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color.ink)
            .overlay {
                Rectangle()
                    .fill(RadialGradient(colors: [color, color.opacity(0)], center: UnitPoint(x: 0.3, y: 0.15),
                                         startRadius: 2, endRadius: 120))
            }
            .overlay {
                VStack(spacing: 8) {
                    ZStack(alignment: .leading) {
                        Circle()
                            .fill(Color(white: 0.06))
                            .overlay { Circle().strokeBorder(Color.pulse, lineWidth: 1.5).frame(width: 12, height: 12) }
                            .frame(width: 34, height: 34)
                            .offset(x: 16)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(LinearGradient(colors: [Color(white: 0.85), Color(white: 0.5)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 36, height: 36)
                            .shadow(color: .black.opacity(0.55), radius: 3, x: 2, y: 2)
                    }
                    .frame(width: 52, alignment: .leading)
                    HStack(spacing: 2) {
                        ForEach(Self.bars.indices, id: \.self) { i in
                            Capsule()
                                .fill(i < 6 ? Color.pulse : Color.white.opacity(0.3))
                                .frame(width: 2, height: Self.bars[i])
                        }
                    }
                    .frame(height: 15)
                    Circle().fill(Color.pulse).frame(width: 13, height: 13)
                }
            }
            .clipShape(.rect(cornerRadius: 16, style: .continuous))
            .animation(.easeInOut(duration: 0.4), value: color)
    }
}

// MARK: - Tiles

private struct ActionTile: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color.pulse)
                .frame(width: 40, height: 40)
                .background(Color.pulse.opacity(0.14), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.paper)
                Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .card()
        .contentShape(.rect(cornerRadius: 18))
    }
}

/// A big number with a tiny label: song counts, storage, plays.
struct LibraryStat: View {
    let icon: String
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color.pulse)
            Text(value)
                .font(.display(30))
                .foregroundStyle(Color.paper)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(label)
                .font(.mono(11, .bold))
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .card()
        .accessibilityElement(children: .combine)
    }
}

private struct AboutFooter: View {
    var body: some View {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "2.0"
        VStack(spacing: 8) {
            Image("AppLogo")
                .resizable()
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 13, style: .continuous))
                .accessibilityHidden(true)
            Text("PULSE").font(.display(26)).tracking(1.5)
            Text("Version \(version)")
                .font(.mono(11, .medium))
                .textCase(.uppercase)
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }
}
