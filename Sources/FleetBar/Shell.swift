import Foundation

/// Minimal synchronous process runner. Parsers are pure and take strings,
/// so every command FleetBar runs flows through here.
enum Shell {
    struct Result: Sendable {
        let stdout: String
        let stderr: String
        let exitCode: Int32
    }

    /// Locale fallback for spawned tools: under launchd there is no LANG/LC_*,
    /// and tmux sanitizes BOTH our tab separators and pane-title state glyphs
    /// (✳/⠐) to underscores in a C locale — silently unparseable output.
    /// Guarantee a UTF-8 locale for children when the parent env lacks one.
    static func childEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let hasLocale = env.keys.contains { $0 == "LANG" || $0.hasPrefix("LC_") }
        if !hasLocale { env["LANG"] = "en_US.UTF-8" }
        return env
    }

    @discardableResult
    static func run(_ path: String, _ args: [String]) -> Result {
        let proc = Process()
        let out = Pipe()
        let err = Pipe()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        proc.environment = childEnvironment()
        proc.standardOutput = out
        proc.standardError = err
        do {
            try proc.run()
        } catch {
            return Result(stdout: "", stderr: String(describing: error), exitCode: -1)
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let edata = err.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return Result(
            stdout: String(decoding: data, as: UTF8.self),
            stderr: String(decoding: edata, as: UTF8.self),
            exitCode: proc.terminationStatus
        )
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
