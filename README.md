# CCLove — 情侣 Apple Watch 互动 App

一款极简的情侣 Apple Watch 应用：实时分享心率/步数，一键「戳一戳」给对方发送心跳震动。

## 项目结构

```
cclove/
├── server/                         # Go 后端服务
│   ├── go.mod
│   └── main.go
├── CCLoveWatch/                    # watchOS App
│   └── CCLove Watch App/
│       ├── CCLoveApp.swift         # App 入口
│       ├── ContentView.swift       # 主界面（卡片 UI + 戳一戳）
│       ├── HealthKitManager.swift  # HealthKit 心率/步数读取
│       ├── WebSocketManager.swift  # WebSocket 实时通信
│       ├── NetworkManager.swift    # REST API 调用（HTTP fallback）
│       └── Info.plist              # 权限声明
└── README.md
```

## 架构概览

```
┌─────────────┐     WebSocket     ┌─────────────┐     WebSocket     ┌─────────────┐
│  Watch A    │◄──────────────────│  Go Server  │──────────────────►│  Watch B    │
│  (userA)    │────────────────►  │  :8080      │  ◄────────────────│  (userB)    │
└─────────────┘   health / poke   └─────────────┘   health / poke   └─────────────┘
```

- **WebSocket**：双向低延迟通道，用于「戳一戳」信号和健康数据实时推送
- **REST API**：作为 fallback，支持 HTTP POST 上传健康数据和发送戳一戳

## 一、Go 后端部署

### 前置要求

- Go 1.22+

### 本地启动

```bash
cd server
go mod tidy
go run main.go
```

服务将在 `http://localhost:8080` 启动。访问 `/ping` 验证：

```bash
curl http://localhost:8080/ping
# 输出: pong
```

### API 接口

| 方法 | 路径 | 说明 |
|------|------|------|
| POST | `/api/health` | 上传心率和步数 |
| GET | `/api/partner?user_id=xxx` | 获取对方最新健康数据 |
| POST | `/api/poke` | 发送戳一戳（HTTP fallback） |
| GET | `/ws?user_id=xxx` | WebSocket 连接 |
| GET | `/ping` | 健康检查 |

### 请求示例

```bash
# 上传健康数据
curl -X POST http://localhost:8080/api/health \
  -H "Content-Type: application/json" \
  -d '{"user_id":"userA","heart_rate":72,"steps":3500}'

# 查询对方数据
curl "http://localhost:8080/api/partner?user_id=userA"

# 发送戳一戳
curl -X POST http://localhost:8080/api/poke \
  -H "Content-Type: application/json" \
  -d '{"from":"userA"}'
```

## 二、watchOS 前端配置

### 前置要求

- Xcode 15+（支持 watchOS 10+）
- 真机 Apple Watch（HealthKit 不支持模拟器）

### Xcode 项目创建步骤

1. **新建项目**：Xcode → File → New → Project → watchOS → App
2. **Product Name**：`CCLove`
3. **Interface**：SwiftUI，**Life Cycle**：SwiftUI App
4. **将代码文件复制到项目中**：
   - 替换自动生成的 `ContentView.swift` 和 App 入口文件
   - 添加 `HealthKitManager.swift`、`WebSocketManager.swift`、`NetworkManager.swift`
5. **配置 Capabilities**：
   - Target → Signing & Capabilities → `+ Capability`
   - 添加 **HealthKit**（勾选 Clinical Health Records 不需要）
6. **配置 Info.plist**：
   - 确保包含 `NSHealthShareUsageDescription`
7. **修改用户标识**：
   - 在 `CCLoveApp.swift` 中设置 `userID`（一方为 `"userA"`，另一方为 `"userB"`）
   - 修改 `serverURL` 为实际服务器地址

### 两台手表配置

| 手表 | userID | 说明 |
|------|--------|------|
| 你的手表 | `userA` | 在 CCLoveApp.swift 中设置 |
| TA的手表 | `userB` | 在 CCLoveApp.swift 中设置 |

## 三、联调配置指南

### 场景：本地 Go 服务 + ngrok 公网穿透

Apple Watch 无法直接访问局域网中的电脑，需要通过 ngrok 将本地服务暴露为公网地址。

#### 步骤 1：启动 Go 服务

```bash
cd server
go run main.go
# 输出: CCLove server starting on :8080
```

#### 步骤 2：安装并启动 ngrok

```bash
# 安装 ngrok（如未安装）
# macOS:   brew install ngrok
# Windows: choco install ngrok
# 或从 https://ngrok.com/download 下载

# 注册免费账号后配置 authtoken
ngrok config add-authtoken <your-token>

# 启动穿透
ngrok http 8080
```

ngrok 会输出类似：

```
Forwarding  https://a1b2c3d4.ngrok-free.app -> http://localhost:8080
```

#### 步骤 3：配置手表端

将 ngrok 生成的 HTTPS 地址填入 `CCLoveApp.swift`：

```swift
private let serverURL = "https://a1b2c3d4.ngrok-free.app"  // 替换为你的 ngrok 地址
```

> **注意**：使用 HTTPS 地址后，可以移除 Info.plist 中的 `NSAllowsArbitraryLoads`。

#### 步骤 4：验证连通性

```bash
# 从手机/电脑浏览器测试
curl https://a1b2c3d4.ngrok-free.app/ping
# 预期输出: pong
```

#### 步骤 5：运行两台手表

1. 分别在两台手表上安装 App（设置不同的 `userID`）
2. 两台手表都连接后，在 Go 服务控制台会看到：
   ```
   ws connected: userA
   ws connected: userB
   ```
3. 点击任意一方的「戳一戳 TA」按钮，对方手表将收到震动反馈

## 四、后续迭代建议

- [ ] 用户认证：JWT token 替代硬编码 userID
- [ ] 持久化存储：SQLite / PostgreSQL 替代内存 Map
- [ ] 配对系统：生成邀请码让情侣自助配对
- [ ] 背景同步：watchOS Background App Refresh 定时上传健康数据
- [ ] 推送通知：APNs 实现 App 不在前台时的戳一戳通知
- [ ] 更丰富的互动：发送心情表情、语音消息等
