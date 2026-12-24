import Foundation

public enum GlideMode: String, Codable, CaseIterable, Sendable {
    case guide
    case act

    public var title: String {
        switch self {
        case .guide: return "Guide"
        case .act: return "Act"
        }
    }
}

public enum SessionPhase: String, Sendable {
    case idle
    case listening
    case thinking
    case acting
    case confirming
    case finished
    case stopped
    case failed
}

public struct SafetyDecision: Equatable, Sendable {
    public var decision: String
    public var explanation: String

    public init(decision: String, explanation: String) {
        self.decision = decision
        self.explanation = explanation
    }

    public var requiresConfirmation: Bool {
        decision == "require_confirmation"
    }

    public var isBlocked: Bool {
        let value = decision.lowercased()
        return value == "blocked" || value == "block" || value == "deny"
    }
}

public struct FunctionCall: Equatable, Sendable {
    public var id: String
    public var name: String
    public var arguments: [String: JSONValue]
    public var safety: SafetyDecision?

    public init(id: String, name: String, arguments: [String: JSONValue], safety: SafetyDecision? = nil) {
        self.id = id
        self.name = name
        self.arguments = arguments
        self.safety = safety
    }

    public var intent: String {
        arguments["intent"]?.stringValue ?? ""
    }
}

public struct ModelTurn: Equatable, Sendable {
    public var interactionID: String
    public var status: String
    public var text: String
    public var functionCalls: [FunctionCall]

    public init(interactionID: String, status: String, text: String, functionCalls: [FunctionCall]) {
        self.interactionID = interactionID
        self.status = status
        self.text = text
        self.functionCalls = functionCalls
    }

    public var isFinished: Bool {
        functionCalls.isEmpty
    }
}

public struct FunctionResultPayload: Sendable {
    public var callID: String
    public var name: String
    public var summary: String
    public var screenshotJPEG: Data
    public var safetyAcknowledged: Bool
    public var isError: Bool

    public init(
        callID: String,
        name: String,
        summary: String,
        screenshotJPEG: Data,
        safetyAcknowledged: Bool = false,
        isError: Bool = false
    ) {
        self.callID = callID
        self.name = name
        self.summary = summary
        self.screenshotJPEG = screenshotJPEG
        self.safetyAcknowledged = safetyAcknowledged
        self.isError = isError
    }
}

public enum JSONValue: Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public var stringValue: String? {
        switch self {
        case .string(let value): return value
        case .number(let value):
            if value.rounded() == value { return String(Int(value)) }
            return String(value)
        case .bool(let value): return value ? "true" : "false"
        default: return nil
        }
    }

    public var intValue: Int? {
        switch self {
        case .number(let value): return Int(value.rounded())
        case .string(let value): return Int(value)
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .number(let value): return value
        case .string(let value): return Double(value)
        default: return nil
        }
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let value): return value
        case .string(let value):
            switch value.lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: return nil
            }
        case .number(let value): return value != 0
        default: return nil
        }
    }

    public var stringArray: [String]? {
        switch self {
        case .array(let values):
            return values.compactMap(\.stringValue)
        case .string(let value):
            return value.split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        default:
            return nil
        }
    }

    public static func from(_ any: Any) -> JSONValue {
        switch any {
        case let value as String:
            return .string(value)
        case let value as Bool:
            return .bool(value)
        case let value as Int:
            return .number(Double(value))
        case let value as Double:
            return .number(value)
        case let value as NSNumber:
            if CFGetTypeID(value) == CFBooleanGetTypeID() {
                return .bool(value.boolValue)
            }
            return .number(value.doubleValue)
        case let value as [String: Any]:
            return .object(value.mapValues { from($0) })
        case let value as [Any]:
            return .array(value.map { from($0) })
        case is NSNull:
            return .null
        default:
            return .string(String(describing: any))
        }
    }
}

public struct Annotation: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var normalizedX: Int
    public var normalizedY: Int
    public var label: String
    public var style: String

    public init(
        id: UUID = UUID(),
        normalizedX: Int,
        normalizedY: Int,
        label: String,
        style: String = "circle"
    ) {
        self.id = id
        self.normalizedX = normalizedX
        self.normalizedY = normalizedY
        self.label = label
        self.style = style
    }
}

public enum GlideModel: String, CaseIterable, Identifiable, Sendable {
    case hydrogen = "gemini-4-hydrogen"
    case helium = "gemini-helium"
    case neon = "gemini-4-neon"
    case carbon = "gemini-4-carbon"
    case flash = "gemini-3.8-flash"
    case flashLite = "gemini-3.5-flash-lite"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .hydrogen: return "Gemini 4 Hydrogen"
        case .helium: return "Gemini Helium"
        case .neon: return "Gemini 4 Neon"
        case .carbon: return "Gemini 4 Carbon"
        case .flash: return "Gemini 3.8 Flash"
        case .flashLite: return "Gemini 3.5 Flash-Lite"
        }
    }
}
