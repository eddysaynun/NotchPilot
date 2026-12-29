import AppKit
import PilotCore

if CommandLine.arguments.dropFirst().first == "--hook" {
    let bridge = Bridge()
    var data = Data()
    while data.count <= bridge.maxBytes {
        guard let chunk = try? FileHandle.standardInput.read(upToCount: 16384), !chunk.isEmpty else { break }
        data.append(chunk)
    }
    if let name = CommandLine.arguments.last, let agent = Agent(rawValue: name),
       let result = bridge.request(agent: agent, bytes: data), !result.isEmpty {
        FileHandle.standardOutput.write(result)
    }
    exit(0)
}

let app = NSApplication.shared
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--preview" {
    try MainActor.assumeIsolated { try preview(URL(fileURLWithPath: CommandLine.arguments[2])) }
    exit(0)
}
let lockURL = FileManager.default.temporaryDirectory.appendingPathComponent("notch-pilot.lock")
let lockFD = open(lockURL.path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
guard lockFD >= 0 && flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { exit(0) }
let controller = Controller()
app.setActivationPolicy(.accessory)
app.delegate = controller
app.run()
