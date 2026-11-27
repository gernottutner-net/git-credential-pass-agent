#!/usr/bin/env python3
# Copyright (C) 2026 Gernot Tutner
# SPDX-License-Identifier: GPL-3.0-or-later
"""HTTP server for the test suite, bound to 127.0.0.1 on a free port.

Without an Authorization header it answers 401 with WWW-Authenticate: Basic.
With one, it logs the decoded header to --log and serves files below --serve
(a bare repository prepared for git's dumb HTTP protocol), or 404.
With --redirect BASE it answers every request with a 302 to BASE + path.
The chosen port is written to --port-file once the server listens.
"""
import argparse
import base64
import http.server
import os


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--port-file", required=True)
    p.add_argument("--log", required=True)
    p.add_argument("--serve")
    p.add_argument("--redirect")
    a = p.parse_args()

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def reply(self, code, headers=(), body=b""):
            self.send_response(code)
            for k, v in headers:
                self.send_header(k, v)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if a.redirect:
                return self.reply(302, [("Location", a.redirect + self.path)])
            auth = self.headers.get("Authorization")
            if not auth:
                return self.reply(401, [("WWW-Authenticate", 'Basic realm="test"')])
            scheme, _, data = auth.partition(" ")
            if scheme.lower() == "basic":
                auth = base64.b64decode(data).decode("utf-8", "replace")
            with open(a.log, "a") as f:
                f.write(f"{self.server.server_port} {auth} {self.path}\n")
            if not a.serve:
                return self.reply(404)
            root = os.path.realpath(a.serve)
            rel = self.path.split("?", 1)[0].lstrip("/")
            fs = os.path.realpath(os.path.join(root, rel))
            if not fs.startswith(root + os.sep) or not os.path.isfile(fs):
                return self.reply(404)
            with open(fs, "rb") as f:
                body = f.read()
            self.reply(200, [("Content-Type", "application/octet-stream")], body)

    srv = http.server.HTTPServer(("127.0.0.1", 0), Handler)
    tmp = a.port_file + ".tmp"
    with open(tmp, "w") as f:
        f.write(str(srv.server_port))
    os.replace(tmp, a.port_file)
    srv.serve_forever()


if __name__ == "__main__":
    main()
