import Foundation

public actor GeminiClient {
    private let session: URLSession
    private let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!

    public static let thinkingLevel = "low"

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func start(
        apiKey: String,
        model: String,
        mode: GlideMode,
        goal: String,
        screenshotPNG: Data
    ) async throws -> ModelTurn {
        let body: [String: Any] = [
            "model": model,
            "system_instruction": Self.systemInstruction(mode: mode),
            "tools": Self.tools(mode: mode),
            "generation_config": Self.generationConfig,
            "input": [
                [
                    "type": "text",
                    "text": Self.userPrompt(goal: goal, mode: mode),
                ],
                [
                    "type": "image",
                    "mime_type": ScreenshotPNG.mimeType,
                    "data": screenshotPNG.base64EncodedString(),
                ],
            ],
        ]
        return try await post(apiKey: apiKey, body: body)
    }

    public func continueTurn(
        apiKey: String,
        model: String,
        mode: GlideMode,
        previousInteractionID: String,
        results: [FunctionResultPayload],
        followUp: String? = nil
    ) async throws -> ModelTurn {
        var input = Self.functionResultInput(results)

        if let followUp, !followUp.isEmpty {
            input.append([
                "type": "text",
                "text": followUp,
            ])
        }

        let body: [String: Any] = [
            "model": model,
            "previous_interaction_id": previousInteractionID,
            "system_instruction": Self.systemInstruction(mode: mode),
            "tools": Self.tools(mode: mode),
            "generation_config": Self.generationConfig,
            "input": input,
        ]
        return try await post(apiKey: apiKey, body: body)
    }

    public static var generationConfig: [String: Any] {
        ["thinking_level": thinkingLevel]
    }

    public static func functionResultInput(_ results: [FunctionResultPayload]) -> [[String: Any]] {
        results.map { result in
            var summaryObject: [String: Any] = [
                "ok": !result.isError,
                "detail": result.summary,
            ]
            if result.safetyAcknowledged {
                summaryObject["safety_acknowledgement"] = true
            }
            let summaryData = try? JSONSerialization.data(withJSONObject: summaryObject)
            let summary = summaryData.flatMap { String(data: $0, encoding: .utf8) } ?? result.summary
            var payload: [String: Any] = [
                "type": "function_result",
                "name": result.name,
                "call_id": result.callID,
                "result": [
                    [
                        "type": "text",
                        "text": summary,
                    ],
                    [
                        "type": "image",
                        "mime_type": ScreenshotPNG.mimeType,
                        "data": result.screenshotPNG.base64EncodedString(),
                    ],
                ],
            ]
            if result.isError {
                payload["is_error"] = true
            }
            return payload
        }
    }

    private func post(apiKey: String, body: [String: Any]) async throws -> ModelTurn {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = 90
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw GlideError.api(InteractionParser.apiErrorMessage(from: data, statusCode: status))
        }
        return try InteractionParser.parse(data)
    }

    public static func tools(mode: GlideMode) -> [[String: Any]] {
        var tools: [[String: Any]] = [
            [
                "type": "computer_use",
                "environment": "desktop",
                "enable_prompt_injection_detection": true,
            ],
            functionTool(
                name: "annotate",
                description: "Draw a circle, arrow, or caption on the user's screen to point at a control or explain the next step. Coordinates use the same 0-999 grid as clicks.",
                properties: [
                    "x": ["type": "integer", "description": "Horizontal position on the 0-999 grid."],
                    "y": ["type": "integer", "description": "Vertical position on the 0-999 grid."],
                    "label": ["type": "string", "description": "Short caption shown next to the mark."],
                    "style": ["type": "string", "description": "circle, arrow, or caption."],
                ],
                required: ["x", "y", "label"]
            ),
            functionTool(
                name: "open_app",
                description: "Open a macOS application by its visible name, such as Safari, Notes, or System Settings.",
                properties: [
                    "app_name": ["type": "string", "description": "Application name."],
                    "intent": ["type": "string", "description": "Why this app should open."],
                ],
                required: ["app_name"]
            ),
            functionTool(
                name: "list_apps",
                description: "List applications that are currently running or installed in /Applications.",
                properties: [
                    "intent": ["type": "string", "description": "Why the list is needed."],
                ],
                required: []
            ),
        ]

        if mode == .guide {
            tools[0]["excluded_predefined_functions"] = [
                "click", "double_click", "triple_click", "middle_click", "right_click",
                "mouse_down", "mouse_up", "move", "type", "drag_and_drop", "press_key",
                "key_down", "key_up", "hotkey", "scroll",
            ]
        }
        return tools
    }

    private static func functionTool(
        name: String,
        description: String,
        properties: [String: [String: String]],
        required: [String]
    ) -> [String: Any] {
        [
            "type": "function",
            "name": name,
            "description": description,
            "parameters": [
                "type": "object",
                "properties": properties,
                "required": required,
            ],
        ]
    }

    public static func systemInstruction(mode: GlideMode) -> String {
        let modeRules: String
        switch mode {
        case .guide:
            modeRules = """
            You are in Guide mode. Do not click, type, scroll, or press keys.
            Look at the screenshot, call annotate to circle the control the user should use, and explain the next step in plain language.
            If the user asks you to do the task for them, tell them to switch to Act mode.
            """
        case .act:
            modeRules = """
            You are in Act mode. Carry out the user's request on this Mac by calling desktop actions.
            Move deliberately. After each action you receive a fresh screenshot.
            Before sending a message, deleting data, paying, signing in, or accepting legal terms, stop and ask the user. The client will also pause for confirmation.
            """
        }

        return """
        You are Geleya, a desktop assistant that can see the user's Mac screen and help them operate apps.
        The screenshot is the main display. The menu bar is at the top. Coordinates are integers from 0 to 999.
        Prefer open_app when an application needs to be launched.
        Use annotate whenever pointing at something on screen would help, including while you work.
        Keep spoken or written replies short. Say what you are doing and why.
        If the screen shows a password, payment form, or private message the user did not ask you to handle, stop and ask.
        Never claim an action succeeded unless the latest screenshot shows it.
        If you are stuck, say so and ask the user to take over.

        \(modeRules)

        When the task is complete, reply with a short summary and do not call more actions.
        """
    }

    public static func userPrompt(goal: String, mode: GlideMode) -> String {
        """
        Mode: \(mode.title).
        The user asked: \(goal)
        Use the screenshot of their Mac to decide the next step.
        """
    }
}
