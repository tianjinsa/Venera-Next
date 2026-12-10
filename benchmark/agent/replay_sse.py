"""Replay a synthetic Agent UI fixture on an Android device via adb reverse."""

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixture", type=Path)
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()
    fixture = json.loads(args.fixture.read_text(encoding="utf-8"))

    class ReplayHandler(BaseHTTPRequestHandler):
        def do_POST(self):
            if self.path != "/v1/chat/completions":
                self.send_error(404)
                return
            # Consume the request body without recording conversation content.
            self.rfile.read(int(self.headers.get("Content-Length", "0")))
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream; charset=utf-8")
            self.send_header("Cache-Control", "no-cache")
            self.end_headers()

            def send(data):
                if isinstance(data, dict):
                    data = json.dumps(data, ensure_ascii=False)
                self.wfile.write(f"data: {data}\n\n".encode("utf-8"))
                self.wfile.flush()

            def wait_until(ms):
                time.sleep(max(0, start + ms / 1000 - time.monotonic()))

            start = time.monotonic()
            try:
                for packet in fixture["packets"]:
                    wait_until(packet["at_ms"])
                    send({"choices": [{"delta": {"content": packet["text"]}}]})
                wait_until(fixture["finish_at_ms"])
                send({"choices": [{"delta": {}, "finish_reason": "stop"}]})
                send("[DONE]")
            except (BrokenPipeError, ConnectionResetError):
                # Stop the replay when the device cancels the request.
                return

    with ThreadingHTTPServer(("127.0.0.1", args.port), ReplayHandler) as server:
        print(f"Replay ready at http://127.0.0.1:{args.port}/v1", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
