import AVFoundation
import SwiftUI
import WhisperCore

struct HistoryView: View {
    @ObservedObject var history: HistoryModel
    let canChangeSaving: Bool
    @State private var selection: UUID?
    @State private var toDelete: HistoryEntry?
    @StateObject private var playback = HistoryPlayback()

    private var selected: HistoryEntry? {
        history.entries.first { $0.id == selection } ?? history.entries.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Save locally", selection: $history.saving) {
                    ForEach(HistorySaving.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
                }
                .fixedSize()
                .disabled(!canChangeSaving)

                Spacer()

                Text("Up to \(DictationHistory.retentionDays) days")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()
            if let selected {
                HStack(spacing: 0) {
                    List(selection: Binding(get: { selected.id }, set: { selection = $0 })) {
                        ForEach(history.entries) { entry in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(entry.transcript).lineLimit(2)
                                Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 3)
                            .tag(entry.id)
                        }
                    }
                    .listStyle(.sidebar)
                    .frame(minWidth: 240, idealWidth: 276, maxWidth: 300)

                    Divider()

                    detail(selected)
                }
            } else {
                ContentUnavailableView(
                    "No dictations yet", systemImage: "text.bubble",
                    description: Text(history.saving == .off
                        ? "Choose what to save to keep future dictations on this Mac."
                        : "Your next finished dictation will appear here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if !history.message.isEmpty {
                Text(history.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .frame(maxWidth: .infinity)
            }
        }
        .task { await history.refresh() }
        .onChange(of: selected?.id) { playback.stop() }
        .onDisappear { playback.stop() }
        .confirmationDialog("Delete this dictation?", isPresented: Binding(
            get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }
        ), presenting: toDelete) { entry in
            Button("Delete Dictation", role: .destructive) {
                playback.stop()
                Task { await history.delete(entry.id) }
            }
        } message: { _ in
            Text("This removes the transcript and any saved audio from this Mac.")
        }
    }

    private func detail(_ entry: HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Copy") { history.copy(entry) }
                Button("Delete", role: .destructive) { toDelete = entry }
            }
            if let duration = entry.audioDuration {
                HStack {
                    Button(playback.isPlaying ? "Pause Audio" : "Play Audio",
                           systemImage: playback.isPlaying ? "pause.fill" : "play.fill") {
                        if playback.isPlaying {
                            playback.pause()
                        } else {
                            Task {
                                if let url = await history.audioURL(entry.id), selected?.id == entry.id {
                                    playback.play(url)
                                }
                            }
                        }
                    }
                    Text(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            if entry.isPartial || entry.audioWasLimited {
                Text(entry.isPartial ? "Partial dictation" : "Audio saved for the first 30 minutes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if playback.failed {
                Text("The audio couldn’t be played.").font(.caption)
            }

            ScrollView {
                Text(entry.transcript)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

@MainActor
private final class HistoryPlayback: NSObject, AVAudioPlayerDelegate, ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var failed = false
    private var player: AVAudioPlayer?

    func play(_ url: URL) {
        do {
            if player?.url != url {
                player = try AVAudioPlayer(contentsOf: url)
                player?.delegate = self
            }
            isPlaying = player?.play() == true
            failed = !isPlaying
        } catch {
            stop()
            failed = true
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func stop() {
        player?.stop()
        player = nil
        isPlaying = false
        failed = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let identifier = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, self.player.map(ObjectIdentifier.init) == identifier else { return }
            stop()
            failed = !flag
        }
    }
}
