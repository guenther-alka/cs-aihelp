package main

// config.go -- key = value config, shared with the Perl frontend
// (_cfg/cs-aihelp). Unknown keys are ignored (forward compatible); the
// daemon-side network keys (listen/allowed_ip/auth_token/tls_*/cors_origin)
// are also read from the same file.

import (
	"bufio"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
)

type Config struct {
	// provider / AI
	Mode       string // off | free | provider
	Provider   string // openai | anthropic | ollama
	Endpoint   string // full chat-completions/messages URL ('' = default)
	Model      string // '' = provider default
	APIKey     string
	FreeModel  string // mode=free: local Ollama model tag ('' = first)
	// cs_26.08.25 (Gea: "openai hat kein free provider, openrouter aber
	// schon?"): OpenRouter offers keyless-cost ":free" model routes, but
	// still requires an account + API key (unlike Ollama/Pollinations).
	// Third leg of the mode=free chain: Ollama (local) -> OpenRouter (if
	// a key is configured) -> Pollinations (keyless GET, last resort).
	OpenRouterKey   string // openrouter.ai API key; '' = leg skipped
	OpenRouterModel string // '' = DefaultOpenRouterModel (a current ":free" route)
	Fallback   string // off | free
	ToolUse    bool
	MaxContext int

	// slot 2 / act provider (Cline-style; empty mode2 = use slot 1)
	Mode2      string
	Provider2  string
	Endpoint2  string
	Model2     string
	APIKey2    string
	FreeModel2 string

	// slot 3 / vision provider (Provider3, cs_26.08.29) -- image analysis
	// (cs-imageindex) and a third chat provider slot. Strict: empty/off
	// mode3 = "not configured" (no fallback to slot 1, unlike slot 2).
	Mode3      string
	Provider3  string
	Endpoint3  string
	Model3     string
	APIKey3    string

	// research
	Research    string // off | ddg | api
	ResearchMax int
	ResearchEP  string // api mode: URL template with {q}
	ResearchKey string

	// history
	History      string // off|today|week|month|6months|all
	HistoryTurns int

	// ui
	Widget   bool
	Log      bool

	// security
	SSRFAllowPrivate bool // yes = allow RFC1918/private endpoints (LAN-only)
	RateLimit        int  // max requests/min per client IP in the daemon (0 = off)

	// level 2 / exec
	ExecAccess string   // ro | exec | console
	ExecMode   string   // propose | confirm | auto (used when ExecAccess != ro)
	ExecAllow  []string // D2 command classes/prefixes; empty = nothing allowed
	ExecDeny   []string // always applied, wins

	// ui / popup
	WidgetInputLines  int
	WidgetAnswerHeight int

	// daemon / network
	Listen     string // 127.0.0.1:45555 (default) | 0.0.0.0:45555
	AllowedIP  string // comma-separated IP/CIDR; empty = loopback only; "*" = any
	AuthToken  string // bearer token; required when Listen is not loopback
	TLSCert    string
	TLSKey     string
	CORSOrigin string

	path string
}

func DefaultConfig() *Config {
	return &Config{
		// cs_26.08.26_14 (Gea, v1.2): default changed from "free" to
		// "off" -- the silent setup-fallback behavior itself was removed
		// from app.go's askInternal(); this field is kept only for
		// backward-compat parsing of old config files (fallback=free),
		// it is no longer read anywhere.
		Mode: "free", Provider: "openai", Fallback: "off",
		ToolUse: false, MaxContext: 8000,
		Research: "ddg", ResearchMax: 5,
		History: "month", HistoryTurns: 10,
		Widget: true, Log: true,
		SSRFAllowPrivate: false, RateLimit: 60,
		ExecAccess: "ro", ExecMode: "confirm",
		WidgetInputLines: 1, WidgetAnswerHeight: 220,
		Listen:  "127.0.0.1:45555",
		TLSCert: "/opt/csweb-gui/_cfg/webserver/cert/server.crt",
		TLSKey:  "/opt/csweb-gui/_cfg/webserver/cert/server.key",
	}
}

func defaultConfigPath() string {
	if p := os.Getenv("CS_AIHELP_CONFIG"); p != "" {
		return p
	}
	return "/opt/csweb-gui/_cfg/cs-aihelp"
}

// splitList splits on sep, trims and drops empties.
func splitList(s, sep string) []string {
	var out []string
	for _, p := range strings.Split(s, sep) {
		p = strings.TrimSpace(p)
		if p != "" {
			out = append(out, p)
		}
	}
	return out
}

