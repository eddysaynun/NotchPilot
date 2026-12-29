import AppKit
import PilotCore

struct SoundLibrary {
    static let system = ["Pop", "Glass", "Tink", "Ping", "Purr", "Submarine", "Basso",
                         "Blow", "Bottle", "Frog", "Funk", "Hero", "Morse", "Sosumi"]
    static let personal = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Sounds", isDirectory: true)
    static let personalPrefix = "local:"
    private static let formats = ["wav", "aif", "aiff", "caf", "mp3", "m4a"]

    static func files(in folder: URL = personal) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { localFile($0, in: folder) != nil }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private static func localFile(_ filename: String, in folder: URL) -> URL? {
        guard !filename.hasPrefix("."), !filename.contains("/"), !filename.contains("\0"),
              formats.contains((filename as NSString).pathExtension.lowercased()) else { return nil }
        let url = folder.appendingPathComponent(filename)
        guard let info = try? FileManager.default.attributesOfItem(atPath: url.path),
              info[.type] as? FileAttributeType == .typeRegular,
              let size = info[.size] as? Int, (1...8 * 1024 * 1024).contains(size) else { return nil }
        return url
    }

    static func load(_ id: String, in folder: URL = personal) -> NSSound? {
        if let tone = PilotTone.allCases.first(where: { $0.id == id }) {
            let bundle = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
            guard let url = bundle.url(forResource: tone.rawValue, withExtension: "wav", subdirectory: "Sounds") else { return nil }
            return NSSound(contentsOf: url, byReference: false)
        }
        if system.contains(id) {
            let url = URL(fileURLWithPath: "/System/Library/Sounds/").appendingPathComponent(id + ".aiff")
            return NSSound(contentsOf: url, byReference: false)
        }
        guard id.hasPrefix(personalPrefix),
              let url = localFile(String(id.dropFirst(personalPrefix.count)), in: folder),
              let sound = NSSound(contentsOf: url, byReference: false),
              sound.duration > 0, sound.duration <= 10 else { return nil }
        return sound
    }
}

// NSSound(named:) shares a global cache. Keep playback and volume local to this app.
final class AlertPlayer: NSObject, ObservableObject, NSSoundDelegate {
    enum Source: Equatable {
        case task, approval, preview(UUID)
    }

    @Published private(set) var source: Source?
    private var current: NSSound?

    func stop() {
        current?.delegate = nil
        current?.stop()
        current = nil
        if source != nil { source = nil }
    }

    func stopPreview() {
        if case .preview = source { stop() }
    }

    func sound(_ sound: NSSound, didFinishPlaying finishedPlaying: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard self?.current === sound else { return }
            self?.current = nil
            self?.source = nil
        }
    }

    func adjustVolume(_ value: Double) {
        if value <= 0 { stop() }
        else { current?.volume = Float(min(value, 1)) }
    }

    @discardableResult
    func play(_ name: String?, volume: Double, source: Source = .task) -> Bool {
        guard let name, volume > 0 else { return false }
        // An approval has a short deadline. Do not cut it off with a simultaneous task sound.
        if source == .task, self.source == .approval, current?.isPlaying == true { return false }
        stop()
        if !start(name, volume: volume) {
            if case .preview = source { return false }
            guard name != "Pop", start("Pop", volume: volume) else { return false }
        }
        self.source = source
        return true
    }

    private func start(_ name: String, volume: Double) -> Bool {
        guard let sound = SoundLibrary.load(name) else { return false }
        sound.delegate = self
        sound.volume = Float(min(volume, 1))
        guard sound.play() else { return false }
        current = sound
        return true
    }
}
