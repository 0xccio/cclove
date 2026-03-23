import Foundation

class NetworkManager {
    
    static let shared = NetworkManager()
    
    // ⚠️ 替换为你的实际服务器地址（本地调试用 ngrok 生成的公网地址）
    var baseURL = "http://localhost:8080"
    
    private init() {}
    
    // MARK: - Upload Health Data (HTTP fallback)
    
    func uploadHealth(userID: String, heartRate: Double, steps: Int) async throws {
        let url = URL(string: "\(baseURL)/api/health")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body: [String: Any] = [
            "user_id": userID,
            "heart_rate": heartRate,
            "steps": steps
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
    }
    
    // MARK: - Fetch Partner Health
    
    struct PartnerResponse: Codable {
        let partnerID: String?
        let health: PartnerHealthDTO?
        
        enum CodingKeys: String, CodingKey {
            case partnerID = "partner_id"
            case health
        }
    }
    
    struct PartnerHealthDTO: Codable {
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
    
    func fetchPartnerHealth(userID: String) async throws -> PartnerResponse {
        let url = URL(string: "\(baseURL)/api/partner?user_id=\(userID)")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode(PartnerResponse.self, from: data)
    }
    
    // MARK: - Send Poke (HTTP fallback)
    
    func sendPoke(from: String) async throws {
        let url = URL(string: "\(baseURL)/api/poke")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body: [String: Any] = ["from": from]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
    }
}
