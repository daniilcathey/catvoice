// Голоса CatVoice для macOS: расширение Speech Synthesis Provider — тонкий клиент, как CatVoiceEngine.dll на Windows.
// Права сети у расширения быть не может: с com.apple.security.network.client macOS прячет его голоса (проверено в CI
// 30.11). Поэтому запрос идёт файлом через посредника (mac/relay.py, обычный процесс рядом с сервером):
//   расширение → ~/.local/state/catvoice/mac/req/<id>.json {voice, text, rate, ssml}
//   посредник → сервер CatVoice (TCP 127.0.0.1:47231, протокол движка: длина + JSON с ключом; кадры A/E/X)
//   посредник → mac/out/<id>.pcm (PCM s16le 24 000 Гц моно, дописывается по мере синтеза), в конце mac/out/<id>.end
// Песочнице открыта только папка mac/ (исключение home-relative-path.read-write). Посредник не запущен или молчит —
// фраза заканчивается тишиной, расширение не падает.
import AVFoundation
import CoreAudioKit
import Darwin

@objc(CVAudioUnitFactory)
public class AudioUnitFactory: NSObject, AUAudioUnitFactory {
    var unit: AUAudioUnit?

    public func beginRequest(with context: NSExtensionContext) {}

    public func createAudioUnit(with componentDescription: AudioComponentDescription) throws -> AUAudioUnit {
        let u = try CatVoiceSynthAudioUnit(componentDescription: componentDescription, options: [])
        unit = u
        return u
    }
}

// MARK: - Голоса и папка обмена

struct CVVoice {
    let id: String
    let name: String
}

enum CVConfig {
    static let sampleRate = 24000.0
    /// Голоса сервера (voices.json) — вшиты при сборке: tools/gen_voices.py → VoicesList.swift.
    static let voices: [CVVoice] = CVVoicesList.all

    /// ~/.local/state/catvoice/mac — настоящий дом (в песочнице NSHomeDirectory() — папка контейнера).
    static let dir: String = {
        var home = NSHomeDirectory()
        if let pw = getpwuid(getuid()), let d = pw.pointee.pw_dir { home = String(cString: d) }
        return home + "/.local/state/catvoice/mac"
    }()

    /// Посредник жив, если обновлял relay.alive не позже 5 с назад.
    static func relayAlive() -> Bool {
        guard let a = try? FileManager.default.attributesOfItem(atPath: dir + "/relay.alive"),
              let m = a[.modificationDate] as? Date else { return false }
        return Date().timeIntervalSince(m) < 5
    }

    /// Голос сервера по идентификатору системы (…mac.voice.<id>); служебный голос говорит рассказчиком.
    static func serverVoice(_ identifier: String) -> String {
        let id = identifier.components(separatedBy: ".").last ?? "human-m"
        if id == "service" { return voices.contains { $0.id == "narrator" } ? "narrator" : "human-m" }
        return voices.contains { $0.id == id } ? id : "human-m"
    }
}

// MARK: - SSML → текст и скорость

enum CVText {
    static func plain(fromSSML ssml: String) -> String {
        var s = ssml.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (k, v) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&amp;", "&")] {
            s = s.replacingOccurrences(of: k, with: v)
        }
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Во сколько раз быстрее обычного просит система: rate="…" у <prosody>. Значения — «150%», «+50%», «1.5»
    /// и слова SSML; всё, что не разобрали, — 1 (обычная скорость). Вложенные <prosody> перемножаются.
    static func speedRatio(fromSSML ssml: String) -> Double {
        guard let re = try? NSRegularExpression(pattern: "<prosody\\b[^>]*\\brate\\s*=\\s*[\"']([^\"']*)[\"']",
                                                options: [.caseInsensitive]) else { return 1 }
        var ratio = 1.0
        let ns = ssml as NSString
        for m in re.matches(in: ssml, range: NSRange(location: 0, length: ns.length)) {
            ratio *= parseRate(ns.substring(with: m.range(at: 1)))
        }
        return ratio
    }

