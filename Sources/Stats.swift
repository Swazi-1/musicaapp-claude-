import SwiftUI

// MARK: - Listening stats

private struct TopSong { let track: Track; let seconds: Double; let plays: Int }

/// Settings → Your Listening. A big orange block on top, then tiles and dark cards, like Settings.
struct StatsView: View {
    @Environment(Player.self) private var player
    @State private var confirmReset = false
    @State private var songInfo: Track?

    var body: some View {
        let s = player.stats
        Group {
            if s.seconds < 1 {
                ContentUnavailableView("No Listening Yet", systemImage: "chart.bar.fill",
                                       description: Text("Play some music and your stats show up here."))
            } else {
                ScrollView { content(s) }
            }
        }
        .background(Color.ink)
        .navigationTitle("Listening Stats")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { NavCaption("Listening") } }
        .sheet(item: $songInfo) { SongStatsView(track: $0) }
        // Count the song that's playing right now too.
        .onAppear { player.logListening() }
    }

    private func content(_ s: ListenStats) -> some View {
        var byName: [String: Track] = [:]
        for t in player.tracks { byName[t.url.lastPathComponent] = t }
        let artists: [(key: String, value: Double)] = Array(s.artists.sorted { $0.value > $1.value }.prefix(5))
        var all: [TopSong] = []
        for (k, v) in s.songs {
            if let t = byName[k] { all.append(TopSong(track: t, seconds: v, plays: s.songPlays[k] ?? 0)) }
        }
        // Rank by plays, so a short song played a lot isn't beaten by one long song.
        all.sort { (a: TopSong, b: TopSong) -> Bool in a.plays != b.plays ? a.plays > b.plays : a.seconds > b.seconds }
        let songs: [TopSong] = Array(all.prefix(5))

        let cal = Calendar.current
        func day(_ ago: Int) -> Double { s.days[ListenStats.dayKey(cal.date(byAdding: .day, value: -ago, to: .now) ?? .now)] ?? 0 }
        let week: [Double] = (0..<7).map { day(6 - $0) }
        let weekTotal = week.reduce(0, +)
        let lastWeek = (7..<14).reduce(0) { $0 + day($1) }
        // Average over the days actually tracked this week (stats younger than 7 days, or just reset).
        let tracked = (cal.dateComponents([.day], from: cal.startOfDay(for: s.since), to: cal.startOfDay(for: .now)).day ?? 6) + 1
        let avgDays = Double(min(7, max(1, tracked)))
        let streak = Self.streak(s)
        let longest = max(streak, Self.longestStreak(s))
        let best = s.days.max { $0.value < $1.value }
        // Songs that could use a play: never played yet, or not for two weeks.
        let never = player.tracks.filter { s.songs[$0.url.lastPathComponent] == nil }
        let forgotten = player.tracks.filter { t in
            s.lastPlayed[t.url.lastPathComponent].map { $0.timeIntervalSinceNow < -14 * 86400 } ?? false
        }
        // Best-loved song of an artist, for their picture.
        func cover(_ artist: String) -> URL? {
            player.tracks.filter { ($0.artist.isEmpty ? "Unknown Artist" : $0.artist) == artist }
                .max { (s.songs[$0.url.lastPathComponent] ?? 0) < (s.songs[$1.url.lastPathComponent] ?? 0) }?.url
        }

        return VStack(alignment: .leading, spacing: 28) {
            StatsHero(seconds: s.seconds, since: s.since, week: week, average: weekTotal / avgDays,
                      change: lastWeek >= 60 ? (weekTotal - lastWeek) / lastWeek : nil)

            HStack(spacing: 10) {
                LibraryStat(icon: "play.fill", value: "\(s.plays)", label: s.plays == 1 ? "Play" : "Plays")
                LibraryStat(icon: "music.note", value: "\(s.songs.count)", label: s.songs.count == 1 ? "Song" : "Songs")
                LibraryStat(icon: "music.mic", value: "\(s.artists.count)", label: s.artists.count == 1 ? "Artist" : "Artists")
            }

            SettingsGroup("Highlights") {
                SettingsCard {
                    StatRow(icon: "flame.fill", title: "Day Streak",
                            subtitle: "Best: \(Self.days(longest))", value: Self.days(streak))
                    if let best {
                        CardDivider()
                        StatRow(icon: "trophy.fill", title: "Best Day",
                                subtitle: Self.date(fromKey: best.key)?.formatted(date: .abbreviated, time: .omitted) ?? "",
                                value: Self.time(best.value))
                    }
                    CardDivider()
                    StatRow(icon: "calendar", title: "Days With Music",
                            subtitle: "Since \(s.since.formatted(date: .abbreviated, time: .omitted))", value: "\(s.days.count)")
                    CardDivider()
                    StatRow(icon: "star.fill", title: "Favorites",
                            subtitle: "Songs you starred", value: "\(player.favorites.count)")
                }
            }

            SettingsGroup("Rediscover", footer: "▶ shuffles them. Good for songs you forgot you added.") {
                SettingsCard {
                    RediscoverRow(icon: "sparkles", title: "Never Played",
                                  empty: "You've played every song", songs: never)
                    CardDivider()
                    RediscoverRow(icon: "clock.arrow.circlepath", title: "Not Heard in 2 Weeks",
                                  empty: "Nothing waiting", songs: forgotten)
                }
            }

            if let top = artists.first {
                SettingsGroup("Top Artists") {
                    SettingsCard {
                        // #1 gets the big spot.
                        HStack(spacing: 14) {
                            ArtworkView(url: cover(top.key), size: 64, radius: 32)
                                .overlay { Circle().strokeBorder(Color.pulse, lineWidth: 2) }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Most Listened")
                                    .font(.mono(10, .bold))
                                    .tracking(1.5)
                                    .textCase(.uppercase)
                                    .foregroundStyle(Color.pulse)
                                Text(top.key).font(.condensed(24)).lineLimit(1)
                                Text(Self.time(top.value)).font(.mono(12)).foregroundStyle(.white.opacity(0.5))
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 14)
                        .accessibilityElement(children: .combine)
                        ForEach(1..<artists.count, id: \.self) { i in
                            let a = artists[i]
                            CardDivider(inset: 0)
                            HStack(spacing: 12) {
                                RankNumber(i + 1)
                                ArtworkView(url: cover(a.key), size: 40, radius: 20)
                                Text(a.key).font(.system(size: 16, weight: .medium)).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(Self.time(a.value)).font(.mono(12)).foregroundStyle(.white.opacity(0.5))
                            }
                            .padding(.vertical, 10)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }

            if !songs.isEmpty {
                SettingsGroup("Top Songs", footer: "Ranked by plays. A play counts after 30 seconds of the song.") {
                    SettingsCard {
                        ForEach(songs.indices, id: \.self) { i in
                            let e = songs[i]
                            if i > 0 { CardDivider(inset: 0) }
                            Button { songInfo = e.track } label: {
                                HStack(spacing: 12) {
                                    RankNumber(i + 1)
                                    ArtworkView(url: e.track.url, size: 44, radius: 6)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(e.track.title)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(Color.paper)
                                        if !e.track.artist.isEmpty {
                                            Text(e.track.artist)
                                                .font(.mono(10.5))
                                                .textCase(.uppercase)
                                                .foregroundStyle(.white.opacity(0.45))
                                        }
                                    }
                                    .lineLimit(1)
                                    Spacer(minLength: 8)
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(e.plays == 1 ? "1 play" : "\(e.plays) plays")
                                            .font(.mono(13, .bold)).foregroundStyle(Color.pulse)
                                        Text(Self.time(e.seconds)).font(.mono(10.5)).foregroundStyle(.white.opacity(0.45))
                                    }
                                }
                                .padding(.vertical, 10)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Shows Song Stats")
                        }
                    }
                }
            }

            Button { confirmReset = true } label: {
                Text("Reset Listening Stats")
                    .font(.mono(13, .bold))
                    .tracking(1)
                    .textCase(.uppercase)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .card()
                    .contentShape(.rect(cornerRadius: 18))
            }
            .buttonStyle(CardPressStyle())
            // Pops up from the button itself, not the middle of the screen.
            .confirmationDialog("Reset Listening Stats?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset Stats", role: .destructive) { player.resetStats(); Haptic.warning() }
            } message: {
                Text("Your listening time, plays and top lists start over from zero.")
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 30)
    }

    /// "3h 15m" for the big number: rounded like time(), so it matches Daily Average and Best Day
    /// ("3,2 hr" next to "3 hrs, 15 min" looked wrong).
    static func big(_ sec: Double) -> String {
        if sec < 60 { return "<1 min" }
        return Duration.seconds(sec).formatted(.units(allowed: [.hours, .minutes], width: .narrow, maximumUnitCount: 2))
    }

    /// "3 hr, 12 min"
    static func time(_ sec: Double) -> String {
        // Same rounding everywhere, and no confusing "0 min" for a few seconds.
        if sec < 60 { return "<1 min" }
        return Duration.seconds(sec).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
    }

    static func days(_ n: Int) -> String { n == 1 ? "1 day" : "\(n) days" }

    /// "2026-12-4" back to a date.
    static func date(fromKey k: String) -> Date? {
        let p = k.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// Days in a row with music, up to today (today not counted yet doesn't break it).
    static func streak(_ s: ListenStats) -> Int {
        let cal = Calendar.current
        var d = Date.now
        if s.days[ListenStats.dayKey(d)] == nil { d = cal.date(byAdding: .day, value: -1, to: d) ?? d }
        var n = 0
        while s.days[ListenStats.dayKey(d)] != nil {
            n += 1
            d = cal.date(byAdding: .day, value: -1, to: d) ?? d
        }
        return n
    }

    /// The longest run of days in a row with music, ever.
    static func longestStreak(_ s: ListenStats) -> Int {
        let cal = Calendar.current
        let all = Set(s.days.keys.compactMap { date(fromKey: $0) })
        var best = 0
        // Only start counting at the first day of each run.
        for d in all where !all.contains(cal.date(byAdding: .day, value: -1, to: d) ?? d) {
            var n = 1
            var x = d
            while let next = cal.date(byAdding: .day, value: 1, to: x), all.contains(next) {
                n += 1
                x = next
            }
            best = max(best, n)
        }
        return best
    }
}

// MARK: - Pieces

/// Lifetime total and this week's bars, black on orange.
private struct StatsHero: View {
    let seconds: Double
    let since: Date
    let week: [Double]
    let average: Double
    /// This week compared to last week (0.35 = 35% more), nil until there's a last week to compare to.
    let change: Double?

    var body: some View {
        let cal = Calendar.current
        // Never below 10 min, so a few minutes don't look like a full bar.
        let top = max(week.max() ?? 0, 600)
        VStack(alignment: .leading, spacing: 2) {
            Text("Lifetime Listening")
                .font(.mono(11, .bold))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(Color.ink.opacity(0.7))
            Text(StatsView.big(seconds).uppercased())
                .font(.display(66))
                .foregroundStyle(Color.ink)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("Since \(since.formatted(date: .abbreviated, time: .omitted))")
                .font(.mono(11, .semibold))
                .textCase(.uppercase)
                .foregroundStyle(Color.ink.opacity(0.65))

            HStack(alignment: .bottom, spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    let d = cal.date(byAdding: .day, value: i - 6, to: .now) ?? .now
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.ink.opacity(i == 6 ? 1 : 0.3))
                            .frame(width: 18, height: CGFloat(max(6, 90 * week[i] / top)))
                        Text(d.formatted(.dateTime.weekday(.narrow)))
                            .font(.mono(11, .bold))
                            .foregroundStyle(Color.ink.opacity(i == 6 ? 1 : 0.6))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 112, alignment: .bottom)
            .padding(.top, 14)
            .accessibilityHidden(true)

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Daily Average")
                        .font(.mono(10, .bold))
                        .tracking(1.2)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.ink.opacity(0.65))
                    Text(StatsView.time(average)).font(.condensed(22)).foregroundStyle(Color.ink)
                }
                Spacer(minLength: 8)
                if let change {
                    Label("\(abs(change).formatted(.percent.precision(.fractionLength(0)))) vs last week",
                          systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.mono(11, .bold))
                        .textCase(.uppercase)
                        .foregroundStyle(Color.pulse)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.ink, in: .capsule)
                }
            }
            .padding(.top, 12)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.pulse)
                .overlay(alignment: .topTrailing) {
                    Circle().stroke(Color.ink.opacity(0.08), lineWidth: 22).frame(width: 200, height: 200).offset(x: 70, y: -90)
                }
                .clipShape(.rect(cornerRadius: 24, style: .continuous))
        }
        .accessibilityElement(children: .combine)
    }
}

