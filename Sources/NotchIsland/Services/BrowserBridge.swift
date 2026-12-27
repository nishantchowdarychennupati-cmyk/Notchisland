import Foundation
import Network

/// A tiny local server (127.0.0.1 only) that the NotchIsland browser extension talks to, so
/// YouTube and other web players show up in Now Playing and can be controlled from the notch.
final class BrowserBridge {
    struct State: Equatable {
        var tabID: Int
        var title: String
        var artist: String
        var artwork: String
        var site: String
        var isPlaying: Bool
        var position: Double
        var duration: Double
        var updated: Date
    }

    static let port: UInt16 = 52741

    /// Latest state from the browser (nil when nothing is playing there).
    var onState: ((State?) -> Void)?
    /// A Claude Code hook event (its JSON payload), for the AI Coding module.
    var onAgentEvent: (([String: Any]) -> Void)?
    /// Claude Code asks whether it may do something, and waits: an id, the question, and where the answer goes.
    var onAgentQuestion: ((String, [String: Any], @escaping (Data?) -> Void) -> Void)?
    /// It isn't waiting any more.
    var onAgentQuestionGone: ((String) -> Void)?
    /// A job shown with the `notch` command.
    var onJob: (([String: Any]) -> Void)?

    private var listener: NWListener?
    private var states: [Int: State] = [:]
    private var pending: (tabID: Int, command: String, value: Double)?
    private var sweepTimer: Timer?
    private let queue = DispatchQueue(label: "notchisland.browserbridge")

    var current: State? {
        let fresh = states.values.filter { Date().timeIntervalSince($0.updated) < 8 }
        return fresh.first(where: \.isPlaying) ?? fresh.max { $0.updated < $1.updated }
    }

    func start() {
        guard listener == nil else { return }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!)
        parameters.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: parameters) else { return }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
        self.listener = listener
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.sweep() }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        sweepTimer = t
    }

    func stop() {
        listener?.cancel()
        listener = nil
        sweepTimer?.invalidate()
        sweepTimer = nil
        queue.async { self.states.removeAll() }
        onState?(nil)
    }

    /// Queues a command ("playpause", "next", "previous", "seek") for the playing tab.
    func send(_ command: String, value: Double = 0) {
        queue.async {
            guard let tab = self.current?.tabID else { return }
            self.pending = (tab, command, value)
        }
    }

    private func sweep() {
        queue.async {
            let before = self.states.count
            self.states = self.states.filter { Date().timeIntervalSince($0.value.updated) < 8 }
            if self.states.count != before {
                let current = self.current
                DispatchQueue.main.async { self.onState?(current) }
            }
        }
    }

    // MARK: - Minimal HTTP

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let request = Self.parse(buffer) {
                self.handle(request, on: connection)
            } else if isComplete || error != nil || buffer.count > 1_000_000 {
                connection.cancel()
            } else {
                self.receive(connection, buffer: buffer)
            }
        }
    }

    private struct Request {
        var method: String
        var path: String
        var headers: [String: String]
        var body: Data
    }

    private static func parse(_ data: Data) -> Request? {
        guard let separator = data.range(of: Data("\r\n\r\n".utf8)),
              let head = String(data: data[data.startIndex..<separator.lowerBound], encoding: .utf8) else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ") ?? []
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = separator.upperBound
        guard data.count - bodyStart >= length else { return nil }
        return Request(method: String(parts[0]), path: String(parts[1]), headers: headers,
                       body: data[bodyStart..<(bodyStart + length)])
    }

    private func handle(_ request: Request, on connection: NWConnection) {
        // Only the extension sends this header; web pages can't add it without being blocked.
        guard request.headers["x-notchisland"] == "1" else {
            return respond(connection, status: "403 Forbidden", json: ["error": "forbidden"])
        }
        let json = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
        let tabID = (json["tabId"] as? NSNumber)?.intValue ?? 0

        switch (request.method, request.path) {
        case ("POST", "/state"):
            let state = State(
                tabID: tabID,
                title: json["title"] as? String ?? "",
                artist: json["artist"] as? String ?? "",
                artwork: json["artwork"] as? String ?? "",
                site: json["site"] as? String ?? "",
                isPlaying: json["playing"] as? Bool ?? false,
                position: (json["position"] as? NSNumber)?.doubleValue ?? 0,
                duration: (json["duration"] as? NSNumber)?.doubleValue ?? 0,
                updated: Date()
            )
            if state.title.isEmpty { states[tabID] = nil } else { states[tabID] = state }
            let current = self.current
            DispatchQueue.main.async { self.onState?(current) }
        case ("POST", "/agent/ask"):
            return hold(connection, json)
        case ("POST", let path) where path.hasPrefix("/agent"):
            var event = json
            if let from = path.components(separatedBy: "from=").dropFirst().first { event["notchisland_from"] = from }
            // Copilots that don't send the event's name inside the message aren't understood, and ignored.
            DispatchQueue.main.async { self.onAgentEvent?(event) }
        case ("POST", "/job"):
            DispatchQueue.main.async { self.onJob?(json) }
        case ("POST", "/stopped"):
            states[tabID] = nil
            let current = self.current
            DispatchQueue.main.async { self.onState?(current) }
        default:
            break
        }

        var reply: [String: Any] = ["ok": true]
        if let pending, pending.tabID == tabID {
            reply["command"] = pending.command
            reply["value"] = pending.value
            self.pending = nil
        }
        respond(connection, status: "200 OK", json: reply)
    }

    private final class Once { var isOver = false }

    /// Keeps the connection until you've answered. If the other end hangs up first, the question is withdrawn.
    private func hold(_ connection: NWConnection, _ json: [String: Any]) {
        let id = UUID().uuidString, once = Once()
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] _, _, isComplete, error in
            guard isComplete || error != nil, !once.isOver else { return }
            once.isOver = true
            connection.cancel()
            DispatchQueue.main.async { self?.onAgentQuestionGone?(id) }
        }
        DispatchQueue.main.async { [weak self] in
            let reply: (Data?) -> Void = { body in
                self?.queue.async {
                    guard !once.isOver else { return }
                    once.isOver = true
                    self?.respond(connection, status: "200 OK", body: body ?? Data())
                }
            }
            if let ask = self?.onAgentQuestion { ask(id, json, reply) } else { reply(nil) }
        }
    }

    private func respond(_ connection: NWConnection, status: String, json: [String: Any]) {
        respond(connection, status: status, body: (try? JSONSerialization.data(withJSONObject: json)) ?? Data("{}".utf8))
    }

    private func respond(_ connection: NWConnection, status: String, body: Data) {
        var response = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        response += String(data: body, encoding: .utf8) ?? ""
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
}
