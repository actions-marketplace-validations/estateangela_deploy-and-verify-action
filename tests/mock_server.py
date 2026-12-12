"""Mock deploy target for tests.

POST /deploy?key=...&imgURL=<image>  -> records the request; after DELAY
seconds the service starts reporting the image tag as its version.
GET /version        -> {"version": ..., "build": {"commit": ...}}
GET /plain          -> version as plain text
GET /last-deploy    -> the query string the last deploy received
POST /deploy-fail   -> 500
"""
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

DELAY = float(sys.argv[2]) if len(sys.argv) > 2 else 3
state = {"version": "old", "pending": None, "at": 0.0, "last": ""}


def current():
    if state["pending"] and time.time() >= state["at"]:
        state["version"], state["pending"] = state["pending"], None
    return state["version"]


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, code, body, ctype="application/json"):
        data = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        p = urlparse(self.path).path
        v = current()
        if p == "/version":
            self.send(200, json.dumps({"version": v, "build": {"commit": v}}))
        elif p == "/plain":
            self.send(200, v + "\n", "text/plain")
        elif p == "/last-deploy":
            self.send(200, state["last"], "text/plain")
        else:
            self.send(404, "{}")

    def do_POST(self):
        u = urlparse(self.path)
        if u.path == "/deploy-fail":
            return self.send(500, "{}")
        if u.path != "/deploy":
            return self.send(404, "{}")
        state["last"] = u.query
        img = parse_qs(u.query).get("imgURL", ["new"])[0]
        state["pending"], state["at"] = img.rsplit(":", 1)[-1], time.time() + DELAY
        self.send(202, "{}")


ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
