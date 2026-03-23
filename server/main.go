package main

import (
	"encoding/json"
	"log"
	"net/http"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

// ---------------------------------------------------------------------------
// Data Models
// ---------------------------------------------------------------------------

type HealthData struct {
	UserID    string  `json:"user_id"`
	HeartRate float64 `json:"heart_rate"`
	Steps     int     `json:"steps"`
	UpdatedAt int64   `json:"updated_at"`
}

type PokeMessage struct {
	From string `json:"from"`
	To   string `json:"to"`
	Ts   int64  `json:"ts"`
}

type WSMessage struct {
	Type    string      `json:"type"`
	Payload interface{} `json:"payload"`
}

// ---------------------------------------------------------------------------
// In-Memory Store
// ---------------------------------------------------------------------------

type Store struct {
	mu      sync.RWMutex
	health  map[string]*HealthData     // userID -> latest health
	pairs   map[string]string          // userID -> partnerID (bidirectional)
	clients map[string]*websocket.Conn // userID -> ws conn
}

func NewStore() *Store {
	return &Store{
		health:  make(map[string]*HealthData),
		pairs:   make(map[string]string),
		clients: make(map[string]*websocket.Conn),
	}
}

var store = NewStore()

// Pre-seed a demo couple: "userA" <-> "userB"
func init() {
	store.pairs["userA"] = "userB"
	store.pairs["userB"] = "userA"
}

// ---------------------------------------------------------------------------
// WebSocket Upgrader
// ---------------------------------------------------------------------------

var upgrader = websocket.Upgrader{
	CheckOrigin: func(r *http.Request) bool { return true },
}

// ---------------------------------------------------------------------------
// Handlers
// ---------------------------------------------------------------------------

// POST /api/health  — upload heart rate & steps
func handleHealthUpload(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}

	var data HealthData
	if err := json.NewDecoder(r.Body).Decode(&data); err != nil {
		http.Error(w, "bad request: "+err.Error(), http.StatusBadRequest)
		return
	}
	data.UpdatedAt = time.Now().Unix()

	store.mu.Lock()
	store.health[data.UserID] = &data
	store.mu.Unlock()

	// Push update to partner via WebSocket if connected
	store.mu.RLock()
	partnerID := store.pairs[data.UserID]
	conn := store.clients[partnerID]
	store.mu.RUnlock()

	if conn != nil {
		msg := WSMessage{Type: "health_update", Payload: data}
		_ = conn.WriteJSON(msg)
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{"status": "ok"})
}

// GET /api/partner?user_id=xxx  — fetch partner's latest health
func handleGetPartner(w http.ResponseWriter, r *http.Request) {
	userID := r.URL.Query().Get("user_id")
	if userID == "" {
		http.Error(w, "missing user_id", http.StatusBadRequest)
		return
	}

	store.mu.RLock()
	partnerID := store.pairs[userID]
	partnerHealth := store.health[partnerID]
	store.mu.RUnlock()

	w.Header().Set("Content-Type", "application/json")

	if partnerHealth == nil {
		json.NewEncoder(w).Encode(map[string]interface{}{
			"partner_id": partnerID,
			"health":     nil,
		})
		return
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"partner_id": partnerID,
		"health":     partnerHealth,
	})
}

// POST /api/poke  — send a poke (HTTP fallback, prefer WebSocket)
func handlePoke(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}

	var poke PokeMessage
	if err := json.NewDecoder(r.Body).Decode(&poke); err != nil {
		http.Error(w, "bad request: "+err.Error(), http.StatusBadRequest)
		return
	}
	poke.Ts = time.Now().UnixMilli()

	// Resolve partner if "to" is empty
	if poke.To == "" {
		store.mu.RLock()
		poke.To = store.pairs[poke.From]
		store.mu.RUnlock()
	}

	store.mu.RLock()
	conn := store.clients[poke.To]
	store.mu.RUnlock()

	if conn != nil {
		msg := WSMessage{Type: "poke", Payload: poke}
		if err := conn.WriteJSON(msg); err != nil {
			log.Printf("ws write error for %s: %v", poke.To, err)
		}
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{"status": "ok"})
}

// GET /ws?user_id=xxx  — WebSocket endpoint
func handleWS(w http.ResponseWriter, r *http.Request) {
	userID := r.URL.Query().Get("user_id")
	if userID == "" {
		http.Error(w, "missing user_id", http.StatusBadRequest)
		return
	}

	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Printf("ws upgrade error: %v", err)
		return
	}

	store.mu.Lock()
	if old, ok := store.clients[userID]; ok {
		old.Close()
	}
	store.clients[userID] = conn
	store.mu.Unlock()

	log.Printf("ws connected: %s", userID)

	defer func() {
		store.mu.Lock()
		if store.clients[userID] == conn {
			delete(store.clients, userID)
		}
		store.mu.Unlock()
		conn.Close()
		log.Printf("ws disconnected: %s", userID)
	}()

	for {
		_, raw, err := conn.ReadMessage()
		if err != nil {
			break
		}

		var msg WSMessage
		if err := json.Unmarshal(raw, &msg); err != nil {
			continue
		}

		switch msg.Type {
		case "poke":
			store.mu.RLock()
			partnerID := store.pairs[userID]
			partnerConn := store.clients[partnerID]
			store.mu.RUnlock()

			poke := PokeMessage{From: userID, To: partnerID, Ts: time.Now().UnixMilli()}
			if partnerConn != nil {
				outMsg := WSMessage{Type: "poke", Payload: poke}
				_ = partnerConn.WriteJSON(outMsg)
			}

		case "health":
			raw, _ := json.Marshal(msg.Payload)
			var data HealthData
			if json.Unmarshal(raw, &data) == nil {
				data.UserID = userID
				data.UpdatedAt = time.Now().Unix()
				store.mu.Lock()
				store.health[userID] = &data
				store.mu.Unlock()

				store.mu.RLock()
				partnerID := store.pairs[userID]
				partnerConn := store.clients[partnerID]
				store.mu.RUnlock()

				if partnerConn != nil {
					outMsg := WSMessage{Type: "health_update", Payload: data}
					_ = partnerConn.WriteJSON(outMsg)
				}
			}
		}
	}
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------

func main() {
	mux := http.NewServeMux()

	mux.HandleFunc("/api/health", handleHealthUpload)
	mux.HandleFunc("/api/partner", handleGetPartner)
	mux.HandleFunc("/api/poke", handlePoke)
	mux.HandleFunc("/ws", handleWS)

	// Simple health-check
	mux.HandleFunc("/ping", func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte("pong"))
	})

	addr := ":8080"
	log.Printf("CCLove server starting on %s", addr)
	log.Fatal(http.ListenAndServe(addr, mux))
}
