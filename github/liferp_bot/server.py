"""Webhook HTTP server: verify signature, dedupe delivery, enqueue job."""

import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from .routing import decide, verify_signature
from .runner import log

MAX_BODY = 5 * 1024 * 1024


def make_handler(cfg, runner, store):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def _reply(self, code: int, text: str = "") -> None:
            self.send_response(code)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.end_headers()
            if text:
                self.wfile.write(text.encode())

        def do_GET(self) -> None:
            if self.path == "/healthz":
                self._reply(200, "ok\n")
            else:
                self._reply(404)

        def do_POST(self) -> None:
            if self.path != "/webhook":
                return self._reply(404)
            length = int(self.headers.get("Content-Length") or 0)
            if length > MAX_BODY:
                return self._reply(413)
            body = self.rfile.read(length)
            signature = self.headers.get("X-Hub-Signature-256")
            if not verify_signature(cfg.webhook_secret, body, signature):
                return self._reply(401, "bad signature")
            event = self.headers.get("X-GitHub-Event", "")
            if event == "ping":
                return self._reply(200, "pong")
            if store.seen_or_mark(self.headers.get("X-GitHub-Delivery")):
                return self._reply(204)
            try:
                payload = json.loads(body)
            except json.JSONDecodeError:
                return self._reply(400)
            job = decide(event, payload, cfg.repo)
            if job:
                log("enqueued", job)
                runner.enqueue(job)
            self._reply(204)

    return Handler


def serve(cfg, runner, store) -> None:
    server = ThreadingHTTPServer((cfg.host, cfg.port), make_handler(cfg, runner, store))
    log(f"LifeRP bot listening on {cfg.host}:{cfg.port} for {cfg.repo} (model {cfg.model})")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        server.shutdown()
