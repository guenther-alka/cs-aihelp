package main

import "testing"

// TestExecDenyReasonWhitespaceNormalization covers the cs_26.12.02 (part 3)
// fix: execDenyReason() used to compare cmd and each deny entry only
// lowercased, never whitespace-normalized, so a deny entry like
// "zfs destroy -r" (one space) failed to match a proposed command
// containing "zfs destroy  -r" (two spaces) or a tab in the same spot --
// any extra whitespace inside a denied phrase slipped past the gate. This
// is the regression test for that gap (same finding independently reported
// against aihelplib.pl's own copy of the check, fixed there the same day).
func TestExecDenyReasonWhitespaceNormalization(t *testing.T) {
	deny := []string{"zfs destroy -r"}

	t.Run("exact single-space match is blocked", func(t *testing.T) {
		if got := execDenyReason(deny, "zfs destroy -r tank/data"); got == "" {
			t.Fatalf("expected the exact deny phrase to be blocked, got no reason")
		}
	})

	t.Run("two-space evasion is blocked", func(t *testing.T) {
		if got := execDenyReason(deny, "zfs destroy  -r tank/data"); got == "" {
			t.Fatalf("whitespace-evasion payload (two spaces) was NOT blocked -- regression")
		}
	})

	t.Run("tab evasion is blocked", func(t *testing.T) {
		if got := execDenyReason(deny, "zfs destroy\t-r tank/data"); got == "" {
			t.Fatalf("whitespace-evasion payload (tab) was NOT blocked -- regression")
		}
	})

	t.Run("unrelated command is not blocked", func(t *testing.T) {
		if got := execDenyReason(deny, "zfs list -t snapshot"); got != "" {
			t.Fatalf("unrelated command must not be blocked, got reason: %q", got)
		}
	})

	t.Run("deny entry itself with irregular whitespace still matches", func(t *testing.T) {
		denyIrregular := []string{"zfs destroy  -r"} // two spaces in the deny entry
		if got := execDenyReason(denyIrregular, "zfs destroy -r tank/data"); got == "" {
			t.Fatalf("a deny entry with irregular whitespace must still match a normally-spaced command")
		}
	})
}

// TestAuthorizedAIConsoleSession covers the sid-based ownership gate added in
// cs_26.12.02 (security fix part 2, see CHANGELOG.md): /console/exec must only
// act on the caller's *own* console session (identified by the per-browser
// sid returned once from cs-console.pl's ai_open action), never merely on any
// live session that happens to share the claimed member name. Before this
// fix, any local process that knew (or guessed) an admin's member name could
// drive an already-unlocked AI console -- this is the regression test for
// that gap.
func TestAuthorizedAIConsoleSession(t *testing.T) {
	const member = "root"
	const sid = "c-test-sid-0001"

	live := &consoleSession{id: sid, member: member, ai: true, relay: true}
	consoleMu.Lock()
	consoleSessions[sid] = live
	consoleMu.Unlock()
	defer func() {
		consoleMu.Lock()
		delete(consoleSessions, sid)
		consoleMu.Unlock()
	}()

	t.Run("correct sid and member succeeds", func(t *testing.T) {
		got := authorizedAIConsoleSession(member, sid)
		if got != live {
			t.Fatalf("authorizedAIConsoleSession(%q, %q) = %v, want the live session", member, sid, got)
		}
	})

	t.Run("missing sid is rejected", func(t *testing.T) {
		if got := authorizedAIConsoleSession(member, ""); got != nil {
			t.Fatalf("empty sid must never authorize; got %v", got)
		}
	})

	t.Run("unknown sid is rejected", func(t *testing.T) {
		if got := authorizedAIConsoleSession(member, "c-does-not-exist"); got != nil {
			t.Fatalf("unknown sid must never authorize; got %v", got)
		}
	})

	t.Run("correct sid but wrong member is rejected", func(t *testing.T) {
		// This is the actual vulnerability scenario: a different local
		// process knows the real sid belongs to someone, but claims a
		// different (or the same, guessed) member name than the session
		// owner -- must not be treated as that session.
		if got := authorizedAIConsoleSession("someone-else", sid); got != nil {
			t.Fatalf("sid/member mismatch must never authorize; got %v", got)
		}
	})

	t.Run("non-ai session is rejected even with matching sid/member", func(t *testing.T) {
		const humanSID = "c-human-console-0002"
		human := &consoleSession{id: humanSID, member: member, ai: false, relay: true}
		consoleMu.Lock()
		consoleSessions[humanSID] = human
		consoleMu.Unlock()
		defer func() {
			consoleMu.Lock()
			delete(consoleSessions, humanSID)
			consoleMu.Unlock()
		}()
		if got := authorizedAIConsoleSession(member, humanSID); got != nil {
			t.Fatalf("a human System>Console session (ai=false) must never authorize an AI exec; got %v", got)
		}
	})

	t.Run("session that never passed the password gate is rejected", func(t *testing.T) {
		const ungatedSID = "c-ungated-0003"
		ungated := &consoleSession{id: ungatedSID, member: member, ai: true, relay: false}
		consoleMu.Lock()
		consoleSessions[ungatedSID] = ungated
		consoleMu.Unlock()
		defer func() {
			consoleMu.Lock()
			delete(consoleSessions, ungatedSID)
			consoleMu.Unlock()
		}()
		if got := authorizedAIConsoleSession(member, ungatedSID); got != nil {
			t.Fatalf("relay=false (gate not passed) must never authorize; got %v", got)
		}
	})

	t.Run("closed session is rejected", func(t *testing.T) {
		const closedSID = "c-closed-0004"
		closedSess := &consoleSession{id: closedSID, member: member, ai: true, relay: true, closed: true}
		consoleMu.Lock()
		consoleSessions[closedSID] = closedSess
		consoleMu.Unlock()
		defer func() {
			consoleMu.Lock()
			delete(consoleSessions, closedSID)
			consoleMu.Unlock()
		}()
		if got := authorizedAIConsoleSession(member, closedSID); got != nil {
			t.Fatalf("closed session must never authorize; got %v", got)
		}
	})
}
