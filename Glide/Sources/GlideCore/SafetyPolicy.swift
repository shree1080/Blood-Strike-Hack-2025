import Foundation

public enum SafetyPolicy {
    private static let consequentialPhrases = [
        "send", "submit", "purchase", "buy", "pay", "checkout", "transfer",
        "delete", "erase", "empty trash", "permanently", "post ", "share",
        "publish", "confirm payment", "place order", "sign in", "log in",
        "password", "wire", "unsubscribe",
    ]

    public static func needsLocalConfirmation(call: FunctionCall, mode: GlideMode) -> Bool {
        guard mode == .act else { return false }
        let clickLike: Set<String> = [
            "click", "click_at", "double_click", "right_click", "press_key", "hotkey", "type",
        ]
        guard clickLike.contains(call.name) else { return false }

        let haystack = [
            call.intent,
            call.arguments["text"]?.stringValue ?? "",
            call.arguments["key"]?.stringValue ?? "",
            call.arguments["keys"]?.stringValue ?? "",
        ]
        .joined(separator: " ")
        .lowercased()

        if call.name == "type", call.arguments["press_enter"]?.boolValue == true {
            return consequentialPhrases.contains { haystack.contains($0) }
        }
        if call.name == "press_key" || call.name == "hotkey" {
            let key = haystack
            if key.contains("return") || key.contains("enter") {
                return consequentialPhrases.contains { haystack.contains($0) }
            }
        }
        if call.name.hasPrefix("click") || call.name == "double_click" || call.name == "right_click" {
            return consequentialPhrases.contains { haystack.contains($0) }
        }
        return false
    }

    public static func confirmationPrompt(for call: FunctionCall) -> String {
        if let explanation = call.safety?.explanation, !explanation.isEmpty {
            return explanation
        }
        if !call.intent.isEmpty {
            return call.intent
        }
        return "Geleya wants to run \(call.name). Allow this action?"
    }
}
