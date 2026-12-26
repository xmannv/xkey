import Cocoa
import Carbon
import IOKit

struct SecureInputObservation: Equatable, Sendable {
    let isEnabled: Bool
    let holderPID: pid_t
    let holderAppName: String

    static let inactive = SecureInputObservation(isEnabled: false,
                                                 holderPID: 0,
                                                 holderAppName: "Unknown")

    var statePID: pid_t {
        guard isEnabled else { return 0 }
        return holderPID == 0 ? -1 : holderPID
    }

    nonisolated static func == (
        lhs: SecureInputObservation,
        rhs: SecureInputObservation
    ) -> Bool {
        lhs.isEnabled == rhs.isEnabled
            && lhs.holderPID == rhs.holderPID
            && lhs.holderAppName == rhs.holderAppName
    }
}

protocol SecureInputDetecting {
    var observation: SecureInputObservation { get }
}

final class SystemSecureInputDetector: SecureInputDetecting {
    var observation: SecureInputObservation {
        let isEnabled = IsSecureEventInputEnabled()
        guard isEnabled else { return .inactive }

        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        guard root != IO_OBJECT_NULL else {
            return SecureInputObservation(isEnabled: true,
                                          holderPID: -1,
                                          holderAppName: "Unknown")
        }
        defer { IOObjectRelease(root) }

        guard let value = IORegistryEntryCreateCFProperty(
            root,
            "IOConsoleUsers" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue(),
        let users = value as? [[String: Any]]
        else {
            return SecureInputObservation(isEnabled: true,
                                          holderPID: -1,
                                          holderAppName: "Unknown")
        }

        for user in users {
            guard user["kCGSSessionOnConsoleKey"] as? Bool == true,
                  let value = user["kCGSSessionSecureInputPID"] as? Int,
                  value != 0
            else { continue }

            let pid = pid_t(value)
            let app = NSRunningApplication(processIdentifier: pid)
            return SecureInputObservation(
                isEnabled: true,
                holderPID: pid,
                holderAppName: app?.localizedName ?? app?.bundleIdentifier ?? "PID \(pid)"
            )
        }

        return SecureInputObservation(isEnabled: true,
                                      holderPID: -1,
                                      holderAppName: "Unknown")
    }

    /// Name of a running headless browser that may be the real holder, or nil.
    ///
    /// macOS reports the frontmost app as the holder even when a background process turned
    /// Secure Input on, and no public API names the caller. Measured: Playwright's
    /// chrome-headless-shell turns it on for every focused password field, reported as the
    /// terminal in front. Presence is a hint, not proof, so callers must word it as one.
    /// Lists every process (~4ms for 1400), so call it per warning, never per keystroke.
    static func backgroundBrowserSuspect() -> String? {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let paths = pids.prefix(max(count, 0)).lazy.compactMap { pid -> String? in
            proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
        }
        return headlessBrowserName(inExecutablePaths: paths)
    }

    static func headlessBrowserName<S: Sequence>(inExecutablePaths paths: S) -> String?
    where S.Element == String {
        for path in paths {
            let name = (path as NSString).lastPathComponent
            // "chrome-headless-shell" today, "headless_shell" in older Playwright builds.
            if name.contains("headless-shell") || name.contains("headless_shell") { return name }
        }
        return nil
    }

    static var isXKeyIMSelectedInputSource: Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
        else { return false }
        let identifier = Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
        return identifier.hasPrefix("com.codetay.inputmethod.XKey")
    }
}
