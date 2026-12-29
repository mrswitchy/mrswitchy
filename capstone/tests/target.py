"""Local web servers for testing the templates. Standard library only.

vulnerable  has every weakness the templates look for
hardened    has the same endpoints, configured correctly
decoy       has no weakness, but answers in ways that fool loose checks

All servers listen on 127.0.0.1. Every credential here is made up.
"""
import json
import ssl
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

HTML = "text/html; charset=utf-8"
JSON = "application/json"
SAFE_HEADERS = {
    "Content-Security-Policy": "default-src 'self'; frame-ancestors 'none'",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "Strict-Transport-Security": "max-age=31536000",
}
OPENAPI = json.dumps({"openapi": "3.0.3", "paths": {"/users": {}}})
SOURCE_MAP = json.dumps({"version": 3, "sources": ["app.ts"], "mappings": "AAAA"})
LISTING = '<?xml version="1.0"?><ListBucketResult><Name>demo</Name></ListBucketResult>'
LOGIN_PATH = "/api/login"
HOOK_PATH = "/api/webhook"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, status, body="", ctype=HTML, headers=None):
        data = body.encode()
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(data)

    def body(self):
        return self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()

    def count_login(self):
        with self.server.lock:
            self.server.logins += 1
            return self.server.logins

    def do_GET(self):
        url = urlsplit(self.path)
        self.get(url.path, parse_qs(url.query))

    def do_POST(self):
        self.post(urlsplit(self.path).path, self.body())


class Vulnerable(Handler):
    pages = {
        "/openapi.json": (OPENAPI, JSON),
        "/.git/config": ("[core]\n\trepositoryformatversion = 0\n", "text/plain"),
        "/static/app.js.map": (SOURCE_MAP, JSON),
        "/.env": ("APP_NAME=demo\nDB_PASSWORD=made-up-value\n", "text/plain"),
        "/admin": ("<title>Admin dashboard</title><h1>Users</h1>", HTML),
        "/actuator": ('{"_links":{"self":{"href":"/actuator"}}}', JSON),
    }

    def get(self, path, query):
        cors = {
            "Access-Control-Allow-Origin": self.headers.get("Origin", "*"),
            "Access-Control-Allow-Credentials": "true",
        }
        if "list-type" in query:
            self.reply(200, LISTING, "application/xml", {"Access-Control-Allow-Origin": "*"})
        elif path == "/redirect" and "url" in query:
            self.reply(302, headers={"Location": query["url"][0]})
        elif path == "/":
            self.reply(200, '<title>Demo</title><script src="/static/app.js"></script>', headers=cors)
        elif path in self.pages:
            self.reply(200, *self.pages[path])
        else:
            self.reply(404, "not found")

    def post(self, path, body):
        if path == LOGIN_PATH:
            self.reply(401, '{"error":"invalid credentials"}', JSON)
        elif path == HOOK_PATH:
            self.reply(200, '{"received":true}', JSON)
        elif path == "/graphql":
            self.reply(200, '{"data":{"__schema":{"queryType":{"name":"Query"}}}}', JSON)
        else:
            self.reply(404, "not found")


class Hardened(Handler):
    def reply(self, status, body="", ctype=HTML, headers=None):
        super().reply(status, body, ctype, {**SAFE_HEADERS, **(headers or {})})

    def get(self, path, query):
        if not self.server.tls:
            self.reply(301, headers={"Location": f"https://localhost{path}"})
        elif "list-type" in query:
            self.reply(403, "<Error><Code>AccessDenied</Code></Error>", "application/xml")
        elif path == "/redirect":
            self.reply(302, headers={"Location": "/"})
        elif path == "/":
            self.reply(200, '<title>Demo</title><script src="/static/app.js"></script>')
        elif path in ("/admin", "/openapi.json", "/actuator"):
            self.reply(401, "sign in")
        else:
            self.reply(404, "not found")

    def post(self, path, body):
        if path == LOGIN_PATH:
            if self.count_login() > 5:
                self.reply(429, '{"error":"too many attempts"}', JSON, {"Retry-After": "60"})
            else:
                self.reply(401, '{"error":"invalid credentials"}', JSON)
        elif path == HOOK_PATH:
            self.reply(401, '{"error":"bad signature"}', JSON)
        elif path == "/graphql":
            self.reply(400, '{"errors":[{"message":"introspection is disabled"}]}', JSON)
        else:
            self.reply(404, "not found")


class Decoy(Handler):
    """Single-page-app behavior: 200 and the same page for every path."""

    def reply(self, status, body="", ctype=HTML, headers=None):
        # Public CORS without credentials is a normal setup for open data.
        extra = {"Access-Control-Allow-Origin": "*"}
        super().reply(status, body, ctype, {**SAFE_HEADERS, **extra, **(headers or {})})

    def get(self, path, query):
        if path == "/login" and "next" in query:
            # The outside address appears in the query, but the host is local.
            self.reply(302, headers={"Location": f"/sso?next={query['next'][0]}"})
        elif path == "/admin":
            self.reply(200, '<title>Admin sign in</title><input type="password">')
        elif path == "/config.json":
            self.reply(200, '{"apiUrl":"/api","tokenHeader":""}', JSON)
        elif path == "/openapi.json":
            self.reply(200, '{"message":"openapi 3.0 docs moved"}', JSON)
        else:
            self.reply(200, "<!doctype html><title>App</title><div id=root></div>")

    def post(self, path, body):
        if path == LOGIN_PATH:
            # Keeps status 401, but says that the account is locked.
            text = "account locked" if self.count_login() > 5 else "invalid credentials"
            self.reply(401, json.dumps({"error": text}), JSON)
        else:
            # Repeats the request body, as some error pages do.
            self.reply(200, json.dumps({"echo": body}), JSON)


def start(handler, cert=None):
    """Start a server on a free port and return it."""
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    server.lock, server.logins, server.tls = threading.Lock(), 0, bool(cert)
    if cert:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(cert)
        server.socket = context.wrap_socket(server.socket, server_side=True)
    server.url = f"{'https' if cert else 'http'}://127.0.0.1:{server.server_port}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


if __name__ == "__main__":
    demo = ThreadingHTTPServer(("127.0.0.1", 8080), Vulnerable)
    demo.lock, demo.logins, demo.tls = threading.Lock(), 0, False
    print("Vulnerable demo server on http://127.0.0.1:8080 (Ctrl+C to stop)")
    try:
        demo.serve_forever()
    except KeyboardInterrupt:
        pass
