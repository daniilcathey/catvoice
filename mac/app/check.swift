// cvcheck — проверка голосов CatVoice в системе без игры (её зовёт mac/check.sh установщика; собирается build.sh).
//   cvcheck list                                 — наши голоса в AVSpeechSynthesisVoice и NSSpeechSynthesizer
//   cvcheck av <голос> <файл.wav> [текст] [rate]  — AVSpeechSynthesizer.write → WAV; rate — AVSpeechUtterance.rate 0…1
//   cvcheck ns <голос> <файл.aiff> [текст] [rate] — NSSpeechSynthesizer.startSpeaking(_:to:); rate — слов в минуту
// <голос> — id сервера (human-m, orc-f…). Код выхода 0 — есть звук.
import AppKit
import AVFoundation

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
let mode = args.count > 1 ? args[1] : "list"
let defaultText = "Привет, это голос CatVoice на Mac."

func ours(_ id: String) -> Bool { id.lowercased().contains("catvoice") }

func avVoice(_ vid: String) -> AVSpeechSynthesisVoice? {
    AVSpeechSynthesisVoice.speechVoices().first { ours($0.identifier) && $0.identifier.hasSuffix("." + vid) }
}

func wait(_ seconds: Double, until done: () -> Bool) {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline && !done() { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
}

/// Синтез через AVSpeechSynthesizer.write → WAV. Типы — на уровне файла: локальные классы внутри case
/// верхнего уровня с замыканием write() падали (Segmentation fault, CI 30.11).
final class AVRun: NSObject, AVSpeechSynthesizerDelegate {
    let voice: AVSpeechSynthesisVoice
    let url: URL
    let synth = AVSpeechSynthesizer()
    let lock = NSLock()
    var samples = 0, rate = 0.0, first = -1.0, total = 0.0, finished = false
    var file: AVAudioFile?
    var err: String?

    init(voice: AVSpeechSynthesisVoice, url: URL) {
        self.voice = voice
        self.url = url
        super.init()
        synth.delegate = self
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        lock.lock(); finished = true; lock.unlock()
    }

    func take(_ buf: AVAudioBuffer, _ t0: Date) {
        lock.lock(); defer { lock.unlock() }
        guard let pcm = buf as? AVAudioPCMBuffer else { return }
        if pcm.frameLength == 0 { finished = true; return }
        if first < 0 { first = Date().timeIntervalSince(t0); print("  первый буфер: \(pcm.format)") }
        samples += Int(pcm.frameLength)
        rate = pcm.format.sampleRate
        do {
            if file == nil {
                file = try AVAudioFile(forWriting: url, settings: [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: pcm.format.sampleRate,
                    AVNumberOfChannelsKey: pcm.format.channelCount, AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
                ], commonFormat: pcm.format.commonFormat, interleaved: pcm.format.isInterleaved)
            }
            try file?.write(from: pcm)
        } catch { err = "\(error)" }
    }

    func run(_ text: String, rate: Float?) {
        let t0 = Date()
        let utt = AVSpeechUtterance(string: text)
        utt.voice = voice
        if let r = rate { utt.rate = r }
        synth.write(utt) { [self] buf in take(buf, t0) }
        wait(120) { lock.lock(); defer { lock.unlock() }; return finished }
        lock.lock()
        total = Date().timeIntervalSince(t0)
        file = nil   // закрыть WAV
        lock.unlock()
    }
}

switch mode {
case "list":
    let desc = AudioComponentDescription(componentType: 0x6175_7370, componentSubType: 0, componentManufacturer: 0,
                                         componentFlags: 0, componentFlagsMask: 0)   // 'ausp'
    for c in AVAudioUnitComponentManager.shared().components(matching: desc) {
        print("  AU: \(c.name) | \(c.manufacturerName) | sandboxSafe=\(c.isSandboxSafe)")
    }
    let av = AVSpeechSynthesisVoice.speechVoices()
    let avOurs = av.filter { ours($0.identifier) }
    print("AVSpeechSynthesisVoice.speechVoices(): \(av.count), наших \(avOurs.count)")
    for v in avOurs { print("  AV: \(v.name) | \(v.identifier) | \(v.language)") }
    let ns = NSSpeechSynthesizer.availableVoices
    var nsOurs = 0
    for v in ns where ours(v.rawValue) {
        nsOurs += 1
        let a = NSSpeechSynthesizer.attributes(forVoice: v)
        print("  NS: \(a[.name] as? String ?? "?") | \(v.rawValue) | \(a[.localeIdentifier] as? String ?? "?")")
    }
    print("NSSpeechSynthesizer.availableVoices: \(ns.count), наших \(nsOurs)")
    print("FOUND_AV=\(!avOurs.isEmpty) FOUND_NS=\(nsOurs > 0) COUNT_AV=\(avOurs.count) COUNT_NS=\(nsOurs)")
    exit(avOurs.isEmpty ? 2 : 0)

case "av":
    guard args.count >= 4, let voice = avVoice(args[2]) else { print("нет голоса \(args.count > 2 ? args[2] : "")"); exit(2) }
    let r = AVRun(voice: voice, url: URL(fileURLWithPath: args[3]))
    r.run(args.count > 4 ? args[4] : defaultText, rate: args.count > 5 ? Float(args[5]) : nil)
    print("AV \(args[2]): SAMPLES=\(r.samples) RATE=\(Int(r.rate)) DUR=\(String(format: "%.2f", r.rate > 0 ? Double(r.samples) / r.rate : 0)) "
          + "FIRST=\(String(format: "%.2f", r.first)) TOTAL=\(String(format: "%.2f", r.total)) finished=\(r.finished) \(r.err ?? "")")
    exit(r.samples > 0 ? 0 : 3)

case "ns":
    guard args.count >= 4, let voice = avVoice(args[2]) else { print("нет голоса \(args.count > 2 ? args[2] : "")"); exit(2) }
    let url = URL(fileURLWithPath: args[3])
    let text = args.count > 4 ? args[4] : defaultText
    final class NSDel: NSObject, NSSpeechSynthesizerDelegate {
        var done = false; var ok = false
        func speechSynthesizer(_ s: NSSpeechSynthesizer, didFinishSpeaking finished: Bool) { done = true; ok = finished }
    }
    let name = NSSpeechSynthesizer.VoiceName(rawValue: voice.identifier)
    guard let ns = NSSpeechSynthesizer(voice: name) else { print("NSSpeechSynthesizer(voice:) = nil для \(voice.identifier)"); exit(4) }
    let del = NSDel()
    ns.delegate = del
    if args.count > 5, let r = Float(args[5]) { ns.rate = r }
    print("NS rate=\(ns.rate)")
    let t0 = Date()
    let started = ns.startSpeaking(text, to: url)
    wait(120) { del.done }
    let total = Date().timeIntervalSince(t0)
    var frames: Int64 = 0
    var rate = 0.0
    if let f = try? AVAudioFile(forReading: url) { frames = f.length; rate = f.fileFormat.sampleRate }
    let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    print(String(format: "NS %@: started=%@ finished=%@ FRAMES=%lld RATE=%.0f DUR=%.2f TOTAL=%.2f BYTES=%d",
                 args[2], "\(started)", "\(del.ok)", frames, rate, rate > 0 ? Double(frames) / rate : 0, total, size))
    exit(frames > 0 ? 0 : 3)

case "au":   // сам Audio Unit расширения: создаётся ли, какой формат, какие голоса отдаёт
    let d = AudioComponentDescription(componentType: 0x6175_7370, componentSubType: 0x6376_7074,   // 'ausp' 'cvpt'
                                      componentManufacturer: 0x4374_5663, componentFlags: 0, componentFlagsMask: 0)   // 'CtVc'
    var done = false
    AUAudioUnit.instantiate(with: d, options: [.loadOutOfProcess]) { unit, error in
        if let e = error { print("AU: ошибка \(e)") }
        if let u = unit {
            print("AU: \(type(of: u)) busses=\(u.outputBusses.count) format=\(u.outputBusses.count > 0 ? "\(u.outputBusses[0].format)" : "-")")
            if let p = u as? AVSpeechSynthesisProviderAudioUnit {
                let vs = p.speechVoices
                print("AU: speechVoices \(vs.count): \(vs.prefix(3).map { "\($0.name) [\($0.identifier)]" })")
            } else { print("AU: не AVSpeechSynthesisProviderAudioUnit") }
        }
        done = true
    }
    wait(20) { done }
    exit(done ? 0 : 5)

default:
    print("режим: list | av | ns | au")
    exit(1)
}
