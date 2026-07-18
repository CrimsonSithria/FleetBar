import Foundation

/// Minimal synchronous process runner. Parsers are pure and take strings,
/// so every command FleetBar runs flows through here.
enum Shell {
    struct Result: Sendable {
        let stdout: String
        let exitCode: Int32
    }

    @discardableResult
    static func run(_ path: String, _ args: [String]) -> Result {
        let proc = Process()
        let out = Pipe()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        proc.standardOutput = out
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
        } catch {
            return Result(stdout: "", exitCode: -1)
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return Result(stdout: String(decoding: data, as: UTF8.self), exitCode: proc.terminationStatus)
    }

    /// Resolve a binary in the standard locations (LaunchAgents have a sparse PATH).
    static func path(_ name: String) -> String {
        for dir in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"] {
            let candidate = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return "/usr/bin/env" // caller passes `name` as first arg in this case
    }
}
