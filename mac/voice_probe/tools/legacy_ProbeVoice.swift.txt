// Расширение-проба: один голос «CatVoice Test» (ru-RU); вместо речи — тон 440 Гц 1,5 с.
import AVFoundation
import CoreAudioKit

@objc(CVPAudioUnitFactory)
public class AudioUnitFactory: NSObject, AUAudioUnitFactory {
    var unit: AUAudioUnit?

    public func beginRequest(with context: NSExtensionContext) {}

    public func createAudioUnit(with componentDescription: AudioComponentDescription) throws -> AUAudioUnit {
        let u = try ProbeSynthAudioUnit(componentDescription: componentDescription, options: [])
        unit = u
        return u
    }
}

final class ProbeSynthAudioUnit: AVSpeechSynthesisProviderAudioUnit {
    private let format: AVAudioFormat
    private let bus: AUAudioUnitBus
    private var busses: AUAudioUnitBusArray!
    private let lock = NSLock()
    private var framesLeft = 0
    private var phase = 0.0

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        format = AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1)!
        bus = try AUAudioUnitBus(format: format)
        try super.init(componentDescription: componentDescription, options: options)
        busses = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [bus])
    }

    override var outputBusses: AUAudioUnitBusArray { busses }

    override var speechVoices: [AVSpeechSynthesisProviderVoice] {
        get {
            let v = AVSpeechSynthesisProviderVoice(name: "CatVoice Test",
                                                   identifier: "com.catvoice.probe.voice.test",
                                                   primaryLanguages: ["ru-RU"],
                                                   supportedLanguages: ["ru-RU"])
            v.version = "1.0"
            v.voiceSize = 1_000_000
            return [v]
        }
        set {}
    }

    override func synthesizeSpeechRequest(_ speechRequest: AVSpeechSynthesisProviderRequest) {
        NSLog("CatVoiceProbe: synthesize %@", speechRequest.ssmlRepresentation)
        lock.lock()
        framesLeft = Int(format.sampleRate * 1.5)
        phase = 0
        lock.unlock()
    }

    override func cancelSpeechRequest() {
        lock.lock()
        framesLeft = 0
        lock.unlock()
    }

    override var internalRenderBlock: AUInternalRenderBlock {
        return { [unowned self] actionFlags, _, frameCount, _, outputData, _, _ in
            let abl = UnsafeMutableAudioBufferListPointer(outputData)
            guard let raw = abl[0].mData else { return kAudioUnitErr_InvalidParameter }
            let out = raw.assumingMemoryBound(to: Float32.self)
            self.lock.lock()
            let n = min(Int(frameCount), self.framesLeft)
            let step = 2 * Double.pi * 440 / 22050
            for i in 0..<n {
                out[i] = Float32(0.2 * sin(self.phase))
                self.phase += step
            }
            self.framesLeft -= n
            let done = self.framesLeft <= 0
            self.lock.unlock()
            abl[0].mDataByteSize = UInt32(n * MemoryLayout<Float32>.size)
            if done { actionFlags.pointee = .offlineUnitRenderAction_Complete }
            return noErr
        }
    }
}
