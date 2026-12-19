"""Run with the compiled ChatStreamCheck executable as the first argument."""
import json
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Fixture(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        assert self.path == '/v1/chat/completions' and body['stream']
        assert 'Authorization' not in self.headers and 'stream_options' not in body
        mode = body['model']
        self.send_response(200)
        self.send_header('Content-Type', 'application/json' if mode == 'json' else 'text/event-stream')
        self.end_headers()
        if mode == 'json':
            self.wfile.write(b'{"choices":[{"message":{"content":"\\u041c\\u0430\\u043a\\u0435\\u0442 [1]"}}]}')
            return

        def send(delta, finish=None):
            data = json.dumps(dict(choices=[dict(delta=delta, finish_reason=finish)]), ensure_ascii=False)
            raw = ('data: ' + data + '\r\n\r\n').encode()
            split = raw.find('М'.encode()) + 1
            self.wfile.write(raw[:split])
            self.wfile.write(raw[split:])

        send(dict(role='assistant'))
        send(dict(content='Макет'))
        if mode == 'cut':
            return
        if mode == 'cancel':
            time.sleep(20)
            return
        if mode == 'broken':
            self.wfile.write(b'data: bad\n\n')
            return
        time.sleep(0.2)
        send(dict(refusal='no') if mode == 'refusal' else dict(content=' [1]'))
        send({}, 'length' if mode == 'length' else 'stop')
        self.wfile.write(b'data: {"choices":[],"usage":{"completion_tokens":2}}\n\ndata: [DONE]\n\n')


with ThreadingHTTPServer(('127.0.0.1', 0), Fixture) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    subprocess.run([sys.argv[1], str(server.server_port)], timeout=9, check=True)
    server.shutdown()
