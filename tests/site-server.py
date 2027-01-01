#!/usr/bin/env python3
"""A published site for tests/test-keep-published.sh: serves the files of a
directory on 127.0.0.1, or answers with a status that is asked for.

Usage: site-server.py ROOT PORT-FILE

The port it got is written to PORT-FILE. While ROOT/.answer exists and
holds "STATUS PREFIX [TIMES]", every path that starts with PREFIX gets
that status instead (a 3xx with a Location), with TIMES only the first
requests after the server started. A path is taken as it is sent:
"//repo" is not "/repo".
"""
import http.server
import sys
import threading
from pathlib import Path

ROOT = Path(sys.argv[1]).resolve()
LOCK = threading.Lock()
limited = 0  # answers given by a rule with TIMES


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def answer(self, status, body=b"", location=None):
        self.send_response(status)
        if location:
            self.send_header("Location", location)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def applies(self, times):
        global limited
        if not times:
            return True
        with LOCK:
            limited += 1
            return limited <= int(times[0])

    def do_GET(self):
        rule = ROOT / ".answer"
        if rule.is_file():
            status, prefix, *times = rule.read_text().split()
            if self.path.startswith(prefix) and self.applies(times):
                location = "http://127.0.0.1:9/" if status[0] == "3" else None
                return self.answer(int(status), b"fault", location)
        # As it was sent: http.server takes "//" at the start for "/".
        sent = self.raw_requestline.split()[1].decode("ascii", "replace")
        path = ROOT / self.path[1:]
        if self.path.startswith("/") and "/." not in self.path \
                and not sent.startswith("//") and path.is_file():
            return self.answer(200, path.read_bytes())
        return self.answer(404, b"not found")

    do_HEAD = do_GET


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
Path(sys.argv[2]).write_text(str(server.server_address[1]))
server.serve_forever()
