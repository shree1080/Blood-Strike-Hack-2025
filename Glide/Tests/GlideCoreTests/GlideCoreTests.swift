import CoreGraphics
import Foundation
import Testing
@testable import GlideCore

@Test func coordinateMapUsesMainDisplayBounds() {
    let bounds = CGRect(x: 0, y: 0, width: 1000, height: 500)
    let point = CoordinateMap.point(normalizedX: 500, normalizedY: 250, in: bounds)
    #expect(abs(point.x - 500) < 0.01)
    #expect(abs(point.y - 125) < 0.01)
}

@Test func coordinateMapClampsOutOfRangeValues() {
    let bounds = CGRect(x: 10, y: 20, width: 200, height: 100)
    let point = CoordinateMap.point(normalizedX: 1400, normalizedY: -20, in: bounds)
    #expect(point.x <= bounds.maxX)
    #expect(point.y >= bounds.minY)
}

@Test func parserReadsFunctionCallAndSafetyDecision() throws {
    let json = """
    {
      "id": "interaction_1",
      "status": "requires_action",
      "steps": [
        {
          "type": "function_call",
          "id": "call_9",
          "name": "click",
          "arguments": {
            "x": 120,
            "y": 440,
            "intent": "Click Send",
            "safety_decision": {
              "decision": "require_confirmation",
              "explanation": "This would send a message."
            }
          }
        }
      ]
    }
    """.data(using: .utf8)!

    let turn = try InteractionParser.parse(json)
    #expect(turn.interactionID == "interaction_1")
    #expect(turn.functionCalls.count == 1)
    #expect(turn.functionCalls[0].name == "click")
    #expect(turn.functionCalls[0].arguments["x"]?.intValue == 120)
    #expect(turn.functionCalls[0].safety?.requiresConfirmation == true)
    #expect(turn.functionCalls[0].intent == "Click Send")
}

@Test func parserReadsFinalText() throws {
    let json = """
    {
      "id": "interaction_2",
      "status": "completed",
      "steps": [
        {
          "type": "model_output",
          "content": [
            { "type": "text", "text": "Dark Mode is on." }
          ]
        }
      ]
    }
    """.data(using: .utf8)!

    let turn = try InteractionParser.parse(json)
    #expect(turn.isFinished)
    #expect(turn.text == "Dark Mode is on.")
}

@Test func localSafetyFlagsConsequentialClicks() {
    let call = FunctionCall(
        id: "1",
        name: "click",
        arguments: [
            "x": .number(10),
            "y": .number(10),
            "intent": .string("Click Send to deliver the message"),
        ]
    )
    #expect(SafetyPolicy.needsLocalConfirmation(call: call, mode: .act))
    #expect(!SafetyPolicy.needsLocalConfirmation(call: call, mode: .guide))
}

@Test func guideModeExcludesPointerActions() {
    let tools = GeminiClient.tools(mode: .guide)
    let computerUse = tools[0]
    let excluded = computerUse["excluded_predefined_functions"] as? [String] ?? []
    #expect(excluded.contains("click"))
    #expect(excluded.contains("type"))
}
