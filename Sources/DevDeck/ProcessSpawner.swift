import Darwin
import Foundation

/// Spawns a process in its own process group so cancel can signal the whole tree
/// (zsh wrapper + docker compose / node / browsers), not just the wrapper.
enum ProcessSpawner {
    /// Set once the leader has been reaped; guards against signalling a recycled pgid.
    final class ExitFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var exited: Bool { lock.lock(); defer { lock.unlock() }; return value }
        func set() { lock.lock(); value = true; lock.unlock() }
    }

    struct Handle {
        let pid: pid_t
        let exitFlag: ExitFlag

        /// SIGTERM the whole group, SIGKILL after `grace` seconds if anything survives.
        /// Stops once the leader is reaped (its children may linger; we don't chase a recycled pgid).
        func terminateGroup(grace: TimeInterval = 5) {
            guard !exitFlag.exited else { return }
            kill(-pid, SIGTERM)
            let pgid = pid
            let flag = exitFlag
            DispatchQueue.global().asyncAfter(deadline: .now() + grace) {
                // kill(-pgid, 0) == 0 means some member of the group is still alive.
                if !flag.exited, kill(-pgid, 0) == 0 { kill(-pgid, SIGKILL) }
            }
        }
    }

    enum SpawnError: LocalizedError {
        case failed(Int32, String)
        var errorDescription: String? {
            if case let .failed(code, what) = self { return "\(what) failed: \(String(cString: strerror(code)))" }
            return nil
        }
    }

    /// - onOutput: raw chunks, `isError` = came from stderr. Called on a background queue.
    /// - onExit: exit code (128+signal when killed). Called after both pipes hit EOF.
    static func spawn(
        executable: String,
        arguments: [String],
        environment: [String: String],
        workingDirectory: String,
        onOutput: @escaping (_ data: Data, _ isError: Bool) -> Void,
        onExit: @escaping (_ code: Int32) -> Void
    ) throws -> Handle {
        var outPipe: [Int32] = [0, 0]
        var errPipe: [Int32] = [0, 0]
        guard pipe(&outPipe) == 0 else { throw SpawnError.failed(errno, "pipe") }
        guard pipe(&errPipe) == 0 else { throw SpawnError.failed(errno, "pipe") }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, outPipe[1], 1)
        posix_spawn_file_actions_adddup2(&actions, errPipe[1], 2)
        posix_spawn_file_actions_addchdir_np(&actions, workingDirectory)

        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        var defaultSignals = sigset_t()
        sigfillset(&defaultSignals)
        var emptyMask = sigset_t()
        sigemptyset(&emptyMask)
        posix_spawnattr_setsigdefault(&attr, &defaultSignals)
        posix_spawnattr_setsigmask(&attr, &emptyMask)
        // SETSID: new session (=> new process group, pgid == pid) with no controlling tty, so
        // `zsh -i` never blocks on SIGTTOU/SIGTTIN when DevDeck itself was started from a terminal.
        let flags = POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT
        posix_spawnattr_setflags(&attr, Int16(flags))

        let argv = [executable] + arguments
        let envp = environment.map { "\($0.key)=\($0.value)" }

        var pid: pid_t = 0
        let rc = withCStringArray(argv) { cArgv in
            withCStringArray(envp) { cEnv in
                posix_spawn(&pid, executable, &actions, &attr, cArgv, cEnv)
            }
        }
        close(outPipe[1])
        close(errPipe[1])
        guard rc == 0 else {
            close(outPipe[0]); close(errPipe[0])
            throw SpawnError.failed(rc, "spawn \(executable)")
        }

        let group = DispatchGroup()
        var exitCode: Int32 = -1
        let exitFlag = ExitFlag()
        var handles: [FileHandle] = []

        for (fd, isError) in [(outPipe[0], false), (errPipe[0], true)] {
            group.enter()
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            handles.append(handle)
            handle.readabilityHandler = { h in
                let data = h.availableData
                if data.isEmpty {
                    h.readabilityHandler = nil
                    group.leave()
                } else {
                    onOutput(data, isError)
                }
            }
        }

        group.enter()
        let childPid = pid
        DispatchQueue.global(qos: .utility).async {
            var status: Int32 = 0
            while waitpid(childPid, &status, 0) == -1 && errno == EINTR {}
            let sig = status & 0x7f
            exitCode = sig == 0 ? (status >> 8) & 0xff : 128 + sig
            exitFlag.set()
            group.leave()
        }

        // Capturing `handles` keeps the pipe FileHandles (and their fds) alive until both hit EOF.
        group.notify(queue: .global()) { [handles] in
            _ = handles
            onExit(exitCode)
        }
        return Handle(pid: pid, exitFlag: exitFlag)
    }

    private static func withCStringArray<R>(_ strings: [String], _ body: (UnsafePointer<UnsafeMutablePointer<CChar>?>) -> R) -> R {
        var cStrings: [UnsafeMutablePointer<CChar>?] = strings.map { strdup($0) }
        cStrings.append(nil)
        defer { cStrings.forEach { free($0) } }
        return cStrings.withUnsafeBufferPointer { body($0.baseAddress!) }
    }
}
