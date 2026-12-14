import Foundation
import Security

/// DevDeck's API secrets, one file each in `~/.config/devdeck/secrets/` (folder 0700, files 0600),
/// like `aws.env`. They used to live in the Keychain, whose prompts can't use Touch ID.
enum SecretFile {
    /// Tests point this at a temporary folder.
    static var directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/devdeck/secrets", isDirectory: true)

    static func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    static func read(_ name: String) -> String? {
        guard let d = try? Data(contentsOf: url(name)),
              let s = String(data: d, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !s.isEmpty else { return nil }
        return s
    }

    static func exists(_ name: String) -> Bool { read(name) != nil }

    /// Writes through a 0600 temp file in the same folder, then renames it into place.
    @discardableResult
    static func write(_ value: String, name: String) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            let tmp = directory.appendingPathComponent(".\(name).\(UUID().uuidString).tmp")
            guard fm.createFile(atPath: tmp.path, contents: Data(value.utf8), attributes: [.posixPermissions: 0o600]) else { return false }
            if rename(tmp.path, url(name).path) != 0 { try? fm.removeItem(at: tmp); return false }
            return true
        } catch { return false }
    }

    static func delete(_ name: String) { try? FileManager.default.removeItem(at: url(name)) }

    /// Value from the file; if there is none yet, moves the old Keychain item into the file (one last prompt),
    /// then deletes the Keychain copy.
    static func readMigrating(_ name: String, service: String, account: String) -> String? {
        if let v = read(name) { return v }
        // Snapshot runs never touch the Keychain (a prompt would block the shot).
        guard ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] == nil else { return nil }
        guard let v = LegacyKeychain.read(service: service, account: account) else { return nil }
        if write(v, name: name) { LegacyKeychain.delete(service: service, account: account) }
        return v
    }

    /// True when the file holds a value or an old Keychain item is still waiting to move (checked without a prompt).
    static func existsMigrating(_ name: String, service: String, account: String) -> Bool {
        exists(name) || (ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] == nil && LegacyKeychain.exists(service: service, account: account))
    }
}

/// The Keychain items older builds wrote; only read once to move them into files.
enum LegacyKeychain {
    static func read(service: String, account: String) -> String? {
        var out: CFTypeRef?
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func exists(service: String, account: String) -> Bool {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecUseAuthenticationUI as String: kSecUseAuthenticationUISkip]
        let s = SecItemCopyMatching(q as CFDictionary, nil)
        return s == errSecSuccess || s == errSecInteractionNotAllowed
    }

    static func delete(service: String, account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}
