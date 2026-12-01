import SwiftUI
import StoreKit

/// App root: a two-tab shell over ONE metronome. The Metronome tab is the single transport/display for
/// both the single-tempo click AND song playback — starting a song drives this same screen (there is no
/// separate player). The Songs tab is the library/builder. Visual + sound preferences are shared.
struct RootView: View {
    @StateObject private var metronome: MetronomeViewModel
    @StateObject private var songStore = SongStore()
    @StateObject private var recentsStore: RecentsStore
    @StateObject private var settings = VisualSettingsStore()
    @StateObject private var soundSettings: SoundSettingsStore
    @StateObject private var muteSettings: MuteSettingsStore

    /// 0 = Metronome, 1 = Songs. A binding so playing a song can reveal the Metronome tab automatically.
    @State private var selectedTab = 0
    @State private var importFailed = false
    /// When the current playback started; used to ask for a rating after a few real practice sessions.
    @State private var playbackStartedAt: Date?
    @Environment(\.requestReview) private var requestReview

    init() {
        // One shared RecentsStore + SoundSettingsStore, and ONE shared MetronomeViewModel that drives both
        // the single-tempo click and song playback, so there is only ever one engine.
        let recents = RecentsStore()
        let sound = SoundSettingsStore()
        let mute = MuteSettingsStore()
        _recentsStore = StateObject(wrappedValue: recents)
        _soundSettings = StateObject(wrappedValue: sound)
        _muteSettings = StateObject(wrappedValue: mute)
        _metronome = StateObject(wrappedValue: MetronomeViewModel(recents: recents, soundSettings: sound,
                                                                  muteSettings: mute))
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            ContentView(viewModel: metronome, recents: recentsStore, settings: settings,
                        soundSettings: soundSettings, store: songStore)
                .tabItem { Label("Metronome", systemImage: "metronome") }
                .tag(0)

            SongLibraryView(store: songStore, metronome: metronome)
                .tabItem { Label("Songs", systemImage: "music.note.list") }
                .tag(1)
        }
        .tint(Theme.accentNormal)
        // Any `playSong` (from the library, the builder, or the Settings launcher) bumps this nonce; reveal
        // the Metronome tab so the user sees the song playing on the one shared screen.
        .onChange(of: metronome.songLaunchNonce) { _, _ in selectedTab = 0 }
        // Ask for an App Store rating after a few real practice sessions (UI only; never touches timing).
        .onChange(of: metronome.isPlaying) { _, playing in
            if playing {
                playbackStartedAt = Date()
            } else if let started = playbackStartedAt {
                playbackStartedAt = nil
                if ReviewPromptPolicy().recordSession(duration: Date().timeIntervalSince(started)) {
                    requestReview()
                }
            }
        }
        // Open-in: a `.maelzelsong` opened from Files or AirDrop is imported into the library, and we jump
        // to the Songs tab so the user sees it land.
        .onOpenURL { url in
            selectedTab = 1
            guard !songStore.loadDidFail else { return }
            if let song = SongImport.song(from: url) {
                songStore.upsert(song)
            } else {
                importFailed = true
            }
        }
        .alert("Couldn’t import song", isPresented: $importFailed) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Choose a Maelzel song file or a song JSON exported from Maelzel.")
        }
        // Persist song-level edits made during playback (e.g. the master tempo scale) back to the library.
        .onAppear {
            metronome.onSongEdited = { songStore.upsert($0) }
            metronome.connectWatch()
        }
    }
}

#Preview {
    RootView().preferredColorScheme(.dark)
}
