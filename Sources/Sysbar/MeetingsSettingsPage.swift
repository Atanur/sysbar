import AppKit
import SwiftUI
import SysbarCore

/// Meetings: whether it keeps the audio, where it is, and the calls it has written down, which stay
/// reachable while it is off.
struct MeetingsSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var store: MeetingStore
    @State private var microphoneAllowed = DictationRecorder.isAllowed

    var body: some View {
        ExtensionPageScaffold(feature: .meetings, preferences: preferences, animating: microphoneAllowed) {
            if !microphoneAllowed {
                SettingsNotice(message: L("Meetings need the microphone to record your side of a call.")) {
                    Button(L("Allow…"), action: askForMicrophone)
                }
            }
        } content: {
            SettingsGroup(
                footer: L("Recording a call may need everyone's consent where you live. Tell the others before you start.")
            ) {
                SettingsRow(title: L("Keep the audio"),
                    subtitle: L("Otherwise the recording is deleted once the call is written down.")
                ) {
                    RowToggle(isOn: $preferences.meetingsKeepAudio)
                }
                RowDivider()
                SettingsRow(title: L("Folder")) {
                    Button(L("Show in Finder")) {
                        try? FileManager.default.createDirectory(at: MeetingStore.directory, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(MeetingStore.directory)
                    }
                }
                RowDivider()
                SettingsRow(title: L("Others on the call"),
                    subtitle: L("Their voices need System Audio Recording. macOS asks the first time.")
                ) {
                    Button(L("Open System Settings")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                RowDivider()
                callsRow
            }
        } whenOff: {
            if !store.meetings.isEmpty {
                SettingsGroup { callsRow }
            }
        }
        .task {
            store.reload()
            while !Task.isCancelled {
                microphoneAllowed = DictationRecorder.isAllowed
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var callsRow: some View {
        SubpageRow(title: L("Calls"), value: "\(store.meetings.count)") {
            MeetingCallsList(store: store)
        }
    }

    private func askForMicrophone() {
        Task {
            if await DictationRecorder.requestAccess() == false,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                NSWorkspace.shared.open(url)
            }
            microphoneAllowed = DictationRecorder.isAllowed
        }
    }
}

/// The calls Sysbar has recorded, newest first, each with what can be done with it.
private struct MeetingCallsList: View {
    @ObservedObject var store: MeetingStore

    var body: some View {
        SettingsGroup(
            footer: store.meetings.isEmpty
                ? L("Calls you record show here.")
                : L("Calls are written down with the model chosen in Dictation, in its language. Your side and the others' are recorded apart, so the transcript says who spoke.")
        ) {
            if store.meetings.isEmpty {
                SettingsRow(title: L("No calls yet")) { EmptyView() }
            }
            ForEach(Array(store.meetings.enumerated()), id: \.element.id) { index, meeting in
                if index > 0 { RowDivider() }
                MeetingRow(meeting: meeting, store: store, progress: store.progress[meeting.id])
            }
        }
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
