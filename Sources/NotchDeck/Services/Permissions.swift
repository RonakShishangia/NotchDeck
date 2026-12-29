@preconcurrency import AVFoundation
import AppKit
import ApplicationServices
import Contacts
import CoreBluetooth
import CoreServices
import EventKit
import Speech

/// What macOS currently allows NotchDeck to do. Every check is silent: none of them shows a prompt.
enum PermissionState: Equatable {
    case granted, denied, notDetermined, appNotRunning

    var label: String {
        switch self {
        case .granted: String(localized: "Allowed")
        case .denied: String(localized: "Not allowed")
        case .notDetermined: String(localized: "Not asked yet")
        case .appNotRunning: String(localized: "App not running")
        }
    }
}

enum PrivacyPane: String {
    case camera = "Privacy_Camera"
    case accessibility = "Privacy_Accessibility"
    case automation = "Privacy_Automation"
    case screenRecording = "Privacy_ScreenCapture"
    case calendars = "Privacy_Calendars"
    case bluetooth = "Privacy_Bluetooth"
    case contacts = "Privacy_Contacts"
    case fullDiskAccess = "Privacy_AllFiles"
    case microphone = "Privacy_Microphone"
    case speechRecognition = "Privacy_SpeechRecognition"

    func open() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(rawValue)") else { return }
        NSWorkspace.shared.open(url)
    }
}

enum Permissions {
    static var camera: PermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    /// Needed only for meetings, which are off unless you turn them on.
    static var calendars: PermissionState {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    /// Needed only for Bluetooth pop-ups, which are off unless you turn them on.
    static var bluetooth: PermissionState {
        switch CBCentralManager.authorization {
        case .allowedAlways: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    /// Needed only for a teleprompter that follows your voice, which is off unless you turn it on.
    static var microphone: PermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    /// Needed only for names on messages, which are off unless you turn them on.
    static var contacts: PermissionState {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    static var speech: PermissionState {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    /// Needed only for Live video in the Home tile, which is off unless you turn it on.
    static var screenRecording: PermissionState {
        CGPreflightScreenCaptureAccess() ? .granted : .notDetermined
    }

    /// Needed only to send media keys to players other than Music and Spotify.
    static var accessibility: PermissionState {
        AXIsProcessTrusted() ? .granted : .notDetermined
    }

    /// Automation (Apple Events) consent for one app, checked without asking the user.
    static func automation(bundleID: String) -> PermissionState {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let descriptor = target.aeDesc else { return .notDetermined }
        let status = AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, false)
        switch Int(status) {
        case Int(noErr): return .granted
        case errAEEventNotPermitted: return .denied
        case procNotFound: return .appNotRunning
        default: return .notDetermined
        }
    }
}
