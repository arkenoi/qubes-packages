"""A web server like one behind Tor: it breaks off what curl fetches.

    server.py ADDRESS PORT      serves the present directory

Of each file that curl asks for it sends at most two thirds of what is missing,
and then closes the connection; it goes on where curl says. /whole/... cannot go
on, it only has all of a file, and breaks off the first time; /never/... sends
nothing.
"""
import http.server
import os
import re
import socket
import sys


class Handler(http.server.SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    asked = set()

    def do_GET(self):
        if "curl" not in self.headers.get("User-Agent", ""):
            return super().do_GET()
        kind = re.match(r"/(whole|never)(/.*)", self.path)
        kind, name = kind.groups() if kind else ("", self.path)
        if kind == "never":
            self.connection.shutdown(socket.SHUT_RDWR)
            self.close_connection = True
            return None
        try:
            with open(self.translate_path(name), "rb") as f:
                data = f.read()
        except OSError:
            return self.send_error(404)
        start = re.fullmatch(r"bytes=([0-9]+)-", self.headers.get("Range", ""))
        start = int(start[1]) if start and kind != "whole" else 0
        if start and start >= len(data):
            return self.send_error(416)
        rest = data[start:]
        self.send_response(206 if start else 200)
        if start:
            self.send_header("Content-Range", f"bytes {start}-{len(data) - 1}/{len(data)}")
        self.send_header("Content-Length", str(len(rest)))
        self.end_headers()
        cut = len(rest) if self.path in self.asked and kind == "whole" or len(rest) < 200 else len(rest) * 2 // 3
        self.asked.add(self.path)
        self.wfile.write(rest[:cut])
        if cut < len(rest):
            self.wfile.flush()
            self.close_connection = True
        return None


if __name__ == "__main__":
    os.environ.pop("http_proxy", None)
    http.server.ThreadingHTTPServer((sys.argv[1], int(sys.argv[2])), Handler).serve_forever()
