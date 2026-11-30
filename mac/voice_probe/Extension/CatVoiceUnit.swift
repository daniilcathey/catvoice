// Голоса CatVoice для macOS: расширение Speech Synthesis Provider — тонкий клиент, как CatVoiceEngine.dll на Windows.
// Текст из запроса системы уходит на сервер CatVoice (catvoice_server.py, TCP 127.0.0.1:47231 — тот же протокол,
// что у DLL под Wine: 4 байта длины + JSON с ключом «auth»; ответ — кадры «вид + 4 байта длины + данные»,
// A — PCM s16le 24 000 Гц моно, E — конец, X — ошибка). Звук отдаётся системе по мере прихода.
// Сервер не отвечает — фраза заканчивается тишиной, расширение не падает.
import AVFoundation
import CoreAudioKit
import Darwin

@objc(CVPAudioUnitFactory)
public class AudioUnitFactory: NSObject, AUAudioUnitFactory {
    var unit: AUAudioUnit?

    public func beginRequest(with context: NSExtensionContext) {}

    public func createAudioUnit(with componentDescription: AudioComponentDescription) throws -> AUAudioUnit {
        NSLog("CatVoice: createAudioUnit")
        do {
            let u = try CatVoiceSynthAudioUnit(componentDescription: componentDescription, options: [])
            NSLog("CatVoice: AU создан, %.0f Гц", CVConfig.sampleRate)
            unit = u
            return u
        } catch {
            NSLog("CatVoice: AU не создан: %@", "\(error)")
            throw error
        }
    }
}

// MARK: - Голоса и ключ

struct CVVoice {
    let id: String
    let name: String
}

enum CVConfig {
    static let port: UInt16 = 47231
    #if CV_SR22050
    static let sampleRate = 22050.0   // проба: частота голоса-тона шага 1 (звук сервера тогда звучит выше — только для проверки)
    #else
    static let sampleRate = 24000.0
    #endif
    static let order = ["human", "dwarf", "nightelf", "gnome", "orc", "scourge", "tauren", "troll", "narrator"]

    /// voices.json сервера (id → {name, sex, ref}), положен в расширение при сборке.
    static let voices: [CVVoice] = {
        guard let url = Bundle(for: CatVoiceSynthAudioUnit.self).url(forResource: "voices", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            NSLog("CatVoice: voices.json не прочитан")
            return []
        }
        func rank(_ id: String) -> Int { order.firstIndex { id.hasPrefix($0) } ?? order.count }
        return obj.keys.sorted { (rank($0), $0) < (rank($1), $1) }.compactMap { id in
            guard let v = obj[id] as? [String: Any], let name = v["name"] as? String else { return nil }
            return CVVoice(id: id, name: name)
        }
    }()

    /// Ключ запросов сервера: ~/.local/state/catvoice/auth.key (чтение разрешено исключением песочницы),
    /// запасной путь — папка контейнера расширения.
    static func authKey() -> String? {
        var paths: [String] = []
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            paths.append(String(cString: dir) + "/.local/state/catvoice/auth.key")
        }
        paths.append(NSHomeDirectory() + "/auth.key")
        for p in paths {
            if let s = try? String(contentsOfFile: p, encoding: .ascii) {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { return t }
            }
        }
        NSLog("CatVoice: нет ключа auth.key (%@)", paths.joined(separator: ", "))
        return nil
    }
}

// MARK: - SSML → текст

enum CVText {
    static func plain(fromSSML ssml: String) -> String {
        var s = ssml.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (k, v) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&amp;", "&")] {
            s = s.replacingOccurrences(of: k, with: v)
        }
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - TCP 127.0.0.1

final class CVClient {
    private var fd: Int32 = -1
    private let lock = NSLock()

    func connect() -> Bool {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        guard s >= 0 else { return false }
        var one: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: 30, tv_usec: 0)
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = CVConfig.port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if r != 0 {
            NSLog("CatVoice: сервер не отвечает (connect errno %d)", errno)
            Darwin.close(s)
            return false
        }
        lock.lock(); fd = s; lock.unlock()
        return true
    }

    func sendAll(_ data: Data) -> Bool {
        lock.lock(); let s = fd; lock.unlock()
        guard s >= 0 else { return false }
        return data.withUnsafeBytes { (p: UnsafeRawBufferPointer) -> Bool in
            var off = 0
            while off < p.count {
                let n = send(s, p.baseAddress! + off, p.count - off, 0)
                if n <= 0 { return false }
                off += n
            }
            return true
        }
    }

    func readExact(_ count: Int) -> Data? {
        lock.lock(); let s = fd; lock.unlock()
        guard s >= 0 else { return nil }
        var out = Data(count: count)
        var off = 0
        let ok = out.withUnsafeMutableBytes { (p: UnsafeMutableRawBufferPointer) -> Bool in
            while off < count {
                let n = recv(s, p.baseAddress! + off, count - off, 0)
                if n <= 0 { return false }
                off += n
            }
            return true
        }
        return ok ? out : nil
    }

    /// Отмена из другого потока: recv в потоке запроса сразу вернёт ошибку.
    func cancel() {
        lock.lock(); let s = fd; lock.unlock()
        if s >= 0 { shutdown(s, SHUT_RDWR) }
    }

