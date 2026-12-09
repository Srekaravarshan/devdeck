import Foundation

/// Captures the environment of an interactive login shell once (so ~/.zprofile AND ~/.zshrc run:
/// brew shellenv, nvm, pyenv, ...). Commands then run via a fast non-interactive `zsh -c` with it.
/// An app launched from Finder/Dock only gets launchd's minimal PATH, so this is required.
final class ShellEnvironment {
    static let shared = ShellEnvironment()

    let shell: String
    private(set) var variables: [String: String]
    private(set) var captureError: String?

    private init() {
        shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        variables = ProcessInfo.processInfo.environment
    }

    /// Blocking; call off the main thread. Safe to call again to refresh.
    func capture(timeout: TimeInterval = 15) {
        let marker = "__DEVDECK_ENV_BEGIN__"
        var output = Data()
        let lock = NSLock()
        let done = DispatchSemaphore(value: 0)
        var exitCode: Int32 = -1

        do {
            _ = try ProcessSpawner.spawn(
                executable: shell,
                arguments: ["-ilc", "printf '\(marker)\\0'; /usr/bin/env -0"],
                environment: ProcessInfo.processInfo.environment.merging(["TERM": "dumb"]) { $1 },
                workingDirectory: NSHomeDirectory(),
                onOutput: { data, isError in
                    guard !isError else { return }
                    lock.lock(); output.append(data); lock.unlock()
                },
                onExit: { code in exitCode = code; done.signal() }
            )
        } catch {
            captureError = error.localizedDescription
            applyFallback()
            return
        }

        if done.wait(timeout: .now() + timeout) == .timedOut {
            captureError = "Login shell did not finish within \(Int(timeout))s"
            applyFallback()
            return
        }

        let parts = output.split(separator: 0, omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
        guard let start = parts.firstIndex(where: { $0.hasSuffix(marker) }) else {
            captureError = "Could not parse login shell env (exit \(exitCode))"
            applyFallback()
            return
        }
        var env: [String: String] = [:]
        for entry in parts[(start + 1)...] {
            guard let eq = entry.firstIndex(of: "=") else { continue }
            env[String(entry[..<eq])] = String(entry[entry.index(after: eq)...])
        }
        for key in ["PWD", "OLDPWD", "SHLVL", "_", "TERM_SESSION_ID", "TERM_PROGRAM"] { env.removeValue(forKey: key) }
        env["TERM"] = "dumb"
        variables = env
        captureError = nil
    }

    private func applyFallback() {
        var env = ProcessInfo.processInfo.environment
        let extra = ["/opt/homebrew/bin", "/usr/local/bin", "\(NSHomeDirectory())/.local/bin"]
        env["PATH"] = (extra + [env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":")
        env["TERM"] = "dumb"
        variables = env
    }
}
