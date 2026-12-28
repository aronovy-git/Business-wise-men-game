#!/usr/bin/env python3
"""Self-hostable trivia proxy (stdlib only, no credentials in repo).

Deploy: TRIVIA_UPSTREAM=https://example.org/questions.json PORT=8787 python3 tools/trivia_proxy.py
Then set the game endpoint to https://your-host/trivia (HTTPS in production).
Upstream must return JSON list or {"questions":[...]}; items are normalised
and sorted by Elo closeness. Without upstream, serves a tiny local fallback.
"""
import json, os, urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import urlparse, parse_qs

FALLBACK = [{"id": "local-1", "question": "2 + 2 = ?", "answers": ["3", "4", "5"], "correct": 1, "elo": 800}]

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        q = parse_qs(urlparse(self.path).query)
        count = max(1, min(50, int(q.get("count", ["10"])[0] or 10)))
        elo = int(q.get("elo", ["1200"])[0] or 1200)
        items = FALLBACK
        upstream = os.environ.get("TRIVIA_UPSTREAM", "")
        if upstream:
            try:
                with urllib.request.urlopen(upstream, timeout=5) as r:
                    data = json.loads(r.read().decode("utf-8"))
                items = data if isinstance(data, list) else data.get("questions", data.get("results", []))
            except Exception:
                items = FALLBACK
        items = sorted(items, key=lambda x: abs(int(x.get("elo", x.get("rating", 1200))) - elo))[:count]
        body = json.dumps({"questions": items, "elo": elo}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "public, max-age=60")
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *args):
        pass

if __name__ == "__main__":
    HTTPServer(("0.0.0.0", int(os.environ.get("PORT", "8787"))), Handler).serve_forever()
