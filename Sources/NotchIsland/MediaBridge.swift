import Foundation

/// perl 헬퍼 프로세스와 JSON 줄 단위로 주고받는다.
final class MediaBridge {
    struct State: Decodable {
        var playing: Bool
        var bundle: String?
        var parent: String?
        var app: String?
        var title: String?
        var artist: String?
        var album: String?
        var duration: Double?
        var elapsed: Double?
        var rate: Double?
        var timestamp: Double?
        var art: String?
    }

    enum Command: Int {
        case play = 0, pause = 1, toggle = 2, next = 4, previous = 5
    }

    var onState: ((State) -> Void)?
    var onArtwork: ((_ hash: String, _ data: Data) -> Void)?

    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var stopped = false
    private var failures = 0

    private struct Kind: Decodable { var type: String }
    private struct Art: Decodable { var art: String; var data: Data }

    func start() {
        guard let script = Bundle.main.path(forResource: "bridge", ofType: "pl"),
              let lib = Bundle.main.path(forResource: "libMediaBridge", ofType: "dylib") else {
            NSLog("NotchIsland: helper missing from bundle")
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [script, lib]
        let stdin = Pipe(), stdout = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        buffer.removeAll()

        stdout.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            if chunk.isEmpty { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.consume(chunk) }
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.restart() }
        }
        do {
            try p.run()
            process = p
            input = stdin.fileHandleForWriting
        } catch {
            NSLog("NotchIsland: helper failed to launch: \(error)")
            restart()
        }
    }

    func stop() {
        stopped = true
        try? input?.close()
        process?.terminate()
    }

    func send(_ command: Command) { write("cmd \(command.rawValue)") }
    func seek(to seconds: Double) { write(String(format: "seek %.3f", seconds)) }

    private func write(_ line: String) {
        try? input?.write(contentsOf: Data((line + "\n").utf8))
    }

    private func restart() {
        guard !stopped else { return }
        failures += 1
        let delay = min(pow(2, Double(failures)), 30)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.stopped else { return }
            self.start()
        }
    }

    private func consume(_ chunk: Data) {
        buffer.append(chunk)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = Data(buffer[buffer.startIndex..<nl])
            buffer = Data(buffer[(nl + 1)...])
            handle(line)
        }
    }

    private func handle(_ line: Data) {
        let decoder = JSONDecoder()
        guard let kind = try? decoder.decode(Kind.self, from: line) else { return }
        switch kind.type {
        case "state":
            failures = 0
            if let s = try? decoder.decode(State.self, from: line) { onState?(s) }
        case "art":
            if let a = try? decoder.decode(Art.self, from: line) { onArtwork?(a.art, a.data) }
        default:
            NSLog("NotchIsland: helper said %@", String(decoding: line, as: UTF8.self))
        }
    }
}
