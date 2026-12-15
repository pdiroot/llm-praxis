package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func get(t *testing.T, c config, path string) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	handler(c).ServeHTTP(rec, httptest.NewRequest(http.MethodGet, path, nil))
	return rec
}

func TestRoutes(t *testing.T) {
	c := config{dataDir: "data"}

	cases := []struct {
		path string
		code int
		body string
	}{
		{"/", 200, "<title>Spellbook</title>"},
		{"/spells", 200, `"slug": "fire-bolt"`},
		{"/spells/fireball", 200, `"name": "Fireball"`},
		{"/spells/no-such-spell", 404, "404 page not found"},
	}

	for _, tc := range cases {
		rec := get(t, c, tc.path)
		if rec.Code != tc.code || !strings.Contains(rec.Body.String(), tc.body) {
			t.Errorf("GET %s: %d %q, want %d with %q", tc.path, rec.Code, rec.Body.String(), tc.code, tc.body)
		}
	}
}

func TestWrongDataDir(t *testing.T) {
	c := config{dataDir: "/no/such/dir"}

	if rec := get(t, c, "/"); rec.Code != 200 {
		t.Errorf("GET /: %d, want 200", rec.Code)
	}
	if rec := get(t, c, "/healthz"); rec.Code != 200 || rec.Body.String() != "ok dev\n" {
		t.Errorf("GET /healthz: %d %q, want 200 \"ok dev\"", rec.Code, rec.Body.String())
	}
	if rec := get(t, c, "/spells/fireball"); rec.Code != 500 {
		t.Errorf("GET /spells/fireball: %d, want 500", rec.Code)
	}
}

func TestReadConfig(t *testing.T) {
	path := filepath.Join(t.TempDir(), "app.conf")
	if err := os.WriteFile(path, []byte("# comment\ndata_dir = /srv/spellbook\n\nlisten=:9000\n"), 0o600); err != nil {
		t.Fatal(err)
	}

	c, err := readConfig(path)
	if err != nil || c.dataDir != "/srv/spellbook" || c.listen != ":9000" || c.accessLog != "/var/log/app/access.log" {
		t.Errorf("readConfig: %+v, %v", c, err)
	}
}

func TestAccessLog(t *testing.T) {
	var out strings.Builder
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, "/spells/no-such-spell", nil)
	req.Header.Set("X-Forwarded-For", "203.0.113.7, 172.30.42.250")

	accessLog(&out, handler(config{dataDir: "data"})).ServeHTTP(rec, req)

	if !strings.HasPrefix(out.String(), "203.0.113.7 - - [") ||
		!strings.Contains(out.String(), `"GET /spells/no-such-spell HTTP/1.1" 404 19 "-" "-"`) {
		t.Errorf("access log line: %q", out.String())
	}
}

func TestThirtySpells(t *testing.T) {
	spells, err := loadSpells("data")
	if err != nil || len(spells) != 30 {
		t.Fatalf("loadSpells: %d spells, %v", len(spells), err)
	}

	slugs := map[string]bool{}
	for _, s := range spells {
		if slugs[s.Slug] || s.Name == "" || s.Description == "" || len(s.Classes) == 0 {
			t.Errorf("bad or duplicate spell: %+v", s)
		}
		slugs[s.Slug] = true
	}
}