func LoadConfig(path string) (*Config, error) {
	cfg := DefaultConfig()
	cfg.path = path
	f, err := os.Open(path)
	if err != nil {
		if os.IsNotExist(err) {
			tok, terr := generateAuthToken()
			if terr != nil {
				return nil, terr
			}
			cfg.AuthToken = tok
			if e := cfg.Save(); e != nil {
				return nil, e
			}
			return cfg, nil
		}
		return nil, err
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		kv := strings.SplitN(line, "=", 2)
		if len(kv) != 2 {
			continue
		}
		k := strings.TrimSpace(kv[0])
		v := strings.TrimSpace(kv[1])
		switch k {
		case "mode":
			cfg.Mode = v
		case "provider":
			cfg.Provider = v
		case "endpoint":
			cfg.Endpoint = v
		case "model":
			cfg.Model = v
		case "api_key":
			cfg.APIKey = v
		case "mode2":
			cfg.Mode2 = v
		case "provider2":
			cfg.Provider2 = v
		case "endpoint2":
			cfg.Endpoint2 = v
		case "model2":
			cfg.Model2 = v
		case "api_key2":
			cfg.APIKey2 = v
		case "free_model2":
			cfg.FreeModel2 = v
		case "mode3":
			cfg.Mode3 = v
		case "provider3":
			cfg.Provider3 = v
		case "endpoint3":
			cfg.Endpoint3 = v
		case "model3":
			cfg.Model3 = v
		case "api_key3":
			cfg.APIKey3 = v
		case "free_model":
			cfg.FreeModel = v
		case "openrouter_key":
			cfg.OpenRouterKey = v
		case "openrouter_model":
			cfg.OpenRouterModel = v
		case "fallback":
			cfg.Fallback = v
		case "tool_use":
			cfg.ToolUse = v == "yes"
		case "max_context":
			fmt.Sscanf(v, "%d", &cfg.MaxContext)
		case "research":
			cfg.Research = v
		case "research_max":
			fmt.Sscanf(v, "%d", &cfg.ResearchMax)
		case "research_endpoint":
			cfg.ResearchEP = v
		case "research_key":
			cfg.ResearchKey = v
		case "history":
			cfg.History = v
		case "history_turns":
			fmt.Sscanf(v, "%d", &cfg.HistoryTurns)
		case "widget":
			cfg.Widget = v == "on" || v == "yes"
		case "log":
			cfg.Log = v != "off"
		case "ssrf_allow_private":
			cfg.SSRFAllowPrivate = v == "yes" || v == "on"
		case "rate_limit":
			fmt.Sscanf(v, "%d", &cfg.RateLimit)
		case "exec_access":
			cfg.ExecAccess = v
		case "exec_mode":
			cfg.ExecMode = v
		case "exec_allow":
			cfg.ExecAllow = splitList(v, ",")
		case "exec_deny":
			cfg.ExecDeny = splitList(v, "|")
		case "widget_input_lines":
			fmt.Sscanf(v, "%d", &cfg.WidgetInputLines)
		case "widget_answer_height":
			fmt.Sscanf(v, "%d", &cfg.WidgetAnswerHeight)
		case "listen":
			cfg.Listen = v
		case "allowed_ip":
			cfg.AllowedIP = v
		case "auth_token":
			cfg.AuthToken = v
		case "tls_cert":
			cfg.TLSCert = v
		case "tls_key":
			cfg.TLSKey = v
		case "cors_origin":
			cfg.CORSOrigin = v
		}
	}
	if err := sc.Err(); err != nil {
		return nil, err
	}
	if cfg.MaxContext <= 0 {
		cfg.MaxContext = 8000
	}
	if cfg.ResearchMax <= 0 {
		cfg.ResearchMax = 5
	}
	if cfg.HistoryTurns <= 0 {
		cfg.HistoryTurns = 10
	}
	if cfg.RateLimit < 0 {
		cfg.RateLimit = 60
	}
	// cs_26.12.02 (security fix, see CHANGELOG.md): an empty auth_token
	// left every /console/* route (and /ask, /reload, ...) reachable by
	// ANY local process that can dial the loopback port -- auth()/
	// authConsole() in server.go only check allowed_ip (empty = loopback)
	// + this token, and with it empty the token check is a no-op. Retrofit
	// existing installs the same way a fresh one gets one (branch above):
	// generate + persist once, here, so every subsequent LoadConfig call
	// (including the daemon's own `serve`) sees a real token from then on.
	// Transparent to the Perl frontend: aihelplib.pl's ai_daemon_call()
	// already reads auth_token from this same config file on every call
	// and sends it as a Bearer header -- no Perl change needed.
	if cfg.AuthToken == "" {
		tok, terr := generateAuthToken()
		if terr != nil {
			return nil, terr
		}
		cfg.AuthToken = tok
		if e := cfg.Save(); e != nil {
			return nil, e
		}
	}
	return cfg, nil
}

