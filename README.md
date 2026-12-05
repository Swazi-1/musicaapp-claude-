# Pulse – a light iOS music player

Pulse is a SwiftUI music player for your own audio files (mp3, m4a, aac, wav, aiff, flac, caf), with its own look: a dark "studio" style with cream text, one signal-orange accent, tall compressed headings, mono labels and a spinning vinyl record in the player (iOS 26).
It needs no Mac to build: GitHub Actions makes the app, and you sideload it with AltStore or Sideloadly.

## Features

- **Three tabs** in a floating bar: **Listen** (your songs), **Discover** (a greeting with today's listening, Surprise Me, Shuffle All, Mixes for You, Recently Played and every artist with their own page) and **You** (listening stats and settings)
- **Accent color:** Signal, Lime, Ice, Rose or Violet, in You → Accent

- **Library:** one screen with the PULSE bar on top (its dot pulses while music plays), a big SONGS heading with the count, a search field, chips for Favorites and sort (A–Z, Artist, New) and Play / Shuffle buttons. Playback follows the list you're looking at
- **Mixes for You:** one-tap shuffles built from your own listening: On Repeat (most played), Fresh Adds (last 30 days), Deep Cuts (played once or never) and Starred, plus a Recently Played shelf
- **Scratch the record:** in the player, turn the spinning record with your finger to seek (clockwise forward, back the other way, 8 s per turn), with a time bubble and groove ticks
- **Next up** shows under NOW PLAYING
- **Adding music:** **+** opens Files, and "Open with Pulse" works from AirDrop or Files. Songs are copied in at their original quality, untouched
- **Private storage:** songs live in a folder inside the app (Library/Application Support/Music) that the Files app doesn't show. Songs from older versions are moved there by themselves
- **Deck (mini player):** docked at the bottom with an orange play button and a thin progress line. Swipe left/right to skip, up to open the player
- **Full player:**
  - full screen (color reaches under the notch), drag down to close
  - the cover is a record sleeve: while playing, the record slides out and spins; pause and it slides back in (tap the sleeve to play/pause)
  - a glow behind it taken from the cover's color (or plain gray in Settings)
  - a waveform scrubber, shuffle · previous · play · next · repeat, volume, and a dock: Lyrics, output (AirPlay/Bluetooth with the device's name), Queue
  - embedded lyrics (ID3 / iTunes tags)
  - ⋯ menu with Share, Sleep Timer and Delete
- **Up Next queue:** inside the player. Swipe a song right for Play Next, or use Add to Queue. Drag the ≡ handles to reorder anything coming up.
- **Playing bars** on the current song's cover: 7 orange bars from bass (left) to treble (right), from a live FFT of the song
- **Gapless playback and crossfade (0–12 s):** the next song is loaded ahead and starts on the exact end of the current one, or blends in
- **Song Stats** in every song's ⋯ menu: plays, time, rank, first and last played, file details
- **Sleep timer:** 15 to 60 min or end of song, with a soft fade-out
- **Settings** (gear): Always Shuffle, Haptics, Player Color from Cover, stats export / import
- **Listening stats** (in Settings):
  - lifetime listening time
  - a chart of the last 7 days
  - top artists and top songs
  - plays, day streak and most in one day
- **Lock screen and Control Center** controls with cover art
- **Instant launch:** the song list and small covers are saved, so the app opens with everything already there
- Remembers the last song and where you were in it

## How it's built

- `Sources/Player.swift` handles playback and data:
  - `AVAudioPlayer` playback
  - queue, shuffle, repeat and the sleep timer
  - lock screen info
  - listening stats
  - the library and cover-art caches
- `Sources/App.swift` has all the screens in SwiftUI: the list, mini player, full player, queue and stats
- `project.yml` is the XcodeGen project file (iOS 26.1+, iPhone, portrait)
- `.github/workflows/build.yml` is the GitHub Actions build that makes the unsigned IPA
- Battery and speed:
  - `@Observable` state means views only redraw when their own data changes
  - covers are shrunk with ImageIO and cached in memory and on disk
  - the progress bar and playing bars only update while music plays

## Build without a Mac

Push to GitHub, and the **Build IPA** action builds an unsigned IPA.
Download **MusicPlayer-ipa** from the run's **Artifacts** section, unzip it, then sideload the `.ipa` with AltStore or Sideloadly. They sign it with your Apple ID.

## Build on a Mac

```sh
brew install xcodegen
xcodegen generate
open MusicPlayer.xcodeproj
```

Pick your team under Signing & Capabilities, then run it on your iPhone.
