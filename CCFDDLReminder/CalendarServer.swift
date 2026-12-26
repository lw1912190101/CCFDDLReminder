import Foundation
import Network

/// A local read-only feed. Never bind a wildcard/LAN interface and never serve files.
final class LocalCalendarServer: @unchecked Sendable {
    struct Config: Codable, Sendable {
        let port: UInt16
        let token: String
        var address: String { "http://127.0.0.1:\(port)/\(token).ics" }
    }

    private let queue = DispatchQueue(label: "com.ccfddl.local-calendar")
    private var listener: NWListener?
    private var body = Data()
    private var active: [ObjectIdentifier:NWConnection] = [:]

    func update(_ calendar: String) {
        let bytes = Data(calendar.utf8)
        queue.async { self.body = bytes }
    }

    func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            for client in active.values { client.cancel() }
            active.removeAll()
            body.removeAll()
        }
    }

    func start(_ config: Config, status: @escaping @Sendable (Result<Config,Error>) -> Void) throws {
        guard let port = NWEndpoint.Port(rawValue: config.port), (config.port == 0 || config.port >= 1024), UUID(uuidString: config.token) != nil
        else { throw CocoaError(.fileReadCorruptFile) }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        parameters.requiredInterfaceType = .loopback
        parameters.allowLocalEndpointReuse = true
        let server = try NWListener(using: parameters)
        server.newConnectionHandler = { [weak self] client in
            guard let self, self.active.count < 8 else { client.cancel(); return }
            let key = ObjectIdentifier(client)
            self.active[key] = client
            client.stateUpdateHandler = { [weak self] state in
                switch state {
                case .cancelled, .failed: self?.active.removeValue(forKey: key)
                default: break
                }
            }
            client.start(queue: self.queue)
            self.queue.asyncAfter(deadline: .now() + 5) { [weak client] in client?.cancel() }
            self.read(client, config: config, received: Data())
        }
        server.stateUpdateHandler = { [weak self, weak server] state in
            guard let self, let server, self.listener === server else { return }
            switch state {
            case .ready:
                server.stateUpdateHandler = nil
                guard let bound = server.port?.rawValue, bound != 0 else {
                    status(.failure(CocoaError(.fileReadUnknown)))
                    return
                }
                status(.success(Config(port: bound, token: config.token)))
            case .failed(let error):
                server.stateUpdateHandler = nil
                status(.failure(error))
            default: break
            }
        }
        queue.sync { listener = server }
        server.start(queue: queue)
    }

    private func read(_ client: NWConnection, config: Config, received: Data) {
        client.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, done, error in
            guard let self, let data, error == nil, received.count + data.count <= 16384 else { client.cancel(); return }
            let request = received + data
            let raw = String(decoding: request, as: UTF8.self)
            guard raw.contains("\r\n\r\n") else {
                if done { client.cancel() } else { self.read(client, config: config, received: request) }
                return
            }
            let fields = raw.components(separatedBy: "\r\n").first?.split(separator: " ") ?? []
            let allowed = fields.count == 3 && ["GET","HEAD"].contains(String(fields[0])) && fields[1] == "/\(config.token).ics"
            let bytes = allowed ? self.body : Data()
            let status = allowed ? "200 OK" : "404 Not Found"
            let mime = "text/calendar; charset=utf-8"
            let headers = "HTTP/1.1 \(status)\r\nContent-Type: \(mime)\r\nContent-Length: \(bytes.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
            let result = Data(headers.utf8) + (fields.first == "HEAD" ? Data() : bytes)
            client.send(content: result, completion: .contentProcessed { _ in client.cancel() })
        }
    }
}
