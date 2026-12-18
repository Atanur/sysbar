import CoreAudio
import Foundation
import OSLog
import SysbarCore

/// Wi-Fi's power, through `networksetup`: the same switch the menu bar has. Nil where the Mac has no
/// Wi-Fi interface.
enum WiFiPower {
    private static let tool = "/usr/sbin/networksetup"

    /// The Wi-Fi interface, such as en0, looked up once.
    static let device: String? = {
        guard let listing = run(["-listallhardwareports"]) else { return nil }
        var sawWiFi = false
        for line in listing.split(separator: "\n") {
            if line.hasPrefix("Hardware Port:") { sawWiFi = line.contains("Wi-Fi") }
            else if sawWiFi, line.hasPrefix("Device:") {
                return line.dropFirst("Device:".count).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }()

    static var isOn: Bool? {
        guard let device, let answer = run(["-getairportpower", device]) else { return nil }
        if answer.hasSuffix("On") { return true }
        return answer.hasSuffix("Off") ? false : nil
    }

    @discardableResult
    static func set(_ on: Bool) -> Bool {
        guard let device else { return false }
        return run(["-setairportpower", device, on ? "on" : "off"]) != nil
    }

    /// The tool's output, or nil when it could not run or exited with an error.
    private static func run(_ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Wi-Fi on or off while a profile is on; it goes back to how it was. Bluetooth is not offered: its
/// state can only be read through a call that makes macOS ask for the Bluetooth permission, and
/// the app is aborted when that cannot be shown.
@MainActor
final class ConnectionsProfileProvider: ProfileActionProvider {
    var profileActionOptions: [ProfileActionOption] {
        let wifi = WiFiPower.device != nil
        func option(_ id: String, _ action: ProfileAction, _ title: String, _ symbol: String, _ order: Int, _ here: Bool) -> ProfileActionOption {
            ProfileActionOption(id: id, action: action, title: title, subtitle: "", symbol: symbol,
                                group: .connections, order: order, isAvailable: here)
        }
        return [
            option("wifi.on", .wifi(true), L("Wi-Fi on"), "wifi", 0, wifi),
            option("wifi.off", .wifi(false), L("Wi-Fi off"), "wifi.slash", 1, wifi),
        ]
    }

    func handles(_ action: ProfileAction) -> Bool {
        switch action {
        case .wifi: true
        default: false
        }
    }

    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline {
        switch action {
        case .wifi:
            guard let was = WiFiPower.isOn else { return .none }
            return ProfileBaseline { WiFiPower.set(was) }
        default:
            return .none
        }
    }

    func applyProfileAction(_ action: ProfileAction) {
        switch action {
        case .wifi(let on): if WiFiPower.isOn != on { WiFiPower.set(on) }
        default: break
        }
    }
}

/// The Mac's sound devices, through CoreAudio.
struct AudioDevice: Equatable {
    let uid: String
    let name: String
}

enum AudioDevices {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func ids() -> [AudioObjectID] {
        var a = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &devices) == noErr else { return [] }
        return devices
    }

    private static func string(_ selector: AudioObjectPropertySelector, of id: AudioObjectID) -> String? {
        var a = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func hasStreams(_ id: AudioObjectID, input: Bool) -> Bool {
        var a = address(kAudioDevicePropertyStreams, scope: input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr && size > 0
    }

    private static func device(_ id: AudioObjectID) -> AudioDevice? {
        guard let uid = string(kAudioDevicePropertyDeviceUID, of: id),
              let name = string(kAudioObjectPropertyName, of: id) else { return nil }
        return AudioDevice(uid: uid, name: name)
    }

    /// Every device that can play (or record), by name.
    static func all(input: Bool) -> [AudioDevice] {
        ids().filter { hasStreams($0, input: input) }.compactMap(device)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func defaultSelector(input: Bool) -> AudioObjectPropertySelector {
        input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice
    }

    static func current(input: Bool) -> AudioDevice? {
        var a = address(defaultSelector(input: input))
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return device(id)
    }

    /// Makes the device with this id the default; false when it is not connected now.
    @discardableResult
    static func setCurrent(uid: String, input: Bool) -> Bool {
        guard let id = ids().first(where: { string(kAudioDevicePropertyDeviceUID, of: $0) == uid && hasStreams($0, input: input) })
        else { return false }
        var selectors = [defaultSelector(input: input)]
        // Alerts and system sounds follow the speakers, as the Sound settings do.
        if !input { selectors.append(kAudioHardwarePropertyDefaultSystemOutputDevice) }
        var done = true
        for selector in selectors {
            var a = address(selector)
            var value = id
            let status = AudioObjectSetPropertyData(system, &a, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &value)
            done = done && status == noErr
        }
        return done
    }
}

/// The sound output and input a profile switches to, and puts back.
@MainActor
final class AudioProfileProvider: ProfileActionProvider {
    nonisolated private static let log = Logger(subsystem: "com.atanur.sysbar", category: "profiles")

    var profileActionOptions: [ProfileActionOption] {
        let outputs = AudioDevices.all(input: false).enumerated().map { index, device in
            ProfileActionOption(
                id: "audioOutput.\(device.uid)", action: .audioOutput(uid: device.uid, name: device.name),
                title: device.name, subtitle: "", symbol: "speaker.wave.2", group: .soundOutput, order: index
            )
        }
        let inputs = AudioDevices.all(input: true).enumerated().map { index, device in
            ProfileActionOption(
                id: "audioInput.\(device.uid)", action: .audioInput(uid: device.uid, name: device.name),
                title: device.name, subtitle: "", symbol: "mic", group: .soundInput, order: index
            )
        }
        return outputs + inputs
    }

    func handles(_ action: ProfileAction) -> Bool {
        switch action {
        case .audioOutput, .audioInput: true
        default: false
        }
    }

    func captureProfileBaseline(for action: ProfileAction) -> ProfileBaseline {
        let isInput: Bool
        switch action {
        case .audioInput: isInput = true
        case .audioOutput: isInput = false
        default: return .none
        }
        guard let before = AudioDevices.current(input: isInput) else { return .none }
        return ProfileBaseline { AudioDevices.setCurrent(uid: before.uid, input: isInput) }
    }

    func applyProfileAction(_ action: ProfileAction) {
        let (uid, isInput): (String, Bool)
        switch action {
        case .audioOutput(let id, _): (uid, isInput) = (id, false)
        case .audioInput(let id, _): (uid, isInput) = (id, true)
        default: return
        }
        guard !uid.isEmpty else { return }
        // A device that is not connected now is left alone; the profile still turns on.
        if !AudioDevices.setCurrent(uid: uid, input: isInput) {
            Self.log.notice("The sound device \(uid, privacy: .public) is not available")
        }
    }
}
