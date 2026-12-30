import CswapCore
import Foundation
import CheMCPKit

/// Read-only stdio MCP server. Exposes exactly the tools in `UsageTools.names`.
enum MCPServer {
    static let version = "0.7.0"

    static var tools: [Tool] {
        let noInput: Value = .object(["type": .string("object"), "properties": .object([:])])
        return [
            Tool(name: UsageTools.usageName, description: UsageTools.usageDescription, inputSchema: noInput),
            Tool(name: UsageTools.previewName, description: UsageTools.previewDescription, inputSchema: noInput),
            Tool(name: UsageTools.settingsName, description: UsageTools.settingsDescription, inputSchema: noInput),
        ]
    }

    static func call(_ name: String, _ tracker: UsageTracker) -> CallTool.Result {
        let output: ToolOutput
        switch name {
        case UsageTools.usageName: output = UsageTools.usage(reader: Reader(onRead: tracker.record), tracker: tracker)
        case UsageTools.previewName: output = UsageTools.preview(reader: Reader())
        case UsageTools.settingsName: output = UsageTools.settings(reader: Reader(onRead: tracker.record))
        default: return CallTool.Result(content: [.text("unknown tool: \(name)")], isError: true)
        }
        return CallTool.Result(content: output.texts.map { .text($0) }, isError: output.isError)
    }

    /// Serves standard input and output until the input ends, and then ends the process.
    static func run(_ tracker: UsageTracker) async -> Never {
        let server = Server(
            name: "cswap-connector",
            version: version,
            instructions: "Read-only view of claude-swap (cswap) accounts and switch settings. These tools never switch accounts or change settings; propose `cswap switch <email>` and wait for the user. If the user asks to switch later, at a given usage, or to use several accounts in order, see the cswap-switch skill.",
            capabilities: .init(tools: .init())
        )
        let tools = Self.tools
        await server.setHandler(for: ListTools.self) { _, _ in ListTools.Result(tools: tools) }
        await server.setHandler(for: CallTool.self) { params, _ in Self.call(params.name, tracker) }
        await StdioServer.run(server)
    }
}
