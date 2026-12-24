import AppKit
import GlideCore
import SwiftUI

struct HUDView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            statusRow
            composer
            if let pending = model.pendingConfirmation {
                confirmationCard(pending)
            }
            if !model.lastReply.isEmpty, model.phase == .finished {
                Text(model.lastReply)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
            logList
        }
        .padding(16)
        .frame(width: 460)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        )
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Geleya")
                    .font(.system(size: 20, weight: .semibold))
                Text("Gemini on your Mac")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Mode", selection: $model.mode) {
                ForEach(GlideMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 140)
            .disabled(model.isBusy && model.phase != .listening)
        }
    }

    private var statusRow: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
                .padding(.top, 5)
            Text(model.status)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField(model.mode == .guide ? "Ask where something is…" : "Tell Geleya what to do…", text: $model.draft)
                .textFieldStyle(.plain)
                .onSubmit { model.submitDraft() }
            Button {
                model.toggleListening()
            } label: {
                Image(systemName: model.phase == .listening ? "mic.fill" : "mic")
            }
            .buttonStyle(.borderless)
            .help("Talk to Geleya")
            Button("Go") { model.submitDraft() }
                .keyboardShortcut(.defaultAction)
            Button("Stop") { model.stop() }
                .disabled(!model.isBusy)
            Button {
                NotificationCenter.default.post(name: .glideShowSettings, object: nil)
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings")
        }
        .padding(10)
        .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func confirmationCard(_ pending: PendingConfirmation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Confirm this action")
                .font(.system(size: 13, weight: .semibold))
            Text(pending.prompt)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            HStack {
                Button("Allow") { model.resolveConfirmation(true) }
                    .keyboardShortcut(.defaultAction)
                Button("Don't") { model.resolveConfirmation(false) }
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var logList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(model.log.suffix(8)) { entry in
                    Text(entry.text)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxHeight: 120)
    }

    private var statusColor: Color {
        switch model.phase {
        case .idle, .finished: return .green
        case .listening: return .cyan
        case .thinking, .acting: return .orange
        case .confirming: return .yellow
        case .stopped: return .gray
        case .failed: return .red
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section("Gemini API") {
                SecureField(
                    model.hasAPIKey ? "API key saved — paste to replace" : "Paste Gemini API key",
                    text: $model.apiKeyDraft
                )
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: .infinity, minHeight: 28)
                HStack {
                    Button("Save key") { model.saveAPIKey() }
                    if model.hasAPIKey {
                        Text("Stored in Keychain")
                            .foregroundStyle(.secondary)
                    }
                }
                Picker("Model", selection: $model.selectedModel) {
                    ForEach(GlideModel.allCases) { model in
                        Text(model.title).tag(model)
                    }
                }
                Text("Create a key at aistudio.google.com. Screenshots of this Mac are sent to the Gemini API while a task is running.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Behavior") {
                Toggle("Speak replies", isOn: $model.speakReplies)
                Slider(value: $model.cursorSpeed, in: 0.2...1.4) {
                    Text("Cursor speed")
                }
                Text("Lower is easier to follow. Higher moves the pointer faster.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Permissions") {
                permissionRow("Screen Recording", state: model.permissions.screenRecording) {
                    model.allowScreenRecording()
                }
                permissionRow("Accessibility", state: model.permissions.accessibility) {
                    model.allowAccessibility()
                }
                permissionRow("Microphone", state: model.permissions.microphone) {
                    Task {
                        _ = await Permissions.requestMicrophone()
                        await model.refreshPermissionsNow()
                    }
                }
                permissionRow("Speech Recognition", state: model.permissions.speech) {
                    Task {
                        _ = await Permissions.requestSpeech()
                        await model.refreshPermissionsNow()
                    }
                }
                Text("Geleya rechecks permissions when you come back from System Settings. If a switch is already on and the row is not Allowed, quit and reopen Geleya. After installing a new Geleya, remove any older Geleya entry, allow the new one, then quit and reopen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.permissions.needsRestart {
                    Button("Quit and reopen Geleya") { model.relaunchGeleya() }
                }
                Button("Refresh permission status") { model.refreshPermissionsSoon() }
            }

            Section("Shortcuts") {
                Text("Control-Space shows Geleya. Press Escape twice to stop. Moving the pointer while Geleya is acting also stops it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 500, minHeight: 640)
        .onAppear { model.refreshPermissionsSoon() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPermissionsSoon()
        }
        .task {
            while !Task.isCancelled {
                await model.refreshPermissionsNow()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    private func permissionRow(_ title: String, state: PermissionState, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(permissionLabel(title: title, state: state))
                .foregroundStyle(state == .granted ? .green : .orange)
            Button("Open") { action() }
        }
    }

    private func permissionLabel(title: String, state: PermissionState) -> String {
        switch state {
        case .granted:
            return "Allowed"
        case .restartRequired:
            return "Quit and reopen"
        case .denied, .notDetermined:
            return title == "Screen Recording" ? "Allow, then quit and reopen" : "Needed"
        }
    }
}

struct OnboardingView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Welcome to Geleya")
                .font(.system(size: 24, weight: .semibold))
            Text("Geleya is a Mac assistant like ChatGPT Skydive. Type or say what you want. In Guide mode it points at the screen. In Act mode it can click, type, and open apps.")
                .foregroundStyle(.secondary)
            Text("While a task runs, Geleya sends screenshots to the Gemini API using your key. It asks before consequential actions, and you can stop it at any time.")
                .foregroundStyle(.secondary)
            SecureField("Gemini API key", text: $model.apiKeyDraft)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Save and continue") {
                    model.saveAPIKey()
                    if model.hasAPIKey {
                        NSApp.keyWindow?.close()
                    }
                }
                .keyboardShortcut(.defaultAction)
                Button("Later") {
                    model.showOnboarding = false
                    NSApp.keyWindow?.close()
                }
            }
            Spacer()
        }
        .padding(24)
        .frame(width: 460, height: 320)
    }
}
