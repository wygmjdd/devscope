"""Test two launches with an isolated WebKit profile and a local mock page."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import os
import subprocess
import tempfile
import threading
import uuid


class Panel(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/":
            self.send_error(404)
            return
        seen = "visit=1" in self.headers.get("Cookie", "")
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Set-Cookie", "visit=1; Max-Age=600; Path=/; HttpOnly; SameSite=Lax")
        self.end_headers()
        self.wfile.write(b"<title>returning</title>" if seen else b"<title>first</title>")

    def log_message(self, *_):
        pass


with tempfile.TemporaryDirectory() as home, HTTPServer(("127.0.0.1", 0), Panel) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    profile = str(uuid.uuid4())
    env = dict(os.environ, HOME=home, CFFIXED_USER_HOME=home)
    for expected in ("first", "returning"):
        subprocess.run([".build/tests", "--wifi-fixture", str(server.server_port), profile, expected],
                       env=env, check=True, timeout=30)
    server.shutdown()
