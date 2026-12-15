package server

import (
	"context"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/calnode/calnode/internal/config"
	"github.com/calnode/calnode/internal/db"
)

func TestSessionCookieWithoutOAuth(t *testing.T) {
	for _, secure := range []bool{true, false} {
		database, err := db.Open("sqlite://:memory:")
		if err != nil {
			t.Fatal(err)
		}
		defer database.Close()
		if err := db.Migrate(database); err != nil {
			t.Fatal(err)
		}

		ctx, cancel := context.WithCancel(t.Context())
		cfg := &config.Config{BaseURL: "https://book.example.com", CookieSecure: secure, DataDir: t.TempDir()}
		h, drain := BuildHandler(ctx, cfg, database, slog.Default())
		rec := httptest.NewRecorder()
		body := strings.NewReader(`{"name":"Owner","email":"owner@example.com","password":"test-password"}`)
		h.Claim(rec, httptest.NewRequest(http.MethodPost, "/v1/auth/claim", body))
		cancel()
		drain()
		if rec.Code != http.StatusCreated {
			t.Fatalf("claim returned %d", rec.Code)
		}
		cookies := rec.Result().Cookies()
		if len(cookies) != 1 || cookies[0].Name != "calnode_session" || cookies[0].Secure != secure {
			t.Errorf("expected a session cookie with Secure=%t without OAuth", secure)
		}
	}
}
