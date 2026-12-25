"""Локальный сервер для install.sh: отвечает как GitHub в разных случаях. Аргумент: файл, куда записать номер порта."""
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


def release(tag):
    return json.dumps({"tag_name": tag, "body": "What's new", "assets": [{"name": "Glowrim.dmg"}],
                       "html_url": f"https://github.com/vishnevskyoleg/glowrim/releases/tag/{tag}"}).encode()


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def reply(self, code, body, headers=(), length=None):
        self.send_response(code)
        for k, v in headers:
            self.send_header(k, v)
        self.send_header("Content-Length", str(length or len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        p = self.path.strip("/")
        if p == "new":
            self.reply(200, release("v9.0"))
        elif p == "same":
            self.reply(200, release("v1.0.1"))
        elif p == "html":
            self.reply(200, b"<html>Wi-Fi login</html>")
        elif p == "limit":
            self.reply(403, b"{}", [("X-RateLimit-Remaining", "0"), ("X-RateLimit-Reset", str(int(time.time()) + 900))])
        elif p == "cut":
            self.reply(200, b'{"tag_na', length=500)
            self.close_connection = True
        elif p == "hang":
            time.sleep(40)
        else:
            self.reply(500, b"oops")


s = ThreadingHTTPServer(("127.0.0.1", 0), H)
s.daemon_threads = True
Path(sys.argv[1]).write_text(str(s.server_port))
s.serve_forever()
