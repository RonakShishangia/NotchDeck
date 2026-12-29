import Darwin
import Foundation
import Security

/// Who is on the other end of a socket. The app and its hook each check that the other is the one in the same bundle.
public enum AgentPeer {
    /// Another executable next to this one.
    public static func sibling(_ name: String) -> URL? {
        Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().appending(path: name)
    }

    /// Whether the process at the other end belongs to this user and is running exactly the signed code in `executable`.
    public static func isRunning(_ executable: URL, on descriptor: Int32) -> Bool {
        verifiedToken(running: executable, on: descriptor) != nil
    }

    /// The audit token of whoever used the other end last. It changes when a process turns into another program.
    public static func token(on descriptor: Int32) -> Data? {
        var token = audit_token_t()
        var size = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0 else { return nil }
        return withUnsafeBytes(of: &token) { Data($0) }
    }

    /// The other end's audit token, if `isRunning` holds for it.
    public static func verifiedToken(running executable: URL, on descriptor: Int32) -> Data? {
        var user = uid_t()
        var group = gid_t()
        guard getpeereid(descriptor, &user, &group) == 0, user == getuid() else { return nil }

        // The audit token identifies the process itself. A process ID could have been reused.
        guard let tokenData = token(on: descriptor) else { return nil }
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: tokenData] as CFDictionary, [], &code) == errSecSuccess,
            let code, SecCodeCheckValidity(code, [], nil) == errSecSuccess
        else { return nil }
        var running: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &running) == errSecSuccess, let running, let peer = hash(of: running) else { return nil }

        // Hashing every file in the bundle would be slow, and only the executable's identity matters here.
        let flags = SecCSFlags(rawValue: kSecCSDoNotValidateResources)
        var bundled: SecStaticCode?
        guard SecStaticCodeCreateWithPath(executable as CFURL, [], &bundled) == errSecSuccess, let bundled,
            SecStaticCodeCheckValidity(bundled, flags, nil) == errSecSuccess
        else { return nil }
        return hash(of: bundled) == peer ? tokenData : nil
    }

    private static func hash(of code: SecStaticCode) -> Data? {
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, [], &info) == errSecSuccess else { return nil }
        return (info as? [CFString: Any])?[kSecCodeInfoUnique] as? Data
    }
}