/// Icon, title and small print on the left, the number on the right.
private struct StatRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let value: String

    var body: some View {
        HStack(spacing: 14) {
            IconTile(systemImage: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .medium))
                if !subtitle.isEmpty { Text(subtitle).font(.footnote).foregroundStyle(.white.opacity(0.45)) }
            }
            Spacer(minLength: 8)
            Text(value).font(.mono(14, .bold))
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

/// "01", "02"… in mono.
private struct RankNumber: View {
    let n: Int
    init(_ n: Int) { self.n = n }

    var body: some View {
        Text(String(format: "%02d", n))
            .font(.mono(12, .bold))
            .foregroundStyle(n == 1 ? Color.pulse : Color.white.opacity(0.4))
            .frame(width: 22, alignment: .leading)
    }
}

/// A kind of song that could use a play, with a button that shuffles them.
private struct RediscoverRow: View {
    @Environment(Player.self) private var player
    let icon: String
    let title: String
    let empty: String
    let songs: [Track]

    var body: some View {
        HStack(spacing: 14) {
            IconTile(systemImage: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .medium))
                Text(songs.isEmpty ? empty : songs.count == 1 ? "1 song" : "\(songs.count) songs")
                    .font(.footnote).foregroundStyle(.white.opacity(0.45))
            }
            Spacer(minLength: 8)
            Button("Shuffle \(title)", systemImage: "play.fill") {
                Haptic.tap(.medium)
                player.playAll(songs, shuffled: true)
            }
            .labelStyle(.iconOnly)
            .font(.system(size: 14, weight: .black))
            .foregroundStyle(Color.ink)
            .frame(width: 38, height: 38)
            .background(Color.pulse, in: .circle)
            .buttonStyle(CardPressStyle())
            .disabled(songs.isEmpty)
            .opacity(songs.isEmpty ? 0.3 : 1)
        }
        .padding(.vertical, 12)
    }
}
