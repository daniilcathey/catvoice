// Видит ли система голос «CatVoice Test» и синтезирует ли им. Печатает FOUND_AV / FOUND_NS / SAMPLES.
import AppKit
import AVFoundation

setvbuf(stdout, nil, _IOLBF, 0)
let target = "CatVoice Test"

// Audio Unit типа 'ausp'
var desc = AudioComponentDescription(componentType: 0x6175_7370, componentSubType: 0, componentManufacturer: 0,
                                     componentFlags: 0, componentFlagsMask: 0)
let comps = AVAudioUnitComponentManager.shared().components(matching: desc)
print("AU 'ausp' components: \(comps.count)")
for c in comps { print("  AU: \(c.name) | \(c.manufacturerName) | sandboxSafe=\(c.isSandboxSafe)") }

let av = AVSpeechSynthesisVoice.speechVoices()
print("AVSpeechSynthesisVoice.speechVoices(): \(av.count)")
for v in av where v.language.hasPrefix("ru") || !v.identifier.hasPrefix("com.apple") {
    print("  AV: \(v.name) | \(v.identifier) | \(v.language)")
}
let foundAV = av.first { $0.name == target || $0.identifier.contains("catvoice") }
print("FOUND_AV=\(foundAV != nil)")
if let byId = AVSpeechSynthesisVoice(identifier: "com.catvoice.probe.voice.test") {
    print("  AV by identifier: \(byId.name) | \(byId.language)")
}

let ns = NSSpeechSynthesizer.availableVoices
print("NSSpeechSynthesizer.availableVoices: \(ns.count)")
var foundNS = false
for v in ns {
    let a = NSSpeechSynthesizer.attributes(forVoice: v)
    let name = a[.name] as? String ?? "?"
    let loc = a[.localeIdentifier] as? String ?? "?"
    let isOurs = name.contains("CatVoice") || v.rawValue.lowercased().contains("catvoice")
    if isOurs { foundNS = true }
    if loc.hasPrefix("ru") || isOurs { print("  NS: \(name) | \(v.rawValue) | \(loc)") }
}
print("FOUND_NS=\(foundNS)")

guard let voice = foundAV else { exit(2) }

final class Box { var samples = 0; var calls = 0; var finished = false; var last = Date() }
let box = Box()
let lock = NSLock()
final class Delegate: NSObject, AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        lock.lock(); box.finished = true; lock.unlock()
    }
}
let synth = AVSpeechSynthesizer()
let delegate = Delegate()
synth.delegate = delegate
let utt = AVSpeechUtterance(string: "Привет, это проба голоса.")
utt.voice = voice
synth.write(utt) { buf in
    lock.lock(); defer { lock.unlock() }
    box.calls += 1
    box.last = Date()
    if let pcm = buf as? AVAudioPCMBuffer {
        if pcm.frameLength == 0 { box.finished = true } else { box.samples += Int(pcm.frameLength) }
        if box.calls == 1 { print("  first buffer: \(pcm.format)") }
    }
}
let deadline = Date().addingTimeInterval(40)
while Date() < deadline {
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    lock.lock()
    let stop = box.finished || (box.samples > 0 && Date().timeIntervalSince(box.last) > 3)
    lock.unlock()
    if stop { break }
}
lock.lock()
print("SAMPLES=\(box.samples) callbacks=\(box.calls) finished=\(box.finished)")
lock.unlock()
exit(box.samples > 0 ? 0 : 3)
