import CswapCore
import Foundation
import CheMCPKit

/// The stdio MCP server. Its tools show the accounts, cswap's switch settings and the queue, and change the queue.
/// None switches an account or changes a setting of cswap.
enum MCPServer {
    static let version = "0.10.1"

    static var tools: [Tool] {
        let noInput: Value = .object(["type": .string("object"), "properties": .object([:])])
        func reads(_ title: String) -> Tool.Annotations { .init(title: title, readOnlyHint: true, openWorldHint: false) }
        return [
            Tool(name: UsageTools.usageName, description: UsageTools.usageDescription, inputSchema: noInput, annotations: reads("Usage of the accounts")),
            Tool(name: UsageTools.previewName, description: UsageTools.previewDescription, inputSchema: noInput, annotations: reads("What cswap would choose")),
            Tool(name: UsageTools.settingsName, description: UsageTools.settingsDescription, inputSchema: noInput, annotations: reads("Switch settings of cswap")),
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

    static func call(_ name: String, _ tracker: UsageTracker) -> CallTool.Result {
        switch name {
        case UsageTools.usageName: return result(UsageTools.usage(reader: recording(tracker), tracker: tracker))
        case UsageTools.previewName: return result(UsageTools.preview(reader: Reader(), hints: QueueHints(dataRoot: pluginDataRoot(), environment: ProcessInfo.processInfo.environment)))
        case UsageTools.settingsName: return result(UsageTools.settings(reader: recording(tracker)))
        case QueueTools.showName: return result(QueueTools.show(queueSwitch()))
        default: return CallTool.Result(content: [.text("unknown tool: \(name)")], isError: true)
        }
    }

    /// A reader whose account lists also go to the estimate and to the queue.
    private static func recording(_ tracker: UsageTracker) -> Reader {
        let update = queueSwitch().updater()
        return Reader(onRead: { tracker.record($0); update($0) })
    }

    private static func result(_ output: ToolOutput) -> CallTool.Result {
        CallTool.Result(content: output.texts.map { .text($0) }, isError: output.isError)
    }

    /// The name of the dialog in an input request.
    private static let dialog = "agreement"

    /// A test can shorten it, and nothing can make it longer.
    private static let validity = min(DialogAnswer.validity, ProcessInfo.processInfo.environment["CSWAP_CONNECTOR_ANSWER_SECONDS"].flatMap { TimeInterval($0) } ?? .infinity)

    private static func said(_ reply: CreateElicitation.Result) -> DialogAnswer.Reply { reply.action == .accept ? .yes : reply.action == .decline ? .no : .closed }

    /// Since protocol revision 2026-07-28 a server sends no requests: the client asks the user and repeats the call.
    /// An older client gets the request during the call. What the answer is about comes back in both.
    static func changeQueue(_ call: CallTool.Parameters, _ context: Server.HandlerContext) async -> CallTool.Result {
        let input = (try? JSONEncoder().encode(call.arguments ?? [:])) ?? Data()
        var answer: DialogAnswer?
        if let reply = call.inputResponses?[dialog]?.elicitation, let subject = call.requestState { answer = DialogAnswer(said(reply), state: subject, Date(), validity: validity) }

        switch QueueTools.change(queueSwitch(), input: input, answer: answer) {
        case .done(let output): return result(output)
        case .ask(let asked):
            let state = asked.state(Date())
            guard let elicitation = context.clientCapabilities?.elicitation, elicitation.form != nil || elicitation.url == nil else { break }
            if context.isStateless { return .inputRequired(.requests([dialog: .elicitation(message: asked.text)], requestState: state)) }
            guard let reply = try? await context.requestElicitation(message: asked.text),
                  case .done(let output) = QueueTools.change(queueSwitch(), input: input, answer: DialogAnswer(said(reply), state: state, Date(), validity: validity)) else { break }
            return result(output)
        }
        return result(QueueTools.cannotAsk(input: input))
    }

    static let instructions = """
        The user's claude-swap (cswap) accounts, cswap's own switch settings, and the queue in which the accounts are used. cswap_queue shows the queue: use it whenever the user asks about it. \
        cswap_queue_change changes it, and only for a change that the user asked for in this conversation. No tool switches an account or changes a setting of cswap: \
        see the cswap-switch skill for that, and wait for the user's agreement.
        """

    /// Serves standard input and output until the input ends, and then ends the process.
    static func run(_ tracker: UsageTracker) async -> Never {
        let server = Server(
            name: "cswap-connector",
            version: version,
            instructions: instructions,
            capabilities: .init(tools: .init()),
            // Much longer than an answer counts: a late one then gets the reason, and not an error of the protocol.
            requestStateProtection: .ephemeral(timeToLive: .seconds(30 * 86400))
        )
        let tools = Self.tools
        await server.setHandler(for: ListTools.self) { _, _ in ListTools.Result(tools: tools) }
        await server.setHandler(for: CallTool.self) { params, context in
            params.name == QueueTools.changeName ? await Self.changeQueue(params, context) : Self.call(params.name, tracker)
        }
        await StdioServer.run(server)
    }
}
