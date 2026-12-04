import AppKit
import SwiftUI
import SysbarCore

/// Meetings: whether Sysbar offers to record calls, whether it keeps the audio, the permissions it
/// needs, and the calls it has written down.
struct MeetingsSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var store: MeetingStore
    @State private var microphoneAllowed = DictationRecorder.isAllowed

    var body: some View {
        SettingsPageScaffold(page: .meetings) {
            SettingsGroup(
                footer: L("Recording a call may need everyone's consent where you live. Tell the others before you start.")
            ) {
                SettingsRow(
                    symbol: "person.2.wave.2", title: L("Meetings"),
                    subtitle: L("When a call starts in Zoom, Teams, Meet or another app, Sysbar asks whether to record it, and writes it down on this Mac when it ends.")
                ) {
                    RowToggle(isOn: $preferences.meetingsEnabled)
                }
            }

            Group {
                SettingsGroup(
                    title: L("Recordings"),
                    footer: L("Calls are written down with the model chosen in Dictation, in its language. Your side and the others' are recorded apart, so the transcript says who spoke.")
                ) {
                    SettingsRow(
                        symbol: "waveform", title: L("Keep the audio"),
                        subtitle: L("Otherwise the recording is deleted once the call is written down.")
                    ) {
                        RowToggle(isOn: $preferences.meetingsKeepAudio)
                    }
                    RowDivider(inset: 12)
                    SettingsRow(symbol: "folder", title: L("Folder")) {
                        Button(L("Show in Finder")) {
                            try? FileManager.default.createDirectory(at: MeetingStore.directory, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(MeetingStore.directory)
                        }
                    }
                }

                SettingsGroup(title: L("Calls"), footer: store.meetings.isEmpty ? L("Calls you record show here.") : nil) {
                    if store.meetings.isEmpty {
                        SettingsRow(symbol: "text.bubble", title: L("No calls yet")) { EmptyView() }
                    }
                    ForEach(Array(store.meetings.enumerated()), id: \.element.id) { index, meeting in
                        if index > 0 { RowDivider(inset: 12) }
                        MeetingRow(meeting: meeting, store: store, progress: store.progress[meeting.id])
                    }
                }

                SettingsGroup(
                    title: L("Permission"),
                    footer: L("The microphone records your side. System Audio Recording, which macOS asks for the first time you record, lets Sysbar hear the others.")
                ) {
                    SettingsRow(symbol: "mic", title: L("Microphone")) {
                        if microphoneAllowed {
                            Label(L("Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                        } else {
                            Button(L("Allow…")) { Task { microphoneAllowed = await DictationRecorder.requestAccess() } }
                        }
                    }
                    RowDivider(inset: 12)
                    SettingsRow(symbol: "speaker.wave.2", title: L("System Audio Recording")) {
                        Button(L("Open Settings…")) {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
            }
            .disabled(!preferences.meetingsEnabled)
        }
        .task { store.reload() }
    }
}

/// One recorded call: its app, when it was and for how long, where it is, and what can be done with it.
private struct MeetingRow: View {
    let meeting: MeetingRecord
    let store: MeetingStore
    /// How far writing the call down has come, while it is.
    let progress: Double?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(meeting.status == .failed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("%@ call", meeting.app))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                if let note = meeting.note {
                    Text(note).font(.caption).foregroundStyle(meeting.status == .failed ? .red : .secondary)
                }
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                if meeting.status == .done {
                    Button(L("Open")) { NSWorkspace.shared.open(store.transcript(meeting.id)) }
                }
                Button { NSWorkspace.shared.activateFileViewerSelecting([store.folder(meeting.id)]) } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help(L("Show in Finder"))
                .accessibilityLabel(L("Show in Finder"))
                Button { store.delete(meeting.id) } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .disabled(meeting.status == .recording || meeting.status == .transcribing)
                .help(L("Delete"))
                .accessibilityLabel(L("Delete"))
            }
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var symbol: String {
        switch meeting.status {
        case .recording: "record.circle"
        case .transcribing: "waveform"
        case .done: "doc.text"
        case .failed: "exclamationmark.triangle"
        }
    }

    private var subtitle: String {
        let when = meeting.started.formatted(date: .abbreviated, time: .shortened)
        let length = meeting.duration.map { " · " + MeetingTranscript.clock($0) } ?? ""
        let state = switch meeting.status {
        case .recording: " · " + L("Recording")
        case .transcribing: " · " + L("Writing down") + (progress.map { " " + $0.formatted(.percent.precision(.fractionLength(0))) } ?? "")
        case .done, .failed: ""
        }
        return when + length + state
    }
}
