// Spellbook serves the spells of a small spellbook as a web page and a JSON API.
//
// It reads its config from /etc/app/app.conf, or from the file in
// SPELLBOOK_CONFIG. It loads the spells on each request, so a wrong data_dir
// fails each /spells request but leaves the page and /healthz up.
package main

import (
	"bufio"
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

// The pipeline sets the commit at build time.
var commit = "dev"

//go:embed index.html
var page []byte

type config struct {
	listen    string
	dataDir   string
	accessLog string
}

type spell struct {
	Slug         string   `json:"slug"`
	Name         string   `json:"name"`
	Level        int      `json:"level"`
	School       string   `json:"school"`
	CastingTime  string   `json:"casting_time,omitempty"`
	Range        string   `json:"range,omitempty"`
	Components   string   `json:"components,omitempty"`
	Duration     string   `json:"duration,omitempty"`
	Classes      []string `json:"classes,omitempty"`
	Description  string   `json:"description,omitempty"`
	HigherLevels string   `json:"higher_levels,omitempty"`
	Server       string   `json:"server,omitempty"`
	Commit       string   `json:"commit,omitempty"`
}

// readConfig reads "key = value" lines. A line that starts with # is a comment.
func readConfig(path string) (config, error) {
	c := config{listen: ":8080", dataDir: "/opt/spellbook/data", accessLog: "/var/log/app/access.log"}

	f, err := os.Open(path)
	if err != nil {
		return c, err
	}
	defer f.Close()

	scanner := bufio.NewScanner(f)
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		key, value, ok := strings.Cut(line, "=")
		if line == "" || strings.HasPrefix(line, "#") || !ok {
			continue
		}
		switch strings.TrimSpace(key) {
		case "listen":
			c.listen = strings.TrimSpace(value)
		case "data_dir":
			c.dataDir = strings.TrimSpace(value)
		case "access_log":
			c.accessLog = strings.TrimSpace(value)
		}
	}

	return c, scanner.Err()
}

func loadSpells(dataDir string) ([]spell, error) {
	raw, err := os.ReadFile(filepath.Join(dataDir, "spells.json"))
	if err != nil {
		return nil, err
	}

	var spells []spell
	if err := json.Unmarshal(raw, &spells); err != nil {
		return nil, err
	}
	sort.SliceStable(spells, func(i, j int) bool { return spells[i].Level < spells[j].Level })

	return spells, nil
}

func server() string {
	host, _ := os.Hostname()
	name, _, _ := strings.Cut(host, ".")
	return name
}

func writeJSON(w http.ResponseWriter, value any) {
	w.Header().Set("Content-Type", "application/json")
	enc := json.NewEncoder(w)
	enc.SetIndent("", "  ")
	_ = enc.Encode(value)
}

func handler(c config) http.Handler {
	mux := http.NewServeMux()

	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		_, _ = w.Write(page)
	})

	// The health check does not read the data, so it stays green when the data is missing.
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintf(w, "ok %s\n", commit)
	})

	mux.HandleFunc("GET /spells", func(w http.ResponseWriter, r *http.Request) {
		spells, err := loadSpells(c.dataDir)
		if err != nil {
			log.Printf("load spells: %v", err)
			http.Error(w, "internal server error", http.StatusInternalServerError)
			return
		}

		list := make([]spell, 0, len(spells))
		for _, s := range spells {
			list = append(list, spell{Slug: s.Slug, Name: s.Name, Level: s.Level, School: s.School})
		}
		writeJSON(w, list)
	})

	mux.HandleFunc("GET /spells/{slug}", func(w http.ResponseWriter, r *http.Request) {
		spells, err := loadSpells(c.dataDir)
		if err != nil {
			log.Printf("load spells: %v", err)
			http.Error(w, "internal server error", http.StatusInternalServerError)
			return
		}

		for _, s := range spells {
			if s.Slug == r.PathValue("slug") {
				s.Server, s.Commit = server(), commit
				writeJSON(w, s)
				return
			}
		}
		http.NotFound(w, r)
	})

	return mux
}

// recorder keeps the status and the size of a response for the access log.
type recorder struct {
	http.ResponseWriter
	status int
	size   int
}

func (r *recorder) WriteHeader(status int) {
	r.status = status
	r.ResponseWriter.WriteHeader(status)
}

func (r *recorder) Write(b []byte) (int, error) {
	n, err := r.ResponseWriter.Write(b)
	r.size += n
	return n, err
}

// client is the address of the caller. Behind the proxy, it is the first
// address of X-Forwarded-For.
func client(r *http.Request) string {
	if first, _, _ := strings.Cut(r.Header.Get("X-Forwarded-For"), ","); first != "" {
		return strings.TrimSpace(first)
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

func orDash(s string) string {
	if s == "" {
		return "-"
	}
	return s
}

// accessLog writes one line for each request in the combined log format.
func accessLog(out io.Writer, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		rec := &recorder{ResponseWriter: w, status: http.StatusOK}
		next.ServeHTTP(rec, r)

		fmt.Fprintf(out, "%s - - [%s] %q %d %d %q %q\n", client(r),
			time.Now().UTC().Format("02/Jan/2006:15:04:05 -0700"),
			r.Method+" "+r.URL.RequestURI()+" "+r.Proto, rec.status, rec.size,
			orDash(r.Referer()), orDash(r.UserAgent()))
	})
}

func main() {
	// The journal adds its own time stamp.
	log.SetFlags(0)

	path := os.Getenv("SPELLBOOK_CONFIG")
	if path == "" {
		path = "/etc/app/app.conf"
	}

	c, err := readConfig(path)
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		log.Fatalf("read config: %v", err)
	}

	out, err := os.OpenFile(c.accessLog, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o640)
	if err != nil {
		log.Fatalf("open access log: %v", err)
	}
	defer out.Close()

	log.Printf("spellbook %s listens on %s, data in %s", commit, c.listen, c.dataDir)
	log.Fatal(http.ListenAndServe(c.listen, accessLog(out, handler(c))))
}
