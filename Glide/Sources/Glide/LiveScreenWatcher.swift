import Foundation

/// Keeps a fresh PNG of the current screen while Geleya is working.
actor LiveScreenWatcher {
    private var latest: CapturedScreen?
    private var loop: Task<Void, Never>?
    private let excludingBundleID: String?

    init(excludingBundleID: String?) {
        self.excludingBundleID = excludingBundleID
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [excludingBundleID] in
            while !Task.isCancelled {
                if let capture = try? await ScreenCapture.captureMainDisplay(excludingBundleID: excludingBundleID) {
                    self.store(capture)
                }
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    func latestFrame() async throws -> CapturedScreen {
        if let latest {
            return latest
        }
        let capture = try await ScreenCapture.captureMainDisplay(excludingBundleID: excludingBundleID)
        latest = capture
        return capture
    }

    func frame(after date: Date) async throws -> CapturedScreen {
        let deadline = Date().addingTimeInterval(0.45)
        while Date() < deadline {
            if let latest, latest.capturedAt >= date {
                return latest
            }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        let capture = try await ScreenCapture.captureMainDisplay(excludingBundleID: excludingBundleID)
        latest = capture
        return capture
    }

    private func store(_ capture: CapturedScreen) {
        latest = capture
    }
}