    static func parseRate(_ raw: String) -> Double {
        let v = raw.trimmingCharacters(in: .whitespaces).lowercased()
        let words: [String: Double] = ["x-slow": 0.5, "slow": 0.75, "medium": 1, "default": 1, "fast": 1.5,
                                       "x-fast": 2]
        if let w = words[v] { return w }
        if v.hasSuffix("%"), let n = Double(v.dropLast()) {
            let r = (v.hasPrefix("+") || v.hasPrefix("-")) ? (100 + n) / 100 : n / 100
            return r > 0 ? r : 1
        }
        if let n = Double(v), n > 0 { return n }
        return 1
    }

    /// Скорость для сервера — как у DLL на Windows: целое −10..10 в шкале SAPI, где ±10 — втрое быстрее/медленнее
    /// (каждый шаг — ×3^0,1 ≈ 1,116; так игра на Windows и считает rate SpeakText). Сервер сам решает, как её
    /// применить (--rate-step).
    static func sapiRate(ratio: Double) -> Int {
        guard ratio > 0, ratio.isFinite else { return 0 }
        let r = (10 * log(ratio) / log(3)).rounded()
        return Int(max(-10, min(10, r)))
    }
}

// MARK: - Audio Unit

final class CatVoiceSynthAudioUnit: AVSpeechSynthesisProviderAudioUnit {
    private let format: AVAudioFormat
    private let bus: AUAudioUnitBus
    private var busses: AUAudioUnitBusArray!
    private let cond = NSCondition()
    private var pcm: [Float] = []
    private var readPos = 0
    private var done = true
    private var gen = 0

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        format = AVAudioFormat(standardFormatWithSampleRate: CVConfig.sampleRate, channels: 1)!
        bus = try AUAudioUnitBus(format: format)
        try super.init(componentDescription: componentDescription, options: options)
        busses = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [bus])
    }

    override var outputBusses: AUAudioUnitBusArray { busses }

    override var speechVoices: [AVSpeechSynthesisProviderVoice] {
        get {
            CVConfig.voices.map { v in
                let pv = AVSpeechSynthesisProviderVoice(name: v.name, identifier: v.id,
                                                        primaryLanguages: ["ru-RU"], supportedLanguages: ["ru-RU"])
                pv.version = CVVoicesList.version
                pv.voiceSize = 450_000_000
                return pv
            }
        }
        set {}
    }

    override func synthesizeSpeechRequest(_ request: AVSpeechSynthesisProviderRequest) {
        let ssml = request.ssmlRepresentation
        let voice = CVConfig.serverVoice(request.voice.identifier)
        let text = CVText.plain(fromSSML: ssml)
        let ratio = CVText.speedRatio(fromSSML: ssml)
        let rate = CVText.sapiRate(ratio: ratio)
        NSLog("CatVoice: synth voice=%@ rate=%d (×%.3f) ssml=%@", voice, rate, ratio, ssml)
        cond.lock()
        gen += 1
        let my = gen
        pcm.removeAll(keepingCapacity: true)
        readPos = 0
        done = text.isEmpty
        cond.broadcast()
        cond.unlock()
        if text.isEmpty { return }
        Thread.detachNewThread { [weak self] in self?.fetch(my, voice, text, rate, ssml) }
    }

    override func cancelSpeechRequest() {
        cond.lock()
        gen += 1
        done = true
        pcm.removeAll(keepingCapacity: true)
        readPos = 0
        cond.broadcast()
        cond.unlock()
    }

    private func current(_ my: Int) -> Bool {
        cond.lock(); defer { cond.unlock() }
        return gen == my
    }

    private func finish(_ my: Int) {
        cond.lock()
        if gen == my { done = true }
        cond.broadcast()
        cond.unlock()
    }

    private func fetch(_ my: Int, _ voice: String, _ text: String, _ rate: Int, _ ssml: String) {
        defer { finish(my) }
        let fm = FileManager.default
        let dir = CVConfig.dir
        guard CVConfig.relayAlive() else {
            NSLog("CatVoice: посредник не запущен (%@) — тишина", dir)
            return
        }
        let id = UUID().uuidString
        let req = dir + "/req/" + id, pcmPath = dir + "/out/" + id + ".pcm", endPath = dir + "/out/" + id + ".end"
        defer {
            try? fm.removeItem(atPath: pcmPath)
            try? fm.removeItem(atPath: endPath)
        }
        guard let body = try? JSONSerialization.data(withJSONObject: ["voice": voice, "text": text, "rate": rate,
                                                                     "ssml": String(ssml.prefix(400))]),
              fm.createFile(atPath: req + ".tmp", contents: body),
              (try? fm.moveItem(atPath: req + ".tmp", toPath: req + ".json")) != nil else {
            NSLog("CatVoice: не записать запрос в %@", dir)
            return
        }
        var offset: UInt64 = 0
        var carry = Data()
        var lastProgress = Date()
        let started = Date()
        while true {
            if !current(my) {
                fm.createFile(atPath: req + ".cancel", contents: Data())
                return
            }
            let ended = fm.fileExists(atPath: endPath)   // .end пишется после последнего куска звука
            if let h = FileHandle(forReadingAtPath: pcmPath) {
                h.seek(toFileOffset: offset)
                let chunk = h.readDataToEndOfFile()
                h.closeFile()
                if !chunk.isEmpty {
                    offset += UInt64(chunk.count)
                    lastProgress = Date()
                    carry.append(chunk)
                    let count = carry.count / 2
                    var f = [Float](repeating: 0, count: count)
                    carry.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
                        for i in 0..<count {
                            f[i] = Float(Int16(littleEndian: p.loadUnaligned(fromByteOffset: 2 * i, as: Int16.self))) / 32768
                        }
                    }
                    carry = carry.count % 2 == 1 ? carry.suffix(1) : Data()
                    cond.lock()
                    if gen == my { pcm.append(contentsOf: f) }
                    cond.broadcast()
                    cond.unlock()
                }
            }
            if ended {
                let end = (try? String(contentsOfFile: endPath, encoding: .utf8)) ?? ""
                NSLog("CatVoice: готово за %.2f с: %@", Date().timeIntervalSince(started), end)
                return
            }
            if Date().timeIntervalSince(lastProgress) > 20 {
                NSLog("CatVoice: посредник молчит 20 с — тишина")
                fm.createFile(atPath: req + ".cancel", contents: Data())
                return
            }
            usleep(10_000)
        }
    }

    override var internalRenderBlock: AUInternalRenderBlock {
        return { [unowned self] actionFlags, _, frameCount, _, outputData, _, _ in
            let abl = UnsafeMutableAudioBufferListPointer(outputData)
            guard let raw = abl[0].mData else { return kAudioUnitErr_InvalidParameter }
            let out = raw.assumingMemoryBound(to: Float32.self)
            self.cond.lock()
            // Буфер отдаём всегда полным (как в образце Apple): неполный буфер посреди речи система теряла —
            // щелчок на 0,17 с, ~180 сэмплов пропало (автор 30.11). Синтез быстрее речи — ждём, пока наберётся
            // frameCount сэмплов или придёт конец, но не дольше 30 с; хвост последнего буфера — тишина.
            let want = Int(frameCount)
            let deadline = Date().addingTimeInterval(30)
            while self.pcm.count - self.readPos < want && !self.done {
                if !self.cond.wait(until: deadline) { self.done = true }
            }
            let n = min(want, self.pcm.count - self.readPos)
            if n > 0 {
                self.pcm.withUnsafeBufferPointer { p in
                    for i in 0..<n { out[i] = p[self.readPos + i] }
                }
                self.readPos += n
            }
            for i in max(n, 0)..<want { out[i] = 0 }
            let finished = self.done && self.readPos >= self.pcm.count
            self.cond.unlock()
            abl[0].mDataByteSize = UInt32(want * MemoryLayout<Float32>.size)
            if finished { actionFlags.pointee = .offlineUnitRenderAction_Complete }
            return noErr
        }
    }
}
