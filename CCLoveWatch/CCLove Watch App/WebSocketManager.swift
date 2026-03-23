import Foundation

@MainActor
class WebSocketManager: ObservableObject {
    
    @Published var isConnected = false
    @Published var lastPokeReceived: Date?
    @Published var partnerHealth: PartnerHealth?
    
    private var webSocketTask: URLSessionWebSocketTask?
    private var session: URLSession = .shared
    private let userID: String
    private let baseURL: String
    
    var onPokeReceived: (() -> Void)?
    
    struct PartnerHealth: Codable {
        let userID: String
        let heartRate: Double
        let steps: Int
        let updatedAt: Int64
        
        enum CodingKeys: String, CodingKey {
            case userID = "user_id"
            case heartRate = "heart_rate"
            case steps
            case updatedAt = "updated_at"
        }
    }
    
    struct WSMessage: Codable {
        let type: String
        let payload: AnyCodable
    }
    
    init(userID: String, baseURL: String) {
        self.userID = userID
        self.baseURL = baseURL
    }
    
    // MARK: - Connect
    
    func connect() {
        let wsURL = baseURL
            .replacingOccurrences(of: "https://", with: "wss://")
            .replacingOccurrences(of: "http://", with: "ws://")
        
        guard let url = URL(string: "\(wsURL)/ws?user_id=\(userID)") else { return }
        
        webSocketTask = session.webSocketTask(with: url)
        webSocketTask?.resume()
        isConnected = true
        listenForMessages()
    }
    
    func disconnect() {
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        isConnected = false
    }
    
    // MARK: - Send Poke
    
    func sendPoke() {
        let json: [String: Any] = [
            "type": "poke",
            "payload": [:]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              let str = String(data: data, encoding: .utf8) else { return }
        
        webSocketTask?.send(.string(str)) { error in
            if let error { print("WS send error: \(error)") }
        }
    }
    
    // MARK: - Send Health Data
    
    func sendHealth(heartRate: Double, steps: Int) {
        let json: [String: Any] = [
            "type": "health",
            "payload": [
                "heart_rate": heartRate,
                "steps": steps
            ]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              let str = String(data: data, encoding: .utf8) else { return }
        
        webSocketTask?.send(.string(str)) { error in
            if let error { print("WS send health error: \(error)") }
        }
    }
    
    // MARK: - Listen
    
    private func listenForMessages() {
        webSocketTask?.receive { [weak self] result in
            switch result {
            case .success(let message):
                switch message {
                case .string(let text):
                    self?.handleMessage(text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) {
                        self?.handleMessage(text)
                    }
                @unknown default:
                    break
                }
                self?.listenForMessages()
                
            case .failure(let error):
                print("WS receive error: \(error)")
                Task { @MainActor in
                    self?.isConnected = false
                    // Auto-reconnect after 3 seconds
                    try? await Task.sleep(for: .seconds(3))
                    self?.connect()
                }
            }
        }
    }
    
    private func handleMessage(_ text: String) {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String else { return }
        
        Task { @MainActor in
            switch type {
            case "poke":
                lastPokeReceived = Date()
                onPokeReceived?()
                
            case "health_update":
                if let payload = json["payload"] as? [String: Any],
                   let payloadData = try? JSONSerialization.data(withJSONObject: payload),
                   let health = try? JSONDecoder().decode(PartnerHealth.self, from: payloadData) {
                    partnerHealth = health
                }
                
            default:
                break
            }
        }
    }
}

// Lightweight wrapper for encoding arbitrary JSON payloads
struct AnyCodable: Codable {
    let value: Any
    
    init(_ value: Any) { self.value = value }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let dict = try? container.decode([String: AnyCodable].self) {
            value = dict.mapValues(\.value)
        } else if let arr = try? container.decode([AnyCodable].self) {
            value = arr.map(\.value)
        } else if let str = try? container.decode(String.self) {
            value = str
        } else if let num = try? container.decode(Double.self) {
            value = num
        } else if let bool = try? container.decode(Bool.self) {
            value = bool
        } else {
            value = NSNull()
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch value {
        case let str as String: try container.encode(str)
        case let num as Double: try container.encode(num)
        case let bool as Bool: try container.encode(bool)
        default: try container.encodeNil()
        }
    }
}
