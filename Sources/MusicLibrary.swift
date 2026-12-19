import SwiftUI
import AVFoundation

@MainActor
final class Audition: ObservableObject {
    @Published private(set) var track: LibraryTrack?
    @Published private(set) var playing = false
    @Published private(set) var time: Double = 0
    @Published var error: String?
    private var player: AVAudioPlayer?
    private var clock: Task<Void, Never>?

    func stop() {
        clock?.cancel()
        clock = nil
        player?.stop()
        player = nil
        track = nil
        playing = false
        time = 0
    }

    func seek(_ seconds: Double) {
        guard let player, seconds.isFinite else { return }
        player.currentTime = min(player.duration - 0.01, max(0, seconds))
        time = player.currentTime
    }

    func toggle(_ choice: LibraryTrack) {
        error = nil
        if track?.id != choice.id {
            stop()
            do {
                player = try AVAudioPlayer(contentsOf: choice.url)
                track = choice
            } catch {
                self.error = L("Musik fehlt – %@", choice.name)
                return
            }
        }
        guard let player else { return }
        if playing {
            player.pause()
            clock?.cancel()
            playing = false
            return
        }
        guard player.play() else {
            stop()
            error = L("Musik fehlt – %@", choice.name)
            return
        }
        playing = true
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self else { return }
                if !player.isPlaying { stop(); return }
                time = player.currentTime
            }
        }
    }
}

struct MusicLibrary: View {
    @ObservedObject var editor: Editor
    @StateObject private var audition = Audition()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Musik entdecken")).font(.title2.bold())
                Spacer()
                if let license = LibraryTrack.all.first?.license {
                    Link("CC0 1.0", destination: license).font(.callout).foregroundStyle(Color.honey)
                }
            }
            if LibraryTrack.all.isEmpty {
                Text(L("Musikbibliothek nicht verfügbar."))
            }
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(LibraryTrack.all) { track in row(track) }
                }
            }.frame(maxHeight: 470)
            if let error = audition.error { Text(error).foregroundStyle(.red) }
            HStack(spacing: 10) {
                if let track = audition.track {
                    Text(timestamp(audition.time))
                    Slider(value: Binding(get: { audition.time }, set: audition.seek), in: 0...track.duration)
                        .accessibilityLabel(L("Position"))
                    Text(timestamp(track.duration)).foregroundStyle(.secondary)
                } else {
                    Text(L("%ld Titel", LibraryTrack.all.count))
                    Text("·  " + timestamp(LibraryTrack.all.reduce(0) { $0 + $1.duration }))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                Button(L("Fertig")) { dismiss() }.keyboardShortcut(.defaultAction)
            }.monospacedDigit().frame(height: 28)
        }
        .padding(22).frame(width: 510, height: 592)
        .background(Color.panel)
        .preferredColorScheme(.dark).tint(.honey)
        .onDisappear { audition.stop() }
        .onExitCommand { dismiss() }
    }

    private func row(_ track: LibraryTrack) -> some View {
        let active = audition.track?.id == track.id
        let live = active && audition.playing
        let added = editor.project.music.contains { $0.trackID == track.id }
        return HStack(spacing: 12) {
            Button { audition.toggle(track) } label: {
                Image(systemName: live ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .semibold)).padding(.leading, live ? 0 : 2)
                    .foregroundStyle(active ? Color.desk : Color.primary)
                    .frame(width: 30, height: 30)
                    .background(active ? Color.honey : .white.opacity(0.10), in: Circle())
            }
            .accessibilityLabel(live ? L("Pause") : L("%@ vorhören", track.name))
            .help(live ? L("Pause") : L("%@ vorhören", track.name))
            Button { audition.toggle(track) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.name).fontWeight(.medium)
                    Text(track.title + " · " + track.artist)
                        .font(.caption).lineLimit(1).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            Text(timestamp(track.duration)).monospacedDigit().foregroundStyle(.secondary)
            Link(destination: track.source) { Image(systemName: "arrow.up.right").font(.caption) }
                .foregroundStyle(.secondary).help(L("Original auf Free Music Archive"))
                .accessibilityLabel(L("Original auf Free Music Archive"))
            Button { editor.addTrack(track) } label: {
                Image(systemName: added ? "checkmark" : "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.honey)
                    .frame(width: 26, height: 26).background(Color.honey.opacity(0.10), in: Circle())
            }.disabled(added)
            .help(added ? L("In der Wiedergabeliste") : L("%@ hinzufügen", track.name))
            .accessibilityLabel(added ? L("In der Wiedergabeliste") : L("%@ hinzufügen", track.name))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10).frame(height: 44)
        .background(Color.honey.opacity(active ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 9))
    }
}
