import SwiftUI

/// Builds / edits a song: rename it, and add / edit / reorder / duplicate / delete its sections, then
/// play. **Auto-saves every edit** to the `SongStore` (P1 data safety — a long build is never lost if the
/// app is killed mid-edit), so the toolbar is just "Done". Play starts the song on the SHARED metronome
/// (the app reveals the Metronome tab) — there is no separate player. Share exports the song as a
/// `.maelzelsong` file. Styled with the app's `Card`/`Theme` idiom to match the rest of the app.
struct SongBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: SongStore
    @ObservedObject var metronome: MetronomeViewModel

    @State private var song: Song
    @State private var editingSection: SongSection?
    /// The section as it was when its editor opened, so Cancel can restore it after live-committed edits
    /// (P2.6). Nil when no section editor is open.
    @State private var preEditSnapshot: SongSection?
    /// A throwaway model backing the SONG-level count-in, seeded from the first section's grid + the song
    /// pickup, so the shared `CountInControlView` edits the song pickup in the right ticks. Never played;
    /// re-seeded when the first section's grid changes, and the engine re-clamps defensively at playback.
    @StateObject private var songPickupVM: MetronomeViewModel

    init(song: Song, store: SongStore, metronome: MetronomeViewModel) {
        self.store = store
        self.metronome = metronome
        _song = State(initialValue: song)
        _songPickupVM = StateObject(wrappedValue: {
            let vm = MetronomeViewModel(config: song.sections.first?.configuration ?? MetronomeConfiguration())
            vm.setPickupTicks(song.pickupTicks)
            return vm
        }())
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        nameCard
                        sectionsCard
                        songSettingsCard
                        playButton
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 20)
                }
            }
            .navigationTitle("Edit Song")
            .navigationBarTitleDisplayMode(.inline)
            .foregroundStyle(Theme.textPrimary)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: ExportedSong(song: song),
                          message: Text(AppLinks.shareMessage(songName: song.name)),
                          preview: SharePreview(song.name)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(song.sections.isEmpty)
                    .accessibilityLabel("Share song")
                }
            }
            // Auto-save every edit so a long build is never lost (P1). Writes are atomic + synchronous.
            .onChange(of: song) { _, newSong in store.upsert(newSong) }
            .sheet(item: $editingSection) { section in
                SongSectionEditorView(
                    section: section,
                    songVoiceEnabled: song.voiceEnabled,
                    globalSpeakSubdivisions: metronome.speakSubdivisions,
                    onCommit: { updated in song = song.replacingSection(updated) },  // live → autosaves (P2.6)
                    onCancel: { if let snap = preEditSnapshot { song = song.replacingSection(snap) } }
                )
                .preferredColorScheme(.dark)
            }
        }
    }

    // MARK: - Name

    private var nameCard: some View {
        Card("Song name") {
            TextField("Song name", text: $song.name)
                .font(.system(size: 18, weight: .semibold, design: .default))
                .textFieldStyle(.plain)
                .foregroundStyle(Theme.textPrimary)
        }
    }

    // MARK: - Sections

    private var sectionsCard: some View {
        Card("Sections") {
            if song.sections.isEmpty {
                Text("Add a section to begin. Each section has its own tempo, meter, subdivision, accents and groove, played for a set number of bars.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // Lazy so a long song (50+ sections) builds and scrolls smoothly — rows are realized on
                // demand. There is no cap on the number of sections (P2.7).
                LazyVStack(spacing: 10) {
                    ForEach(Array(song.sections.enumerated()), id: \.element.id) { entry in
                        let index = entry.offset
                        let section = entry.element
                        SectionRow(index: index,
                                   count: song.sections.count,
                                   section: section,
                                   onEdit: { beginEditing(section) },
                                   onMoveUp: { move(index, by: -1) },
                                   onMoveDown: { move(index, by: 1) },
                                   onDuplicate: { duplicate(index) },
                                   onDelete: { delete(index) })
                    }
                }
                Text(totalSummary)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.top, 2)
            }

            Button(action: addSection) {
                Label("Add section", systemImage: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(PillButtonStyle())
        }
    }

    // MARK: - Song-level count-in + Voice (the global each section inherits)

    private var songSettingsCard: some View {
        Card("Song count-in & voice") {
            if let first = song.sections.first {
                // The SAME shared count-in control as the section editor / main screen, in the first
                // section's grid — no parallel implementation.
                CountInControlView(viewModel: songPickupVM)
                Text("Plays once before the song's first downbeat, in \(first.name)'s grid. It is a one-time lead-in, never replayed on later passes.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider().padding(.vertical, 4)

                Toggle(isOn: $song.voiceEnabled) {
                    Text("Count out loud (Voice)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
                .tint(Theme.accentNormal)
                Text("The song's global Voice setting: every section counts aloud unless it overrides this in its editor. Each section's own subdivision is the counted subdivision.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Add a section to set a song count-in and Voice.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        // Mirror the shared control's edits back onto the song, and re-seed the control's grid when the
        // first section's meter/subdivision change (the engine also re-clamps defensively at playback).
        .onChange(of: songPickupVM.pickupTicks) { _, ticks in
            if song.pickupTicks != ticks { song.pickupTicks = ticks }
        }
        .onChange(of: song.sections.first?.ticksPerBar ?? 0) { _, _ in
            songPickupVM.load(song.sections.first?.configuration ?? MetronomeConfiguration())
            songPickupVM.setPickupTicks(songPickupVM.pickupTicks)   // re-clamp the stored value to the new grid
            if song.pickupTicks != songPickupVM.pickupTicks { song.pickupTicks = songPickupVM.pickupTicks }
        }
    }

    private var playButton: some View {
        Button(action: play) {
            Label("Play song", systemImage: "play.fill")
                .font(.system(size: 17, weight: .bold, design: .default))
                .frame(maxWidth: .infinity, minHeight: 54)
        }
        .buttonStyle(SelectableStyle(isOn: !song.sections.isEmpty))
        .disabled(song.sections.isEmpty)
    }

    private var totalSummary: String {
        "\(song.sections.count) sections · \(song.totalBars) bars total"
    }

    // MARK: - Actions

    private func addSection() {
        let section = SongSection(name: "Section \(song.sections.count + 1)")
        song.sections.append(section)   // persisted immediately by autosave; edits then commit live (P2.6)
        beginEditing(section)
    }

    /// Opens the section editor, snapshotting the section first so Cancel can restore it after the editor's
    /// live-committed edits (P2.6).
    private func beginEditing(_ section: SongSection) {
        preEditSnapshot = section
        editingSection = section
    }

    private func move(_ index: Int, by delta: Int) {
        let target = index + delta
        guard song.sections.indices.contains(index), song.sections.indices.contains(target) else { return }
        song.sections.swapAt(index, target)
    }

    private func duplicate(_ index: Int) {
        guard song.sections.indices.contains(index) else { return }
        var copy = song.sections[index]
        copy = SongSection(id: UUID(), name: copy.name + " copy", tempoBPM: copy.tempoBPM,
                           timeSignature: copy.timeSignature, subdivision: copy.subdivision,
                           accentPattern: copy.accentPattern, bars: copy.bars, repeatCount: copy.repeatCount,
                           swing: copy.swing, cell: copy.cell, pickupTicks: copy.pickupTicks,
                           startWithPickup: copy.startWithPickup, voiceEnabled: copy.voiceEnabled,
                           speakSubdivisions: copy.speakSubdivisions)
        song.sections.insert(copy, at: index + 1)
    }

    private func delete(_ index: Int) {
        guard song.sections.indices.contains(index) else { return }
        song.sections.remove(at: index)
    }

    /// Commit the current edits so playback reflects exactly what's on screen, then start on the shared
    /// metronome and dismiss — `RootView` reveals the Metronome tab (via `songLaunchNonce`).
    private func play() {
        store.upsert(song)
        metronome.playSong(song)
        dismiss()
    }
}

/// One section as an app card: its name + summary, tap to edit, with move up/down and a duplicate/delete
/// menu. Up/down make reordering obvious without a hidden "edit mode".
private struct SectionRow: View {
    let index: Int
    let count: Int
    let section: SongSection
    let onEdit: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(section.name)
                        .font(.system(size: 16, weight: .bold, design: .default))
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(section.tempoSummary) · \(section.meterAndFeel)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Bar count pulled out and bumped up a skosh so it's easy to find at a glance (P2.5).
            Text(section.barsSummary)
                .font(.system(size: 15, weight: .bold, design: .default))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .fixedSize()

            VStack(spacing: 2) {
                Button(action: onMoveUp) {
                    Image(systemName: "chevron.up").font(.system(size: 13, weight: .bold)).frame(width: 30, height: 22)
                }
                .disabled(index == 0)
                .accessibilityLabel("Move \(section.name) up")
                Button(action: onMoveDown) {
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).frame(width: 30, height: 22)
                }
                .disabled(index == count - 1)
                .accessibilityLabel("Move \(section.name) down")
            }
            .foregroundStyle(Theme.textSecondary)

            Menu {
                Button { onEdit() } label: { Label("Edit", systemImage: "slider.horizontal.3") }
                Button { onDuplicate() } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                Button(role: .destructive) { onDelete() } label: { Label("Delete", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 36, height: 40)
            }
            .accessibilityLabel("More actions for \(section.name)")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surfaceRaised))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke))
    }
}
