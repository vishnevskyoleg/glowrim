"""Локальный сервер для logic.sh: отвечает заголовками одного запроса. Аргумент: файл, куда записать номер порта."""
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        b = str(self.headers).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)


s = HTTPServer(("127.0.0.1", 0), H)
Path(sys.argv[1]).write_text(str(s.server_port))
s.timeout = 180
s.handle_request()
