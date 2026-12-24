import AppKit
import Foundation

enum AppCatalog {
    static func openApp(named name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "Geleya", code: 1, userInfo: [NSLocalizedDescriptionKey: "No app name was provided."])
        }

        if let running = NSWorkspace.shared.runningApplications.first(where: {
            $0.localizedName?.localizedCaseInsensitiveCompare(trimmed) == .orderedSame
        }) {
            running.activate()
            return "Brought \(running.localizedName ?? trimmed) to the front."
        }

        if let url = applicationURL(named: trimmed) {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: configuration, completionHandler: nil)
            return "Opened \(url.deletingPathExtension().lastPathComponent)."
        }

        throw NSError(
            domain: "Geleya",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Could not find an app named \(trimmed)."]
        )
    }

    static func listApps() -> String {
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap(\.localizedName)
            .sorted()
        let installed = installedAppNames()
        let runningLine = running.isEmpty ? "None" : running.joined(separator: ", ")
        let installedLine = installed.prefix(40).joined(separator: ", ")
        return "Running: \(runningLine). Installed: \(installedLine)."
    }

    private static func applicationURL(named name: String) -> URL? {
        let folders = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            NSString(string: "~/Applications").expandingTildeInPath,
        ]
        let fileManager = FileManager.default
        for folder in folders {
            guard let items = try? fileManager.contentsOfDirectory(atPath: folder) else { continue }
            if let match = items.first(where: { item in
                let base = (item as NSString).deletingPathExtension
                return base.localizedCaseInsensitiveCompare(name) == .orderedSame
                    || base.localizedCaseInsensitiveContains(name)
            }) {
                return URL(fileURLWithPath: folder).appendingPathComponent(match)
            }
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: name)
    }

    private static func installedAppNames() -> [String] {
        let folders = ["/Applications", "/System/Applications"]
        var names: [String] = []
        for folder in folders {
            let items = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            names.append(contentsOf: items.filter { $0.hasSuffix(".app") }.map {
                ($0 as NSString).deletingPathExtension
            })
        }
        return Array(Set(names)).sorted()
    }
}
