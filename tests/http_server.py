#!/usr/bin/env python3
# Copyright (C) 2026 Gernot Tutner
# SPDX-License-Identifier: GPL-3.0-or-later
"""HTTP server for the test suite, bound to 127.0.0.1 on a free port.

Without an Authorization header it answers 401 with WWW-Authenticate: Basic.
With one, it logs the decoded header to --log and, with --serve DIR, passes
the request to `git http-backend` for the repositories below DIR; else 404.
--read-only answers pushes with 403 after authentication.
--redirect BASE answers every request with a 302 to BASE + path.
The chosen port is written to --port-file once the server listens.
"""
import argparse
import base64
import http.server
import os
import subprocess


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--port-file", required=True)
    p.add_argument("--log", required=True)
    p.add_argument("--serve")
    p.add_argument("--read-only", action="store_true")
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

        def handle_any(self):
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
            if a.read_only and "git-receive-pack" in self.path:
                return self.reply(403)
            self.backend(auth.split(":", 1)[0])

        def backend(self, user):
            path, _, query = self.path.partition("?")
            length = int(self.headers.get("Content-Length") or 0)
            body = self.rfile.read(length) if length else b""
            env = dict(os.environ,
                       GIT_PROJECT_ROOT=os.path.realpath(a.serve),
                       GIT_HTTP_EXPORT_ALL="1",
                       REQUEST_METHOD=self.command,
                       PATH_INFO=path,
                       QUERY_STRING=query,
                       CONTENT_TYPE=self.headers.get("Content-Type", ""),
                       CONTENT_LENGTH=str(len(body)),
                       REMOTE_USER=user,
                       REMOTE_ADDR="127.0.0.1")
            out = subprocess.run(["git", "http-backend"], input=body, env=env,
                                 stdout=subprocess.PIPE, check=False).stdout
            head, _, payload = out.partition(b"\r\n\r\n")
            if not _:
                head, _, payload = out.partition(b"\n\n")
            code, headers = 200, []
            for raw in head.decode("latin-1").splitlines():
                k, _, v = raw.partition(":")
                if k.lower() == "status":
                    code = int(v.split()[0])
                elif k and k.lower() != "content-length":
                    headers.append((k, v.strip()))
            self.reply(code, headers, payload)

        do_GET = handle_any
        do_POST = handle_any

    srv = http.server.HTTPServer(("127.0.0.1", 0), Handler)
    tmp = a.port_file + ".tmp"
    with open(tmp, "w") as f:
        f.write(str(srv.server_port))
    os.replace(tmp, a.port_file)
    srv.serve_forever()


if __name__ == "__main__":
    main()
