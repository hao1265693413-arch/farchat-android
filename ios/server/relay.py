#!/usr/bin/env python3
"""Minimal ntfy-compatible relay for 远聊 FarChat. Python 3 stdlib only.

Run on any VPS / box with a public IP:

    python3 relay.py --host 0.0.0.0 --port 8080

Then in the app: 设置 → 服务器地址 = http://<公网IP>:8080，频道口令 = 双方约定的一串字符。

API subset implemented (enough for this client):
    POST /<topic>                          body = message text
    GET  /<topic>/json?poll=1&since=ID|UNIXTS|all

Messages are kept in memory only: 500 per topic, 12 hours TTL.
"""
import argparse
import json
import threading
import time
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse
import uuid

LOCK = threading.Lock()
TOPICS = {}
FILES = {}
COUNTER = [0]
MAX_MESSAGES = 500
MAX_FILE = 25 * 1024 * 1024
MAX_AGE = 12 * 3600


def clean_topic(topic):
    return "".join(c for c in topic if c.isalnum() or c in "-_")[:64]


def prune(messages):
    cutoff = time.time() - MAX_AGE
    while messages and (messages[0]["time"] < cutoff or len(messages) > MAX_MESSAGES):
        messages.popleft()


class Handler(BaseHTTPRequestHandler):
    server_version = "FarChatRelay/1.0"

    def log_message(self, fmt, *args):
        print("[relay] " + (fmt % args), flush=True)

    def do_POST(self):
        parsed = urlparse(self.path)
        path = parsed.path.strip("/")
        if path == "upload":
            self.handle_upload(parsed)
            return
        topic = clean_topic(path.split("/")[0])
        if not topic:
            self.send_error(404)
            return
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        if length <= 0 or length > 65536:
            self.send_error(413)
            return
        body = self.rfile.read(length).decode("utf-8", "replace")
        with LOCK:
            COUNTER[0] += 1
            message_id = str(COUNTER[0])
            messages = TOPICS.setdefault(topic, deque())
            message = {
                "id": message_id,
                "time": int(time.time()),
                "event": "message",
                "topic": topic,
                "message": body,
            }
            messages.append(message)
            prune(messages)
        payload = json.dumps({
            "id": message_id,
            "time": message["time"],
            "event": "message",
            "topic": topic,
        }).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def handle_upload(self, parsed):
        query = parse_qs(parsed.query)
        name = (query.get("name") or ["file"])[0][:80]
        content_type = (query.get("type") or ["application/octet-stream"])[0][:80]
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        if length <= 0 or length > MAX_FILE:
            self.send_error(413)
            return
        data = self.rfile.read(length)
        file_id = uuid.uuid4().hex
        with LOCK:
            FILES[file_id] = {"data": data, "type": content_type, "name": name, "time": time.time()}
            now = time.time()
            for key in [k for k, v in FILES.items() if v["time"] < now - MAX_AGE]:
                FILES.pop(key, None)
        payload = json.dumps({
            "id": file_id,
            "url": "/file/" + file_id,
            "name": name,
            "type": content_type,
            "size": len(data),
        }).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self):
        parsed = urlparse(self.path)
        parts = [p for p in parsed.path.split("/") if p]
        if len(parts) == 2 and parts[0] == "file":
            with LOCK:
                item = FILES.get(parts[1])
            if not item:
                self.send_error(404)
                return
            data = item["data"]
            self.send_response(200)
            self.send_header("Content-Type", item["type"])
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "max-age=3600")
            self.end_headers()
            self.wfile.write(data)
            return
        if len(parts) < 2 or parts[1] != "json":
            self.send_error(404)
            return
        topic = clean_topic(parts[0])
        since = (parse_qs(parsed.query).get("since") or [""])[0]
        with LOCK:
            messages = list(TOPICS.get(topic, []))
        if since and since != "all":
            if since.isdigit() and len(since) >= 10:
                cutoff = int(since)
                messages = [m for m in messages if m["time"] >= cutoff]
            elif since.isdigit():
                last_id = int(since)
                messages = [m for m in messages if int(m["id"]) > last_id]
        body = "".join(json.dumps(m, ensure_ascii=False) + "\n" for m in messages).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/x-ndjson")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class Server(ThreadingHTTPServer):
    daemon_threads = True


def main():
    parser = argparse.ArgumentParser(description="FarChat ntfy-compatible relay")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8080)
    args = parser.parse_args()
    server = Server((args.host, args.port), Handler)
    print("FarChat relay listening on http://%s:%d" % (args.host, args.port), flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()