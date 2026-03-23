import SwiftUI

@main
struct CCLoveApp: App {
    
    // ⚠️ 配置区：修改 userID 和 serverURL
    // 情侣中的一方设为 "userA"，另一方设为 "userB"
    // serverURL 在本地调试时使用 ngrok 生成的公网地址
    private let userID = "userA"
    private let serverURL = "http://localhost:8080"
    
    var body: some Scene {
        WindowGroup {
            ContentView(userID: userID, serverURL: serverURL)
        }
    }
}
