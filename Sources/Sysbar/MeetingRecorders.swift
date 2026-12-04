import Accelerate
import AVFoundation
import CoreAudio
import SysbarCore

/// A 16 kHz mono WAV file that audio of any format is written into as it arrives, the form the
/// speech model reads. Each piece lands at its own time since `start`, a host time both sides of a
/// call share, with silence written over any gap: a tap only delivers while something plays, and the
/// two sides have to line up for the transcript. Writes happen on the caller's thread, under a lock.
final class MeetingAudioFile: @unchecked Sendable {
    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    /// A gap shorter than this, a tenth of a second, is the usual jitter, not missing audio.
    private static let gapTolerance: AVAudioFramePosition = 1_600

    private let lock = NSLock()
    private let file: AVAudioFile
    private let start: UInt64
    private var written: AVAudioFramePosition = 0
    private var converter: AVAudioConverter?
    private var source: AVAudioFormat?
    private var heard: Date?

    /// When this side last made a sound louder than a quiet room; nil while it has not.
    var lastSound: Date? { lock.withLock { heard } }

    init(url: URL, start: UInt64) throws {
        self.start = start
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    /// Converts `buffer` to the file's form and writes it where `hostTime` puts it.
    func write(_ buffer: AVAudioPCMBuffer, at hostTime: UInt64?) {
        lock.withLock {
            if let hostTime, hostTime > start {
                let expected = AVAudioFramePosition(Double(AudioConvertHostTimeToNanos(hostTime - start)) / 1e9 * 16_000)
                if expected - written > Self.gapTolerance { writeSilence(expected - written) }
            }
            if source != buffer.format {
                source = buffer.format
                converter = AVAudioConverter(from: buffer.format, to: Self.format)
            }
            guard let converter else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * 16_000 / buffer.format.sampleRate) + 1
            guard let output = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: capacity) else { return }
            var supplied = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                if supplied {
                    status.pointee = .noDataNow
                    return nil
                }
                supplied = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, output.frameLength > 0, (try? file.write(from: output)) != nil else { return }
            written += AVAudioFramePosition(output.frameLength)
            if let samples = output.floatChannelData?[0] {
                var peak: Float = 0
                vDSP_maxmgv(samples, 1, &peak, vDSP_Length(output.frameLength))
                if peak >= DictationText.silence { heard = Date() }
            }
        }
    }

    private func writeSilence(_ frames: AVAudioFramePosition) {
        var left = frames
        while left > 0 {
            let count = AVAudioFrameCount(min(left, 16_000))
            guard let silence = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: count) else { return }
            silence.frameLength = count
            guard (try? file.write(from: silence)) != nil else { return }
            written += AVAudioFramePosition(count)
            left -= AVAudioFramePosition(count)
        }
    }
}

/// Records the microphone into a file for as long as it runs.
final class MeetingMicrophoneRecorder {
    private let engine = AVAudioEngine()

    func start(into file: MeetingAudioFile) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { throw DictationError.noMicrophone }
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, time in
            file.write(buffer, at: time.isHostTimeValid ? time.hostTime : nil)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}

/// Records what the Mac plays, every app but Sysbar, through a Core Audio tap: the other side of a
/// call. It needs the System Audio Recording permission; without it macOS hands over silence.
@available(macOS 14.2, *)
final class SystemAudioRecorder {
    enum Failure: Error { case tap, device, start }

    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "com.atanur.sysbar.meeting-tap", qos: .userInitiated)

    func start(into file: MeetingAudioFile) throws {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: Self.ownProcessObject.map { [$0] } ?? [])
        description.uuid = UUID()
        description.muteBehavior = .unmuted
        description.isPrivate = true
        description.name = "Sysbar meeting"
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { throw Failure.tap }

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioProcesses.address(kAudioTapPropertyFormat)
        guard AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format) == noErr,
              let tapFormat = AVAudioFormat(streamDescription: &format)
        else { stop(); throw Failure.tap }

        let device: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Sysbar meeting",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        guard AudioHardwareCreateAggregateDevice(device as CFDictionary, &aggregate) == noErr else { stop(); throw Failure.device }

        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregate, queue) { _, input, inputTime, _, _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: tapFormat, bufferListNoCopy: input, deallocator: nil) else { return }
            file.write(buffer, at: inputTime.pointee.mHostTime)
        }
        guard status == noErr, AudioDeviceStart(aggregate, procID) == noErr else { stop(); throw Failure.start }
    }

    func stop() {
        if aggregate != kAudioObjectUnknown {
            AudioDeviceStop(aggregate, procID)
            if let procID { AudioDeviceDestroyIOProcID(aggregate, procID) }
            AudioHardwareDestroyAggregateDevice(aggregate)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        procID = nil
        aggregate = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    /// Sysbar's own process in Core Audio, left out of the tap so its sounds are not recorded.
    private static var ownProcessObject: AudioObjectID? {
        var pid = ProcessInfo.processInfo.processIdentifier
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioProcesses.address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object
        )
        return status == noErr && object != kAudioObjectUnknown ? object : nil
    }
}

/// Which apps are using the microphone now, by bundle identifier, read from Core Audio's list of
/// audio processes. It needs no permission.
enum AudioProcesses {
    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    static func bundlesUsingMicrophone() -> Set<String> {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = Self.address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }
        let own = Bundle.main.bundleIdentifier
        return Set(objects.compactMap { object -> String? in
            var running = UInt32(0)
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            var inputAddress = Self.address(kAudioProcessPropertyIsRunningInput)
            guard AudioObjectGetPropertyData(object, &inputAddress, 0, nil, &runningSize, &running) == noErr, running != 0 else { return nil }
            var bundle: Unmanaged<CFString>?
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var bundleAddress = Self.address(kAudioProcessPropertyBundleID)
            guard AudioObjectGetPropertyData(object, &bundleAddress, 0, nil, &bundleSize, &bundle) == noErr,
                  let name = bundle?.takeRetainedValue() as String?, name != own
            else { return nil }
            return name
        })
    }
}
