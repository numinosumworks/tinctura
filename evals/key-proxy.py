#!/usr/bin/env python3
"""Passes requests on to the Claude API and adds the key, which it reads from ANTHROPIC_API_KEY.

It runs as another user than the agent, so the agent can use the key but never read it (S7).
"""
import http.client
import http.server
import os

KEY = os.environ["ANTHROPIC_API_KEY"]
OWN_HEADERS = {"host", "x-api-key", "authorization", "connection", "content-length", "transfer-encoding"}


class Proxy(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path.split("?")[0] not in ("/v1/messages", "/v1/messages/count_tokens"):
            self.send_error(404)
            return
        body = self.rfile.read(int(self.headers.get("content-length", 0)))
        headers = {name: value for name, value in self.headers.items() if name.lower() not in OWN_HEADERS}
        headers["x-api-key"] = KEY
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
        while piece := answer.read1(65536):
            self.wfile.write(piece)
            self.wfile.flush()
        upstream.close()

    def log_message(self, *_):
        pass


http.server.ThreadingHTTPServer(("127.0.0.1", 8099), Proxy).serve_forever()