// generateAuthToken returns a random 256-bit token, hex-encoded, for the
// daemon's Bearer auth (config key auth_token). Uses the OS CSPRNG
// (crypto/rand); an error here means the OS RNG itself is broken, so we
// fail the config load rather than silently falling back to a weaker,
// guessable token (predictable-token-generation would just trade one
// auth bypass for another).
func generateAuthToken() (string, error) {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		return "", fmt.Errorf("generating auth_token: %w", err)
	}
	return hex.EncodeToString(b), nil
}

// Save writes the full config with defaults for missing keys, mode 0600.
func (c *Config) Save() error {
	if c.path == "" {
		c.path = defaultConfigPath()
	}
	if err := os.MkdirAll(filepath.Dir(c.path), 0700); err != nil {
		return err
	}
	var b strings.Builder
	b.WriteString("# cs-aihelp configuration -- see data/howto.ai/ai-helpdesk.info\n")
	b.WriteString("# Written by cs-aihelp (Go daemon / csweb-gui Settings).\n")
	b.WriteString("# DO NOT SHARE: api_key, openrouter_key and auth_token are secrets.\n\n")
	fw := func(k, v string) { fmt.Fprintf(&b, "%-14s = %s\n", k, v) }
	yn := func(v bool) string {
		if v {
			return "yes"
		}
		return "no"
	}
	fw("mode", c.Mode)
	fw("provider", c.Provider)
	fw("endpoint", c.Endpoint)
	fw("model", c.Model)
	fw("api_key", c.APIKey)
	fw("free_model", c.FreeModel)
	fw("openrouter_key", c.OpenRouterKey)
	fw("openrouter_model", c.OpenRouterModel)
	fw("mode2", c.Mode2)
	fw("provider2", c.Provider2)
	fw("endpoint2", c.Endpoint2)
	fw("model2", c.Model2)
	fw("api_key2", c.APIKey2)
	fw("free_model2", c.FreeModel2)
	fw("mode3", c.Mode3)
	fw("provider3", c.Provider3)
	fw("endpoint3", c.Endpoint3)
	fw("model3", c.Model3)
	fw("api_key3", c.APIKey3)
	fw("fallback", c.Fallback)
	fw("tool_use", yn(c.ToolUse))
	fw("max_context", fmt.Sprintf("%d", c.MaxContext))
	fw("research", c.Research)
	fw("research_max", fmt.Sprintf("%d", c.ResearchMax))
	fw("research_endpoint", c.ResearchEP)
	fw("research_key", c.ResearchKey)
	fw("history", c.History)
	fw("history_turns", fmt.Sprintf("%d", c.HistoryTurns))
	fw("widget", yn(c.Widget))
	fw("exec_mode", c.ExecMode)
	fw("log", yn(c.Log))
	fw("ssrf_allow_private", yn(c.SSRFAllowPrivate))
	fw("rate_limit", fmt.Sprintf("%d", c.RateLimit))
	fw("exec_access", c.ExecAccess)
	fw("exec_allow", strings.Join(c.ExecAllow, ","))
	fw("exec_deny", strings.Join(c.ExecDeny, "|"))
	fw("widget_input_lines", fmt.Sprintf("%d", c.WidgetInputLines))
	fw("widget_answer_height", fmt.Sprintf("%d", c.WidgetAnswerHeight))
	fw("listen", c.Listen)
	fw("allowed_ip", c.AllowedIP)
	fw("auth_token", c.AuthToken)
	fw("tls_cert", c.TLSCert)
	fw("tls_key", c.TLSKey)
	fw("cors_origin", c.CORSOrigin)
	if err := os.WriteFile(c.path, []byte(b.String()), 0600); err != nil {
		return err
	}
	lockdownConfigFile(c.path)
	return nil
}

// lockdownConfigFile hardens permissions on the config file (holds api_key/
// auth_token) beyond the 0600 mode above, which Windows mostly ignores
// (no POSIX permission bits). On Windows it disables ACL inheritance and
// grants only the running account + built-in Administrators (SID
// S-1-5-32-544, language-independent) via icacls. Best-effort: failures
// (icacls missing/blocked) are silently ignored, the config is still usable.
// No-op on Unix (chmod 0600 above already applies there).
func lockdownConfigFile(path string) {
	if runtime.GOOS != "windows" {
		return
	}
	acct := os.Getenv("USERDOMAIN") + "\\" + os.Getenv("USERNAME")
	if acct == "\\" {
		return
	}
	cmd := exec.Command("icacls", path, "/inheritance:r", "/grant:r", acct+":F", "*S-1-5-32-544:F")
	_ = cmd.Run()
}
