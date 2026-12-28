import CswapCore
import Foundation
import CheMCPKit

/// The stdio MCP server. Its tools show the accounts and the queue, and change the queue. None switches an account.
enum MCPServer {
    static let version = "0.7.0"

    static var tools: [Tool] {
        let noInput: Value = .object(["type": .string("object"), "properties": .object([:])])
        func reads(_ title: String) -> Tool.Annotations { .init(title: title, readOnlyHint: true, openWorldHint: false) }
        return [
            Tool(name: UsageTools.usageName, description: UsageTools.usageDescription, inputSchema: noInput, annotations: reads("Usage of the accounts")),
            Tool(name: UsageTools.previewName, description: UsageTools.previewDescription, inputSchema: noInput, annotations: reads("What cswap would choose")),
            Tool(name: QueueTools.showName, description: QueueTools.showDescription, inputSchema: noInput, annotations: reads("Queue of accounts")),
            Tool(name: QueueTools.changeName, description: QueueTools.changeDescription, inputSchema: changeSchema,
                 annotations: .init(title: "Change the queue of accounts", readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false)),
        ]
    }

    private static var changeSchema: Value {
        guard let data = try? JSONSerialization.data(withJSONObject: QueueTools.changeSchema),
              let value = try? JSONDecoder().decode(Value.self, from: data) else { return .object(["type": .string("object")]) }
        return value
    }

    static func call(_ name: String, _ arguments: [String: Value]?, _ tracker: UsageTracker) -> CallTool.Result {
        let output: ToolOutput
        switch name {
        case UsageTools.usageName:
            output = UsageTools.usage(reader: Reader(onRead: { tracker.record($0); queueSwitch().note($0) }), tracker: tracker)
        case UsageTools.previewName: output = UsageTools.preview(reader: Reader())
        case QueueTools.showName: output = QueueTools.show(queueSwitch())
        case QueueTools.changeName: output = QueueTools.change(queueSwitch(), input: (try? JSONEncoder().encode(arguments ?? [:])) ?? Data())
        default: return CallTool.Result(content: [.text("unknown tool: \(name)")], isError: true)
        }
        return CallTool.Result(content: output.texts.map { .text($0) }, isError: output.isError)
    }

    static let instructions = """
        The user's claude-swap (cswap) accounts, and the queue in which they use them. cswap_queue shows the queue: use it whenever the user asks about it. \
        cswap_queue_change changes it, and only for a change that the user asked for in this conversation. No tool switches an account: \
        see the cswap-switch skill for that, and wait for the user's agreement.
        """

    /// Serves standard input and output until the input ends, and then ends the process.
    static func run(_ tracker: UsageTracker) async -> Never {
        let server = Server(
            name: "cswap-connector",
            version: version,
            instructions: instructions,
            capabilities: .init(tools: .init())
        )
        let tools = Self.tools
        await server.setHandler(for: ListTools.self) { _, _ in ListTools.Result(tools: tools) }
        await server.setHandler(for: CallTool.self) { params, _ in Self.call(params.name, params.arguments, tracker) }
        await StdioServer.run(server)
    }
}
