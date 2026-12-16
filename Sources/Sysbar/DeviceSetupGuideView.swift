import AppKit
import SysbarCore
import SwiftUI

/// "How to connect a device": the commands to run on a Mac or a Linux server and then on this Mac,
/// each with a copy button. Sysbar runs none of them. It is the content of a subpage.
struct DeviceSetupGuideView: View {
    @State private var system = DeviceSetupGuide.System.mac

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker(L("System"), selection: $system) {
                Text(verbatim: "Mac").tag(DeviceSetupGuide.System.mac)
                Text(verbatim: "Linux").tag(DeviceSetupGuide.System.linux)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 220)

            GuideSteps(steps: DeviceSetupGuide.steps(for: system, existingKey: Self.existingKey()))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCard()
    }

    /// Looked up each time the guide is drawn, so a key made while it is open shows up.
    static func existingKey() -> String? {
        let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh").path
        return DeviceSetupGuide.defaultKey(in: directory) { FileManager.default.fileExists(atPath: $0) }
    }
}

/// The numbered steps, here and in the sheet that adds a found device.
struct GuideSteps: View {
    let steps: [DeviceSetupGuide.Step]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                GuideStep(number: index + 1, step: step)
            }
        }
    }
}

/// One numbered step: title, a line of explanation and its commands. A step this Mac has already
/// done is drawn fainter.
private struct GuideStep: View {
    let number: Int
    let step: DeviceSetupGuide.Step

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: "\(number)")
                .font(.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 16, alignment: .trailing)
            VStack(alignment: .leading, spacing: 5) {
                Text(step.title).font(.callout.weight(.medium))
                Text(step.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(step.commands, id: \.text) { command in
                    GuideCommand(command: command)
                }
            }
        }
        .opacity(step.isOptional ? 0.6 : 1)
    }
}

/// A command in monospaced type, selectable, with a button that copies it.
private struct GuideCommand: View {
    private static let copiedFeedback = Duration.seconds(1.5)

    let command: DeviceSetupGuide.Command
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let label = command.label {
                Text(label).font(.caption2).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 8) {
                Text(command.text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: copy) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                        .frame(width: 14, height: 14)
                }
                .buttonStyle(.borderless)
                .help(L("Copy command"))
                .accessibilityLabel(L("Copy command"))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command.text, forType: .string)
        copied = true
        announce(L("Copied"))
        Task {
            try? await Task.sleep(for: Self.copiedFeedback)
            copied = false
        }
    }
}
