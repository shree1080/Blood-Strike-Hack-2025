import AppKit
import Foundation
import GlideCore

struct LogEntry: Identifiable, Equatable {
    let id = UUID()
    var text: String
}

struct PendingConfirmation: Equatable {
    var call: FunctionCall
    var prompt: String
}

@MainActor
final class AppModel: ObservableObject {
    @Published var draft = ""
    @Published var mode: GlideMode = .act
    @Published var phase: SessionPhase = .idle
    @Published var status = "Ask Geleya to guide you or do a task on this Mac."
    @Published var log: [LogEntry] = []
    @Published var annotations: [Annotation] = []
    @Published var ghostCursor: CGPoint?
    @Published var pendingConfirmation: PendingConfirmation?
    @Published var permissions = PermissionSnapshot(
        screenRecording: .notDetermined,
        accessibility: .notDetermined,
        microphone: .notDetermined,
        speech: .notDetermined
    )
    @Published var apiKeyDraft = ""
    @Published var hasAPIKey = KeychainStore.loadAPIKey() != nil
    @Published var selectedModel: GlideModel = .hydrogen
    @Published var speakReplies = true
    @Published var cursorSpeed = 1.25
    @Published var showSettings = false
    @Published var showOnboarding = KeychainStore.loadAPIKey() == nil
    @Published var lastReply = ""

    let speech = SpeechController()
    let input = InputSynthesizer()
    let overlay = OverlayController()
    let gemini = GeminiClient()
    private let screenWatcher = LiveScreenWatcher(excludingBundleID: Bundle.main.bundleIdentifier)

    private var sessionTask: Task<Void, Never>?
    private var permissionRefreshTask: Task<Void, Never>?
    private var screenRecordingRequested = false
    private var accessibilityRequested = false
    private var permissionObserver: NSObjectProtocol?
    private var confirmationContinuation: CheckedContinuation<Bool, Never>?
    private var interactionID: String?
    private var activeGoal = ""
    private var queuedFollowUp: String?
    private var userInterrupted = false
    private let maxSteps = 28
    private var lastSynthesisEnded = Date.distantPast

