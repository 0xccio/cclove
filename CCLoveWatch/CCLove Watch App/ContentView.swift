import SwiftUI
import WatchKit

struct ContentView: View {
    
    @StateObject private var healthKit = HealthKitManager()
    @StateObject private var ws: WebSocketManager
    
    @State private var showPokeAnimation = false
    @State private var pokeScale: CGFloat = 1.0
    
    // ⚠️ 修改为实际的 user_id 和服务器地址
    private let userID: String
    private let serverURL: String
    
    init(userID: String = "userA", serverURL: String = "http://localhost:8080") {
        self.userID = userID
        self.serverURL = serverURL
        _ws = StateObject(wrappedValue: WebSocketManager(userID: userID, baseURL: serverURL))
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                
                // MARK: - My Status Card
                myStatusCard
                
                // MARK: - Partner Status Card
                partnerStatusCard
                
                // MARK: - Poke Button
                pokeButton
            }
            .padding(.horizontal, 4)
        }
        .onAppear {
            healthKit.requestAuthorization()
            ws.connect()
            ws.onPokeReceived = { handlePokeReceived() }
        }
        .onDisappear {
            ws.disconnect()
        }
    }
    
    // MARK: - My Status
    
    private var myStatusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "heart.fill")
                    .foregroundStyle(.pink)
                    .font(.caption)
                Text("我的状态")
                    .font(.caption)
                    .fontWeight(.semibold)
            }
            
            HStack(spacing: 16) {
                VStack {
                    Text("\(Int(healthKit.currentHeartRate))")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(.pink)
                    Text("BPM")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                
                VStack {
                    Text("\(healthKit.todaySteps)")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(.green)
                    Text("步")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(.ultraThinMaterial)
        )
    }
    
    // MARK: - Partner Status
    
    private var partnerStatusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "heart.circle.fill")
                    .foregroundStyle(.purple)
                    .font(.caption)
                Text("TA的状态")
                    .font(.caption)
                    .fontWeight(.semibold)
            }
            
            if let partner = ws.partnerHealth {
                HStack(spacing: 16) {
                    VStack {
                        Text("\(Int(partner.heartRate))")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundStyle(.purple)
                        Text("BPM")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    
                    VStack {
                        Text("\(partner.steps)")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundStyle(.cyan)
                        Text("步")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                Text("等待TA上线...")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(.ultraThinMaterial)
        )
    }
    
    // MARK: - Poke Button
    
    private var pokeButton: some View {
        Button {
            sendPoke()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "hand.tap.fill")
                Text("戳一戳 TA")
                    .fontWeight(.medium)
            }
            .font(.callout)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
        .tint(.pink)
        .scaleEffect(pokeScale)
        .overlay(
            showPokeAnimation ?
                Text("💕")
                    .font(.title)
                    .transition(.scale.combined(with: .opacity))
                : nil
        )
    }
    
    // MARK: - Actions
    
    private func sendPoke() {
        ws.sendPoke()
        
        // Button animation
        withAnimation(.easeInOut(duration: 0.15)) {
            pokeScale = 0.85
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.4)) {
                pokeScale = 1.0
            }
        }
        
        // Haptic feedback for sender too
        WKInterfaceDevice.current().play(.click)
        
        // Sync health data to server
        ws.sendHealth(heartRate: healthKit.currentHeartRate, steps: healthKit.todaySteps)
    }
    
    private func handlePokeReceived() {
        // Haptic: distinct notification vibration
        WKInterfaceDevice.current().play(.notification)
        
        withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) {
            showPokeAnimation = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation { showPokeAnimation = false }
        }
    }
}

// MARK: - Timer to periodically sync health

extension ContentView {
    func startPeriodicSync() {
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor in
                healthKit.fetchLatestHeartRate()
                healthKit.fetchTodaySteps()
                ws.sendHealth(heartRate: healthKit.currentHeartRate, steps: healthKit.todaySteps)
            }
        }
    }
}

#Preview {
    ContentView(userID: "userA", serverURL: "http://localhost:8080")
}
