package main

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// Ollama: thinking off, answer in one piece, second try without the field if the server refuses it.
func TestOllamaThinkOff(t *testing.T) {
	refuse := false
	var seen []map[string]any
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		var m map[string]any
		json.Unmarshal(b, &m)
		seen = append(seen, m)
		if _, ok := m["think"]; ok && refuse {
			http.Error(w, "{\"error\":\"think not supported\"}", 400)
			return
		}
		if m["stream"] == false {
			io.WriteString(w, "{\"message\":{\"role\":\"assistant\",\"content\":\"ok\"}}")
			return
		}
		io.WriteString(w, "{\"message\":{\"content\":\"o\"}}\n{\"message\":{\"content\":\"k\"},\"done\":true}\n")
	}))
	defer srv.Close()
	cfg := &Config{Provider: "ollama", Endpoint: srv.URL + "/api/chat", Model: "m"}
	for _, refuse = range []bool{false, true} {
		seen = nil
		a, err := callProvider(cfg, "s", []chatMsg{{Role: "user", Content: "q"}})
		if err != nil || a != "ok" {
			t.Fatalf("refuse=%v: %q %v", refuse, a, err)
		}
		if seen[0]["think"] != false || seen[0]["stream"] != false {
			t.Fatalf("body %v", seen[0])
		}
		if refuse && (len(seen) != 2 || seen[1]["think"] != nil) {
			t.Fatalf("no second try without think: %v", seen)
		}
		a, err = ollamaNDJSONStream(srv.URL+"/api/chat", "m", "s", nil, func(string) error { return nil })
		if err != nil || strings.TrimSpace(a) != "ok" {
			t.Fatalf("stream refuse=%v: %q %v", refuse, a, err)
		}
	}
}
