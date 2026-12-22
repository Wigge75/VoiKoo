// DeviceRecorder.swift
// Nimmt von einem bestimmten Mikrofon in eine WAV-Datei auf (16 kHz, mono, 16 Bit).
// AVAudioRecorder kann auf dem Mac nur das in macOS eingestellte Mikrofon benutzen.

import AudioToolbox
import Foundation

final class DeviceRecorder {

    private var queue: AudioQueueRef?
    private let sink: Sink

    /// Wird vom Audio-Thread beschrieben. Nach dem synchronen Stopp greift dieser nicht mehr zu.
    private final class Sink {
        var file: AudioFileID?
        var packet: Int64 = 0
    }

    init(url: URL, deviceUID: String) throws {
        sink = Sink()
        var format = AudioStreamBasicDescription(
            mSampleRate: 16_000,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
            mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
        )

        let callback: AudioQueueInputCallback = { context, queue, buffer, _, packets, _ in
            guard let context else { return }
            let sink = Unmanaged<Sink>.fromOpaque(context).takeUnretainedValue()
            guard let file = sink.file else { return }
            var count = packets
            if count > 0, AudioFileWritePackets(
                file, false, buffer.pointee.mAudioDataByteSize, nil, sink.packet, &count, buffer.pointee.mAudioData
            ) == noErr {
                sink.packet += Int64(count)
            }
            AudioQueueEnqueueBuffer(queue, buffer, 0, nil)
        }

        do {
            try check(AudioQueueNewInput(
                &format, callback, Unmanaged.passUnretained(sink).toOpaque(), nil, nil, 0, &queue
            ))
            guard let queue else { throw NSError(domain: NSOSStatusErrorDomain, code: -1) }

            var uid = deviceUID as CFString
            try withUnsafePointer(to: &uid) {
                try check(AudioQueueSetProperty(
                    queue, kAudioQueueProperty_CurrentDevice, $0, UInt32(MemoryLayout<CFString>.size)
                ))
            }
            var metering: UInt32 = 1
            AudioQueueSetProperty(
                queue, kAudioQueueProperty_EnableLevelMetering, &metering, UInt32(MemoryLayout<UInt32>.size)
            )
            try check(AudioFileCreateWithURL(url as CFURL, kAudioFileWAVEType, &format, .eraseFile, &sink.file))

            // Kurze Puffer (50 ms), damit beim Loslassen kein Wortende fehlt.
            for _ in 0..<4 {
                var buffer: AudioQueueBufferRef?
                try check(AudioQueueAllocateBuffer(queue, 1_600, &buffer))
                if let buffer { try check(AudioQueueEnqueueBuffer(queue, buffer, 0, nil)) }
            }
            try check(AudioQueueStart(queue, nil))
        } catch {
            stop()
            throw error
        }
    }

    deinit { stop() }

    func stop() {
        if let queue {
            AudioQueueStop(queue, true)
            AudioQueueDispose(queue, true)
        }
        queue = nil
        if let file = sink.file { AudioFileClose(file) }
        sink.file = nil
    }

    func level() -> AudioLevel? {
        guard let queue else { return nil }
        var state = AudioQueueLevelMeterState()
        var size = UInt32(MemoryLayout<AudioQueueLevelMeterState>.size)
        guard AudioQueueGetProperty(queue, kAudioQueueProperty_CurrentLevelMeterDB, &state, &size) == noErr else {
            return nil
        }
        return AudioLevel(averageDB: state.mAveragePower, peakDB: state.mPeakPower)
    }
}

private func check(_ status: OSStatus) throws {
    guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
}
