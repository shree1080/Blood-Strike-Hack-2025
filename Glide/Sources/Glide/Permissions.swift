import ApplicationServices
import AVFoundation
import AppKit
import CoreGraphics
import Foundation
import Speech

enum PermissionState: String {
    case granted
    case denied
    case notDetermined
}

struct PermissionSnapshot: Equatable {
    var screenRecording: PermissionState
    var accessibility: PermissionState
    var microphone: PermissionState
    var speech: PermissionState

    var canSeeScreen: Bool { screenRecording == .granted }
    var canControlMac: Bool { accessibility == .granted }
}

enum Permissions {
    static func snapshot() -> PermissionSnapshot {
        PermissionSnapshot(
            screenRecording: CGPreflightScreenCaptureAccess() ? .granted : .notDetermined,
            accessibility: AXIsProcessTrusted() ? .granted : .notDetermined,
            microphone: microphoneState(),
            speech: speechState()
        )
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

    static func openPrivacyPane(_ anchor: String) {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
        if let url {
            NSWorkspace.shared.open(url)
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