    func close() {
        lock.lock(); let s = fd; fd = -1; lock.unlock()
        if s >= 0 { Darwin.close(s) }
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
    private var client: CVClient?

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
            let list = CVConfig.voices.map { v -> AVSpeechSynthesisProviderVoice in
                #if CV_ASCII   // проба: латинские имена, размер и версия как у голоса-тона шага 1
                let pv = AVSpeechSynthesisProviderVoice(name: "CatVoice " + v.id, identifier: v.id,
                                                        primaryLanguages: ["ru-RU"], supportedLanguages: ["ru-RU"])
                pv.version = "1.0"
                pv.voiceSize = 1_000_000
                #else
                let pv = AVSpeechSynthesisProviderVoice(name: v.name, identifier: v.id,
                                                        primaryLanguages: ["ru-RU"], supportedLanguages: ["ru-RU"])
                pv.version = "0.2.0"
                pv.voiceSize = 450_000_000
                #endif
                return pv
            }
            NSLog("CatVoice: speechVoices %d", list.count)
            return list
        }
        set {}
    }

    override func synthesizeSpeechRequest(_ request: AVSpeechSynthesisProviderRequest) {
        let ssml = request.ssmlRepresentation
        let voice = request.voice.identifier.components(separatedBy: ".").last ?? "human-m"
        let text = CVText.plain(fromSSML: ssml)
        NSLog("CatVoice: synth voice=%@ (%@) ssml=%@", voice, request.voice.identifier, ssml)
        let c = CVClient()
        cond.lock()
        gen += 1
        let my = gen
        client?.cancel()
        client = c
        pcm.removeAll(keepingCapacity: true)
        readPos = 0
        done = text.isEmpty
        cond.broadcast()
        cond.unlock()
        if text.isEmpty { return }
        Thread.detachNewThread { [weak self] in self?.fetch(c, my, voice, text) }
    }

    override func cancelSpeechRequest() {
        cond.lock()
        gen += 1
        done = true
        pcm.removeAll(keepingCapacity: true)
        readPos = 0
        client?.cancel()
        client = nil
        cond.broadcast()
        cond.unlock()
    }

    private func finish(_ my: Int) {
        cond.lock()
        if gen == my { done = true }
        cond.broadcast()
        cond.unlock()
    }

    private func fetch(_ c: CVClient, _ my: Int, _ voice: String, _ text: String) {
        defer { c.close(); finish(my) }
        guard c.connect() else { return }
        var req: [String: Any] = ["op": "speak", "id": my, "voice": voice, "text": text, "rate": 0]
        if let key = CVConfig.authKey() { req["auth"] = key }
        guard let body = try? JSONSerialization.data(withJSONObject: req) else { return }
        var len = UInt32(body.count).littleEndian
        var packet = Data(bytes: &len, count: 4)
        packet.append(body)
        guard c.sendAll(packet) else { return }
        while true {
            guard let head = c.readExact(5) else { return }
            let kind = head[head.startIndex]
            let n = head.subdata(in: (head.startIndex + 1)..<(head.startIndex + 5)).withUnsafeBytes {
                Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)))
            }
            guard n >= 0, n <= 32 * 1024 * 1024, let payload = n > 0 ? c.readExact(n) : Data() else { return }
            switch kind {
            case UInt8(ascii: "A"):
                let count = payload.count / 2
                var f = [Float](repeating: 0, count: count)
                payload.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
                    for i in 0..<count {
                        f[i] = Float(Int16(littleEndian: p.loadUnaligned(fromByteOffset: 2 * i, as: Int16.self))) / 32768
                    }
                }
                cond.lock()
                if gen == my { pcm.append(contentsOf: f) }
                cond.broadcast()
                cond.unlock()
            case UInt8(ascii: "E"):
                NSLog("CatVoice: готово %@", String(data: payload, encoding: .utf8) ?? "")
                return
            case UInt8(ascii: "X"):
                NSLog("CatVoice: ошибка сервера %@", String(data: payload, encoding: .utf8) ?? "")
                return
            default:
                continue
            }
        }
    }

    override var internalRenderBlock: AUInternalRenderBlock {
        return { [unowned self] actionFlags, _, frameCount, _, outputData, _, _ in
            let abl = UnsafeMutableAudioBufferListPointer(outputData)
            guard let raw = abl[0].mData else { return kAudioUnitErr_InvalidParameter }
            let out = raw.assumingMemoryBound(to: Float32.self)
            self.cond.lock()
            // Синтез быстрее речи; ждём первый кусок (или конец), но не дольше 30 с.
            let deadline = Date().addingTimeInterval(30)
            while self.pcm.count == self.readPos && !self.done {
                if !self.cond.wait(until: deadline) { self.done = true }
            }
            let n = min(Int(frameCount), self.pcm.count - self.readPos)
            if n > 0 {
                self.pcm.withUnsafeBufferPointer { p in
                    for i in 0..<n { out[i] = p[self.readPos + i] }
                }
                self.readPos += n
            }
            let finished = self.done && self.readPos >= self.pcm.count
            self.cond.unlock()
            abl[0].mDataByteSize = UInt32(n * MemoryLayout<Float32>.size)
            if finished { actionFlags.pointee = .offlineUnitRenderAction_Complete }
            return noErr
        }
    }
}