    init() {
        speech.onPartial = { [weak self] text in
            self?.draft = text
            self?.status = "Listening…"
        }
        speech.onFinal = { [weak self] text in
            self?.draft = text
            self?.submit(text)
        }
        overlay.bind(model: self)
        permissionObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshPermissionsSoon()
            }
        }
        refreshPermissionsSoon()
    }

    var isBusy: Bool {
        switch phase {
        case .thinking, .acting, .confirming, .listening:
            return true
        default:
            return false
        }
    }

    func refreshPermissions() {
        refreshPermissionsSoon()
    }

    func refreshPermissionsSoon() {
        permissionRefreshTask?.cancel()
        permissionRefreshTask = Task { [weak self] in
            guard let self else { return }
            for delay in [0, 400_000_000, 1_200_000_000] as [UInt64] {
                if delay > 0 {
                    try? await Task.sleep(nanoseconds: delay)
                }
                if Task.isCancelled { return }
                await self.refreshPermissionsNow()
                if self.permissions.screenRecording == .granted,
                   self.permissions.accessibility == .granted,
                   self.permissions.microphone == .granted,
                   self.permissions.speech == .granted {
                    return
                }
            }
        }
    }

    func refreshPermissionsNow() async {
        let snapshot = await Permissions.snapshot(
            screenRecordingRequested: screenRecordingRequested,
            accessibilityRequested: accessibilityRequested
        )
        if snapshot.screenRecording == .granted {
            screenRecordingRequested = false
        }
        if snapshot.accessibility == .granted {
            accessibilityRequested = false
        }
        permissions = snapshot
    }

    func allowScreenRecording() {
        screenRecordingRequested = true
        Permissions.requestScreenRecording()
        refreshPermissionsSoon()
    }

    func allowAccessibility() {
        accessibilityRequested = true
        Permissions.requestAccessibility()
        refreshPermissionsSoon()
    }

    func relaunchGeleya() {
        Permissions.relaunch()
    }

    func saveAPIKey() {
        do {
            try KeychainStore.saveAPIKey(apiKeyDraft)
            hasAPIKey = KeychainStore.loadAPIKey() != nil
            apiKeyDraft = ""
            status = hasAPIKey ? "API key saved in Keychain." : "API key cleared."
            if hasAPIKey { showOnboarding = false }
        } catch {
            status = error.localizedDescription
        }
    }

    func toggleListening() {
        if speech.isListening {
            speech.stopListening()
            phase = .idle
            status = "Stopped listening."
            return
        }
        Task {
            await refreshPermissionsNow()
            if permissions.microphone != .granted {
                _ = await Permissions.requestMicrophone()
            }
            if permissions.speech != .granted {
                _ = await Permissions.requestSpeech()
            }
            await refreshPermissionsNow()
            guard permissions.microphone == .granted, permissions.speech == .granted else {
                status = "Microphone and Speech Recognition permission are required for voice."
                return
            }
            do {
                phase = .listening
                status = "Listening…"
                try speech.startListening()
            } catch {
                phase = .failed
                status = error.localizedDescription
            }
        }
    }

    func submitDraft() {
        submit(draft)
    }

    func submit(_ raw: String) {
        let goal = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !goal.isEmpty else { return }
        draft = ""
        speech.stopListening()
        speech.stopSpeaking()

        if isBusy, phase != .listening {
            queuedFollowUp = goal
            status = "Got it. I'll use that next."
            appendLog("You: \(goal)")
            return
        }

        startSession(goal: goal)
    }

    func stop(reason: String = "Stopped.") {
        userInterrupted = true
        sessionTask?.cancel()
        sessionTask = nil
        Task { await screenWatcher.stop() }
        speech.stopListening()
        speech.stopSpeaking()
        resolveConfirmation(false)
        phase = .stopped
        status = reason
        ghostCursor = nil
        appendLog(reason)
    }

    func resolveConfirmation(_ allowed: Bool) {
        pendingConfirmation = nil
        confirmationContinuation?.resume(returning: allowed)
        confirmationContinuation = nil
    }

    func noteUserMouseActivity() {
        guard phase == .acting || phase == .thinking else { return }
        guard !input.isSynthesizing else { return }
        guard Date().timeIntervalSince(lastSynthesisEnded) > 0.35 else { return }
        stop(reason: "Paused because you used the pointer.")
    }

    private func startSession(goal: String) {
        Task { [weak self] in
            await self?.startSessionAfterPermissionCheck(goal: goal)
        }
    }

    private func startSessionAfterPermissionCheck(goal: String) async {
        await refreshPermissionsNow()
        guard hasAPIKey, let apiKey = KeychainStore.loadAPIKey() else {
            showOnboarding = true
            showSettings = true
            status = "Add a Gemini API key to start."
            NotificationCenter.default.post(name: .glideShowSettings, object: nil)
            return
        }
        guard permissions.canSeeScreen else {
            status = permissions.screenRecording == .restartRequired
                ? "Quit and reopen Geleya so Screen Recording can take effect."
                : "Allow Screen Recording so Geleya can see the screen."
            allowScreenRecording()
            NotificationCenter.default.post(name: .glideShowSettings, object: nil)
            return
        }
        if mode == .act, !permissions.canControlMac {
            status = permissions.accessibility == .restartRequired
                ? "Quit and reopen Geleya so Accessibility can take effect."
                : "Allow Accessibility so Geleya can click and type."
            allowAccessibility()
            NotificationCenter.default.post(name: .glideShowSettings, object: nil)
            return
        }

        userInterrupted = false
        activeGoal = goal
        interactionID = nil
        annotations = []
        lastReply = ""
        appendLog("You: \(goal)")
        phase = .thinking
        status = "Watching the screen…"
        overlay.show()

        sessionTask = Task { [weak self] in
            await self?.runLoop(apiKey: apiKey, goal: goal)
        }
    }

    private func runLoop(apiKey: String, goal: String) async {
        input.cursorSpeed = cursorSpeed
        await screenWatcher.start()
        defer { Task { await screenWatcher.stop() } }
        do {
            var capture = try await screenWatcher.latestFrame()
            phase = .thinking
            status = "Watching the screen…"
            var turn = try await gemini.start(
                apiKey: apiKey,
                model: selectedModel.rawValue,
                mode: mode,
                goal: goal,
                screenshotPNG: capture.png
            )
            interactionID = turn.interactionID

            var steps = 0
            while !Task.isCancelled && !userInterrupted {
                if let followUp = queuedFollowUp {
                    queuedFollowUp = nil
                    activeGoal = followUp
                    appendLog("Continuing with: \(followUp)")
                }

                if turn.isFinished {
                    finish(with: turn.text.isEmpty ? "Done." : turn.text)
                    return
                }

                steps += turn.functionCalls.count
                if steps > maxSteps {
                    finish(with: "I stopped after \(maxSteps) steps. Ask me to continue if you want.")
                    return
                }

                var results: [FunctionResultPayload] = []
                for call in turn.functionCalls {
                    try Task.checkCancellation()
                    if userInterrupted { throw GlideError.stopped }
                    let result = try await execute(call, bounds: capture.quartzBounds)
                    let actedAt = Date()
                    capture = try await screenWatcher.frame(after: actedAt)
                    results.append(
                        FunctionResultPayload(
                            callID: call.id,
                            name: call.name,
                            summary: result.summary,
                            screenshotPNG: capture.png,
                            safetyAcknowledged: result.acknowledged,
                            isError: result.isError
                        )
                    )
                }

                phase = .thinking
                status = "Watching the screen…"
                guard let interactionID else {
                    throw GlideError.invalidResponse("Gemini did not return an interaction id.")
                }
                let followUp = queuedFollowUp
                queuedFollowUp = nil
                turn = try await gemini.continueTurn(
                    apiKey: apiKey,
                    model: selectedModel.rawValue,
                    mode: mode,
                    previousInteractionID: interactionID,
                    results: results,
                    followUp: followUp.map { "The user now says: \($0)" }
                )
                self.interactionID = turn.interactionID.isEmpty ? interactionID : turn.interactionID
            }
            if userInterrupted || Task.isCancelled {
                phase = .stopped
            }
        } catch is CancellationError {
            phase = .stopped
        } catch GlideError.stopped {
            phase = .stopped
        } catch {
            phase = .failed
            status = error.localizedDescription
            appendLog(error.localizedDescription)
            if speakReplies { speech.speak(error.localizedDescription) }
        }
    }

    private struct ExecutionResult {
        var summary: String
        var acknowledged: Bool
        var isError: Bool
    }

    private func execute(_ call: FunctionCall, bounds: CGRect) async throws -> ExecutionResult {
        if call.safety?.isBlocked == true {
            let message = call.safety?.explanation ?? "Gemini blocked this action."
            status = message
            appendLog(message)
            return ExecutionResult(summary: message, acknowledged: false, isError: true)
        }

        let needsConfirm = call.safety?.requiresConfirmation == true
            || SafetyPolicy.needsLocalConfirmation(call: call, mode: mode)
        var acknowledged = false
        if needsConfirm {
            let allowed = await askConfirmation(call)
            if !allowed {
                throw GlideError.confirmationDenied
            }
            acknowledged = true
        }

        if !call.intent.isEmpty {
            status = call.intent
            appendLog(call.intent)
        }

        if let x = call.arguments["x"]?.intValue, let y = call.arguments["y"]?.intValue {
            ghostCursor = cocoaPoint(normalizedX: x, normalizedY: y, quartzBounds: bounds)
        }

        do {
            let summary = try await perform(call, bounds: bounds)
            appendLog(summary)
            return ExecutionResult(summary: summary, acknowledged: acknowledged, isError: false)
        } catch {
            let summary = error.localizedDescription
            appendLog(summary)
            return ExecutionResult(summary: summary, acknowledged: acknowledged, isError: true)
        }
    }

    private func perform(_ call: FunctionCall, bounds: CGRect) async throws -> String {
        switch call.name {
        case "annotate":
            let annotation = Annotation(
                normalizedX: call.arguments["x"]?.intValue ?? 500,
                normalizedY: call.arguments["y"]?.intValue ?? 500,
                label: call.arguments["label"]?.stringValue ?? call.intent,
                style: call.arguments["style"]?.stringValue ?? "circle"
            )
            annotations.append(annotation)
            overlay.show()
            return "Annotated the screen: \(annotation.label)"
        case "open_app":
            phase = .acting
            let name = call.arguments["app_name"]?.stringValue ?? call.arguments["name"]?.stringValue ?? ""
            let summary = try AppCatalog.openApp(named: name)
            try await Task.sleep(nanoseconds: 180_000_000)
            return summary
        case "list_apps":
            return AppCatalog.listApps()
        case "take_screenshot":
            return "Captured the current screen."
        default:
            if mode == .guide {
                if let x = call.arguments["x"]?.intValue, let y = call.arguments["y"]?.intValue {
                    annotations.append(
                        Annotation(
                            normalizedX: x,
                            normalizedY: y,
                            label: call.intent.isEmpty ? "Try here" : call.intent,
                            style: "circle"
                        )
                    )
                    overlay.show()
                }
                return "Guide mode left this action for you: \(call.name)."
            }
            phase = .acting
            let summary = try await input.perform(call, bounds: bounds)
            lastSynthesisEnded = Date()
            return summary
        }
    }

    private func askConfirmation(_ call: FunctionCall) async -> Bool {
        phase = .confirming
        let prompt = SafetyPolicy.confirmationPrompt(for: call)
        status = "Waiting for your confirmation."
        pendingConfirmation = PendingConfirmation(call: call, prompt: prompt)
        if speakReplies {
            speech.speak("Please confirm. \(prompt)")
        }
        return await withCheckedContinuation { continuation in
            confirmationContinuation = continuation
        }
    }

    private func finish(with text: String) {
        phase = .finished
        lastReply = text
        status = text
        ghostCursor = nil
        appendLog(text)
        if speakReplies {
            speech.speak(text)
        }
    }

    private func appendLog(_ text: String) {
        log.append(LogEntry(text: text))
        if log.count > 80 {
            log.removeFirst(log.count - 80)
        }
    }

    func cocoaPoint(normalizedX: Int, normalizedY: Int, quartzBounds: CGRect) -> CGPoint {
        let quartz = CoordinateMap.point(normalizedX: normalizedX, normalizedY: normalizedY, in: quartzBounds)
        guard let screen = NSScreen.main else { return quartz }
        let cocoaY = screen.frame.maxY - (quartz.y - quartzBounds.origin.y) - screen.frame.minY
        return CGPoint(x: screen.frame.minX + (quartz.x - quartzBounds.origin.x), y: cocoaY)
    }
}
