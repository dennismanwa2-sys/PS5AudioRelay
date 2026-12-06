import AVFAudio
import AudioToolbox
import Foundation

private let relayOutput: AudioQueueOutputCallback = { context, queue, buffer in
    guard let context else { return }
    Unmanaged<AudioPlayer>.fromOpaque(context).takeUnretainedValue().fill(queue, buffer)
}

final class AudioPlayer: @unchecked Sendable {
    private let lock = NSLock()
    private var queue: AudioQueueRef?
    private var pcm = RelayPCM()
    private var target: UInt32 = 80
    private var adaptive = true
    private var lastInput = Date.distantPast
    private var lastOutput = Date.distantPast
    private var failure: String?

    func setBuffer(_ ms: UInt32, adaptive: Bool) {
        lock.lock(); defer { lock.unlock() }
        target = ms; self.adaptive = adaptive
        relay_pcm_target(&pcm, ms, adaptive)
    }

    func configure(channels: UInt32, sampleRate: UInt32) {
        stop()
        guard channels == 2, sampleRate == 48000 else {
            lock.lock(); failure = "Unsupported audio format"; lock.unlock(); return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setPreferredSampleRate(Double(sampleRate))
            try session.setPreferredIOBufferDuration(0.01)
            try session.setActive(true)
        } catch {
            lock.lock(); failure = "Audio session: \(error.localizedDescription)"; lock.unlock(); return
        }
        var format = AudioStreamBasicDescription(mSampleRate: Double(sampleRate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: channels * 2, mFramesPerPacket: 1, mBytesPerFrame: channels * 2,
            mChannelsPerFrame: channels, mBitsPerChannel: 16, mReserved: 0)
        var created: AudioQueueRef?
        var status = AudioQueueNewOutput(&format, relayOutput, Unmanaged.passUnretained(self).toOpaque(), nil, nil, 0, &created)
        guard status == noErr, let created else { fail("AudioQueue create", status); return }
        lock.lock()
        relay_pcm_init(&pcm, Int(channels), Int(sampleRate), target, adaptive)
        queue = created; failure = nil; lastInput = Date(); lastOutput = Date()
        lock.unlock()
        for _ in 0..<3 {
            var buffer: AudioQueueBufferRef?
            status = AudioQueueAllocateBuffer(created, 1920, &buffer)
            guard status == noErr, let buffer else { fail("Audio buffer", status); stop(); return }
            memset(buffer.pointee.mAudioData, 0, 1920)
            buffer.pointee.mAudioDataByteSize = 1920
            status = AudioQueueEnqueueBuffer(created, buffer, 0, nil)
            guard status == noErr else { fail("Audio enqueue", status); stop(); return }
        }
        status = AudioQueueStart(created, nil)
        if status != noErr { fail("Audio start", status); stop() }
    }

    func enqueue(_ samples: UnsafePointer<Int16>, _ count: Int) {
        lock.lock(); defer { lock.unlock() }
        guard queue != nil else { return }
        relay_pcm_push(&pcm, samples, count); lastInput = Date()
    }

    fileprivate func fill(_ callbackQueue: AudioQueueRef, _ buffer: AudioQueueBufferRef) {
        lock.lock(); defer { lock.unlock() }
        guard queue == callbackQueue else { return }
        lastOutput = Date()
        let count = Int(buffer.pointee.mAudioDataBytesCapacity) / 2
        _ = relay_pcm_pull(&pcm, buffer.pointee.mAudioData.assumingMemoryBound(to: Int16.self), count)
        buffer.pointee.mAudioDataByteSize = UInt32(count * 2)
        let status = AudioQueueEnqueueBuffer(callbackQueue, buffer, 0, nil)
        if status != noErr { failure = "Audio callback: \(status)" }
    }

    struct Snapshot {
        let bufferedMS: Double
        let targetMS: Double
        let underruns: UInt64
        let staleSeconds: Double
        let outputStaleSeconds: Double
        let error: String?
    }
    func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        let divisor = Double(max(1, pcm.rate * pcm.channels))
        return Snapshot(bufferedMS: Double(pcm.count) * 1000 / divisor,
            targetMS: Double(pcm.target) * 1000 / divisor, underruns: pcm.underruns,
            staleSeconds: Date().timeIntervalSince(lastInput),
            outputStaleSeconds: Date().timeIntervalSince(lastOutput), error: failure)
    }
    private func fail(_ operation: String, _ code: OSStatus) {
        lock.lock(); failure = "\(operation): \(code)"; lock.unlock()
    }
    func stop() {
        lock.lock(); let old = queue; queue = nil; lock.unlock()
        if let old { AudioQueueStop(old, true); AudioQueueDispose(old, true) }
    }
    deinit { stop(); relay_pcm_fini(&pcm) }
}
