"""Stand-in for the KeeneticOS RCI API: only the endpoint the role reads."""

import json
from http.server import BaseHTTPRequestHandler, HTTPServer

# HTTPS already moved off 443, the state the role's preflight requires.
IP_HTTP = {"port": 80, "ssl": {"enable": True, "port": 8443}}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/rci/ip/http":
            self.send_error(404)
            return
        body = json.dumps(IP_HTTP).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


HTTPServer(("127.0.0.1", 79), Handler).serve_forever()
