import Foundation

public enum InteractionParser {
    public static func parse(_ data: Data) throws -> ModelTurn {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let root = object as? [String: Any] else {
            throw GlideError.invalidResponse("Interaction response was not an object.")
        }
        if let error = root["error"] as? [String: Any] {
            let message = error["message"] as? String ?? "Gemini API request failed."
            throw GlideError.api(message)
        }

        let interactionID = root["id"] as? String ?? ""
        let status = root["status"] as? String ?? ""
        let steps = root["steps"] as? [[String: Any]] ?? []

        var texts: [String] = []
        var calls: [FunctionCall] = []

        for step in steps {
            let type = step["type"] as? String ?? ""
            if type == "model_output" {
                texts.append(contentsOf: textBlocks(in: step["content"]))
            } else if type == "function_call" {
                if let call = functionCall(from: step) {
                    calls.append(call)
                }
            }
        }

        if texts.isEmpty, let output = root["output_text"] as? String, !output.isEmpty {
            texts.append(output)
        }

        return ModelTurn(
            interactionID: interactionID,
            status: status,
            text: texts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
            functionCalls: calls
        )
    }

    public static func apiErrorMessage(from data: Data, statusCode: Int) -> String {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = object["error"] as? [String: Any], let message = error["message"] as? String {
                return message
            }
            if let message = object["message"] as? String {
                return message
            }
        }
        let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if raw.isEmpty {
            return "Gemini API returned HTTP \(statusCode)."
        }
        return "Gemini API returned HTTP \(statusCode): \(raw)"
    }

    private static func functionCall(from step: [String: Any]) -> FunctionCall? {
        guard let name = step["name"] as? String else { return nil }
        let id = (step["id"] as? String) ?? (step["call_id"] as? String) ?? UUID().uuidString
        let rawArguments = step["arguments"] as? [String: Any] ?? [:]
        var arguments = rawArguments.mapValues { JSONValue.from($0) }

        var safety: SafetyDecision?
        if let decisionObject = rawArguments["safety_decision"] as? [String: Any] {
            let decision = decisionObject["decision"] as? String ?? ""
            let explanation = decisionObject["explanation"] as? String ?? ""
            safety = SafetyDecision(decision: decision, explanation: explanation)
            arguments.removeValue(forKey: "safety_decision")
        } else if let decisionObject = step["safety_decision"] as? [String: Any] {
            let decision = decisionObject["decision"] as? String ?? ""
            let explanation = decisionObject["explanation"] as? String ?? ""
            safety = SafetyDecision(decision: decision, explanation: explanation)
        }

        return FunctionCall(id: id, name: name, arguments: arguments, safety: safety)
    }

    private static func textBlocks(in content: Any?) -> [String] {
        guard let blocks = content as? [[String: Any]] else {
            if let text = content as? String { return [text] }
            return []
        }
        return blocks.compactMap { block in
            guard (block["type"] as? String) == "text" else { return nil }
            return block["text"] as? String
        }
    }
}

public enum GlideError: LocalizedError, Equatable {
    case missingAPIKey
    case invalidResponse(String)
    case api(String)
    case permission(String)
    case stopped
    case confirmationDenied

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Add a Gemini API key in Settings."
        case .invalidResponse(let message), .api(let message), .permission(let message):
            return message
        case .stopped:
            return "Stopped."
        case .confirmationDenied:
            return "You declined the action."
        }
    }
}
