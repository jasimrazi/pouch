import AppKit
import KeyboardShortcuts
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let pasteService: PasteService
    let hotkeyManager: HotkeyManager

    @State private var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    @State private var launchAtLoginError: String?
    @State private var isAccessibilityGranted: Bool = false
    @State private var isScreenRecordingGranted: Bool = false
    @State private var newBundleID: String = ""

    var body: some View {
        Form {
            Section("Shortcut") {
                KeyboardShortcuts.Recorder("Open Clipboard History:", name: .togglePopup)
                KeyboardShortcuts.Recorder("New Snip:", name: .takeSnip)

                Text("Defaults are Cmd+Shift+V for clipboard history and Cmd+Shift+S for snipping.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("History") {
                HStack {
                    Text("Unpinned history limit")
                    Spacer()
                    Text("\(settings.historyLimit) items")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    Slider(
                        value: Binding(
                            get: { Double(settings.historyLimit) },
                            set: { settings.historyLimit = Int($0.rounded()) }
                        ),
                        in: 10...100,
                        step: 1
                    )

                    Stepper(
                        "",
                        value: $settings.historyLimit,
                        in: 10...100
                    )
                    .labelsHidden()
                }

                Text("Pinned items never count toward this limit and are never evicted.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Privacy & Startup") {
                Toggle(
                    "Don't store text copied from password managers",
                    isOn: $settings.ignorePasswordManagers
                )

                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        updateLaunchAtLogin(enabled)
                    }

                if let launchAtLoginError {
                    Text(launchAtLoginError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Permissions") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Accessibility (auto-paste)")
                        Text(isAccessibilityGranted ? "Granted — Pouch can paste directly into apps." : "Not granted — items will be copied instead of auto-pasted.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Circle()
                        .fill(isAccessibilityGranted ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                }

                Button("Open Accessibility Settings...") {
                    pasteService.openAccessibilitySettings()
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Screen Recording (snipping tool)")
                        Text(isScreenRecordingGranted ? "Granted — Pouch can capture screen snips." : "Not granted — required to capture your screen.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Circle()
                        .fill(isScreenRecordingGranted ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                }

                Button("Open Screen Recording Settings...") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }

            Section("Disable Hotkey in These Apps") {
                if settings.excludedBundleIDs.isEmpty {
                    Text("No excluded apps. Global shortcuts work in every app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(settings.excludedBundleIDs, id: \.self) { bundleID in
                        HStack {
                            Text(displayName(for: bundleID))
                            Spacer()
                            Text(bundleID)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button {
                                settings.removeExcludedBundleID(bundleID)
                                hotkeyManager.refreshExcludedApps()
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Remove \(bundleID)")
                        }
                    }
                }

                HStack {
                    TextField("", text: $newBundleID, prompt: Text("Bundle ID (e.g. com.google.Chrome)"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            addEnteredBundleID()
                        }

                    Button("Add") {
                        addEnteredBundleID()
                    }
                    .disabled(newBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Menu("Running Apps") {
                        let candidates = runningAppCandidates()
                        if candidates.isEmpty {
                            Text("No additional running apps")
                        } else {
                            ForEach(candidates, id: \.bundleID) { candidate in
                                Button("\(candidate.name) (\(candidate.bundleID))") {
                                    settings.addExcludedBundleID(candidate.bundleID)
                                    hotkeyManager.refreshExcludedApps()
                                }
                            }
                        }
                    }
                    .fixedSize()
                }

                Text("When one of these apps is frontmost, the global shortcut is disabled so it passes through (e.g. Cmd+Shift+V paste as plain text).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            refreshStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshStatus()
        }
    }

    private func refreshStatus() {
        isAccessibilityGranted = pasteService.isAccessibilityGranted
        isScreenRecordingGranted = CGPreflightScreenCaptureAccess()
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            launchAtLoginError = "Unable to update login item: \(error.localizedDescription)"
        }
    }

    private func addEnteredBundleID() {
        let trimmed = newBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        settings.addExcludedBundleID(trimmed)
        hotkeyManager.refreshExcludedApps()
        newBundleID = ""
    }

    private func displayName(for bundleID: String) -> String {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: appURL.path)
        }
        return bundleID
    }

    private func runningAppCandidates() -> [(name: String, bundleID: String)] {
        let ownBundleID = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> (name: String, bundleID: String)? in
                guard let bundleID = app.bundleIdentifier,
                      bundleID != ownBundleID,
                      !settings.excludedBundleIDs.contains(bundleID),
                      seen.insert(bundleID).inserted else {
                    return nil
                }
                return (app.localizedName ?? bundleID, bundleID)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
