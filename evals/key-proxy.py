#!/usr/bin/env python3
"""Passes requests on to the Claude API and adds the key, which it reads from ANTHROPIC_API_KEY.

It runs as another user than the agent, so the agent can use the key but never read it (S7). It also counts
what the answers cost and stops at BUDGET dollars, because an agent could send requests here by itself.
Only MODEL and the small model that Claude Code uses for side work are possible.
"""
import http.client
import http.server
import json
import os
import re

# Dollars for a million tokens, the highest price of each kind:
# https://platform.claude.com/docs/en/about-claude/pricing, read on 2026-12-30.
PRICES = {
    "claude-opus-5-6": {"input_tokens": 4, "cache_creation_input_tokens": 8, "cache_read_input_tokens": 0.2, "output_tokens": 20},
    "claude-sonnet-5-6": {"input_tokens": 2, "cache_creation_input_tokens": 4, "cache_read_input_tokens": 0.1, "output_tokens": 10},
    "claude-haiku-5-5": {"input_tokens": 0.5, "cache_creation_input_tokens": 1, "cache_read_input_tokens": 0.05, "output_tokens": 2.5},
}
SMALL_MODEL = "claude-haiku-5-5"
spent = 0.0


def cost(model, answer):
    """What an answer cost. A streamed one says each number more than once, and the highest is the last."""
    total = 0.0
    for kind, price in PRICES[model].items():
        total += price * max([int(one) for one in re.findall(rb'"%s":\s*(\d+)' % kind.encode(), answer)], default=0) / 1e6
    return total


OWN_HEADERS = {"host", "accept-encoding", "x-api-key", "authorization", "connection", "content-length", "transfer-encoding"}


class Proxy(http.server.BaseHTTPRequestHandler):
    def refuse(self, text):
        body = json.dumps({"type": "error", "error": {"type": "invalid_request_error", "message": text}}).encode()
        self.send_response(400)
        self.send_header("content-type", "application/json")
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        global spent
        if self.path.split("?")[0] not in ("/v1/messages", "/v1/messages/count_tokens"):
            self.send_error(404)
            return
        body = self.rfile.read(int(self.headers.get("content-length", 0)))
        try:
            model = json.loads(body)["model"]
        except (ValueError, KeyError, TypeError):
            model = None
        if model not in (os.environ["MODEL"], SMALL_MODEL):
            self.refuse("This test does not use that model")
            return
        if spent >= float(os.environ["BUDGET"]):
            self.refuse("The budget of this test is used up")
            return
        headers = {name: value for name, value in self.headers.items() if name.lower() not in OWN_HEADERS}
        headers["x-api-key"] = os.environ["ANTHROPIC_API_KEY"]
        upstream = http.client.HTTPSConnection("api.anthropic.com", timeout=600)
        try:
            upstream.request("POST", self.path, body, headers)
            answer = upstream.getresponse()
        except OSError:
            self.send_error(502)
            return
        # Without a length, the end of the connection ends the answer. So it is passed on as it comes.
        self.send_response(answer.status)
        for name, value in answer.getheaders():
            if name.lower() not in OWN_HEADERS:
                self.send_header(name, value)
        self.end_headers()
        seen = b""
        try:
            while piece := answer.read1(65536):
                seen += piece
                self.wfile.write(piece)
                self.wfile.flush()
        finally:
            # Counting tokens is free.
            if not self.path.startswith("/v1/messages/count_tokens"):
                spent += cost(model, seen)
            upstream.close()

    def log_message(self, *_):
        pass


if __name__ == "__main__":
    http.server.ThreadingHTTPServer(("127.0.0.1", 8099), Proxy).serve_forever()
