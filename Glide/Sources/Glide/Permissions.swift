import ApplicationServices
import AVFoundation
import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit
import Speech

enum PermissionState: String {
    case granted
    case denied
    case notDetermined
    case restartRequired
}

struct PermissionSnapshot: Equatable {
    var screenRecording: PermissionState
    var accessibility: PermissionState
    var microphone: PermissionState
    var speech: PermissionState

    var canSeeScreen: Bool { screenRecording == .granted }
    var canControlMac: Bool { accessibility == .granted }
    var needsRestart: Bool {
        screenRecording == .restartRequired || accessibility == .restartRequired
    }
}

enum Permissions {
    static func snapshot(
        screenRecordingRequested: Bool,
        accessibilityRequested: Bool
    ) async -> PermissionSnapshot {
        let screenUsable = await screenRecordingIsUsable(probeCapture: screenRecordingRequested)
        let accessibilityTrusted = AXIsProcessTrusted()
        return PermissionSnapshot(
            screenRecording: screenUsable ? .granted : (screenRecordingRequested ? .restartRequired : .notDetermined),
            accessibility: accessibilityTrusted ? .granted : (accessibilityRequested ? .restartRequired : .notDetermined),
            microphone: microphoneState(),
            speech: speechState()
        )
    }

    static func screenRecordingIsUsable(probeCapture: Bool) async -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        guard probeCapture else { return false }
        do {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            return true
        } catch {
            return false
        }
    }

    static func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        openPrivacyPane("Privacy_ScreenCapture")
    }

    static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openPrivacyPane("Privacy_Accessibility")
    }

    static func requestMicrophone() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    static func requestSpeech() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    static func relaunch() {
        let path = Bundle.main.bundleURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: path, configuration: configuration) { _, _ in
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }

    static func openPrivacyPane(_ anchor: String) {
        let candidates = [
            "x-apple.systempreferences:com.apple.preference.security?\(anchor)",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)",
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    private static func microphoneState() -> PermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        default: return .notDetermined
        }
    }

    private static func speechState() -> PermissionState {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        default: return .notDetermined
        }
    }
}
