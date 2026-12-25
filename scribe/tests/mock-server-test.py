#!/usr/bin/env python3
"""Integration tests: the real `scribe` CLI driving the real `openai` adapter
over real HTTP against a mock OpenAI-compatible server on 127.0.0.1.

Nothing leaves the machine and no real key is used. Every test runs against a
throwaway XDG_CONFIG_HOME / XDG_STATE_HOME, with provider variables scrubbed
from the child environment and `secret-tool` shadowed, so neither the real
config nor the real keyring can leak in.

Run: python3 -B tests/mock-server-test.py
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PLUGIN_DIR = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
SCRIBE = os.path.join(PLUGIN_DIR, "scribe")

EXIT_OK = 0
EXIT_CONFIG = 2
EXIT_UPSTREAM = 3

FAKE_KEY = "test-key-123"
MODEL = "mock-model-1"


class MockState:
    """Recorded requests and the next programmed answer, shared with the handler."""

    def __init__(self):
        self.lock = threading.Lock()
        self.reset()

    def reset(self):
        with self.lock:
            self.requests = []
            self.status = 200
            self.body = b""
            self.content_type = "application/json"

    def program(self, status=200, body=None, raw=None, content_type="application/json"):
        with self.lock:
            self.status = status
            self.body = raw if raw is not None else json.dumps(body).encode("utf-8")
            self.content_type = content_type


def completion(text, **extra):
    answer = {
        "id": "chatcmpl-mock",
        "model": MODEL,
        "choices": [{"index": 0, "finish_reason": "stop",
                     "message": {"role": "assistant", "content": text}}],
        "usage": {"prompt_tokens": 11, "completion_tokens": 7},
    }
    answer.update(extra)
    return answer


def make_handler(state):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def _record(self, body):
            with state.lock:
                state.requests.append({
                    "method": self.command,
                    "path": self.path,
                    "headers": {k.lower(): v for k, v in self.headers.items()},
                    "json": body,
                })

        def _answer(self):
            with state.lock:
                status, body, ctype = state.status, state.body, state.content_type
            self.send_response(status)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_POST(self):
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(length)
            try:
                parsed = json.loads(raw.decode("utf-8"))
            except ValueError:
                parsed = None
            self._record(parsed)
            self._answer()

        def do_GET(self):
            self._record(None)
            self._answer()

    return Handler


class MockServerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.state = MockState()
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(cls.state))
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.base_url = "http://127.0.0.1:%d/v1" % cls.server.server_address[1]

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join(timeout=10)

    def setUp(self):
        self.state.reset()
        self.tmp = tempfile.mkdtemp(prefix="scribe-mock-test-")
        self.config = os.path.join(self.tmp, "config")
        self.state_home = os.path.join(self.tmp, "state")

        # A `secret-tool` that finds nothing, ahead of anything real on PATH:
        # the adapter falls back to the keyring when no key variable is set.
        fakebin = os.path.join(self.tmp, "bin")
        os.makedirs(fakebin)
        stub = os.path.join(fakebin, "secret-tool")
        with open(stub, "w", encoding="utf-8") as handle:
            handle.write("#!/bin/sh\nexit 1\n")
        os.chmod(stub, 0o755)

        self.env = {k: v for k, v in os.environ.items()
                    if not k.startswith(("OPENAI_", "ANTHROPIC_", "SCRIBE_"))}
        self.env["XDG_CONFIG_HOME"] = self.config
        self.env["XDG_STATE_HOME"] = self.state_home
        self.env["PATH"] = fakebin + os.pathsep + os.environ.get("PATH", "")
        for proxy in ("http_proxy", "https_proxy", "all_proxy",
                      "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"):
            self.env.pop(proxy, None)
        self.env["NO_PROXY"] = self.env["no_proxy"] = "127.0.0.1,localhost"

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def run_scribe(self, text, *extra, env=None):
        return subprocess.run(
            [sys.executable, SCRIBE, "run", "--stdin", "--no-copy", "--no-notify",
             "--no-history", "--backend", "openai", "--model", MODEL,
             "--endpoint", self.base_url] + list(extra),
            input=text,
            capture_output=True,
            text=True,
            env=env or self.env,
            timeout=60,
        )

    def only_request(self):
        self.assertEqual(len(self.state.requests), 1, self.state.requests)
        return self.state.requests[0]

    def assertNoTraceback(self, result):
        self.assertNotIn("Traceback", result.stderr)

    # ------------------------------------------------------------- happy path

    def test_happy_path_prints_exactly_the_models_text(self):
        self.state.program(body=completion("the cat sat"))
        self.env["SCRIBE_OPENAI_API_KEY"] = FAKE_KEY
        result = self.run_scribe("teh cat sat")
        self.assertEqual(result.returncode, EXIT_OK, result.stderr)
        self.assertEqual(result.stdout, "the cat sat\n")
        self.assertEqual(result.stderr, "")

    def test_request_carries_key_model_and_input(self):
        self.state.program(body=completion("fixed"))
        self.env["SCRIBE_OPENAI_API_KEY"] = FAKE_KEY
        result = self.run_scribe("some input text")
        self.assertEqual(result.returncode, EXIT_OK, result.stderr)
        request = self.only_request()
        self.assertEqual(request["method"], "POST")
        self.assertEqual(request["path"], "/v1/chat/completions")
        self.assertEqual(request["headers"]["authorization"], "Bearer " + FAKE_KEY)
        self.assertEqual(request["headers"]["content-type"], "application/json")
        body = request["json"]
        self.assertEqual(body["model"], MODEL)
        self.assertIs(body["stream"], False)
        self.assertNotIn("reasoning_effort", body)
        roles = [m["role"] for m in body["messages"]]
        self.assertEqual(roles, ["system", "user"])
        self.assertTrue(body["messages"][0]["content"].strip())
        self.assertIn("some input text", body["messages"][1]["content"])

    def test_json_output_reports_model_and_usage_from_the_response(self):
        self.state.program(body=completion("fixed"))
        result = self.run_scribe("input", "--json")
        self.assertEqual(result.returncode, EXIT_OK, result.stderr)
        payload = json.loads(result.stdout)
        self.assertEqual(payload["corrected"], "fixed")
        self.assertEqual(payload["model"], MODEL)
        self.assertEqual(payload["backend"], "openai")
        self.assertEqual(payload["usage"], {"input_tokens": 11, "output_tokens": 7})

    def test_unicode_survives_the_round_trip(self):
        self.state.program(body=completion("Grüße, Welt — „schön“"))
        result = self.run_scribe("Gruesse, Welt — über")
        self.assertEqual(result.returncode, EXIT_OK, result.stderr)
        self.assertEqual(result.stdout, "Grüße, Welt — „schön“\n")
        self.assertIn("Gruesse, Welt — über",
                      self.only_request()["json"]["messages"][1]["content"])

    def test_leading_think_block_is_stripped(self):
        self.state.program(body=completion("<think>hmm, a typo</think>\nthe cat"))
        result = self.run_scribe("teh cat")
        self.assertEqual(result.returncode, EXIT_OK, result.stderr)
        self.assertEqual(result.stdout, "the cat\n")

    def test_effort_is_forwarded_only_when_asked_for(self):
        self.state.program(body=completion("ok"))
        self.run_scribe("x", "--effort", "none")
        self.assertEqual(self.only_request()["json"]["reasoning_effort"], "none")

    def test_endpoint_option_beats_the_environment(self):
        """The panel setting must win over a base URL exported in the shell."""
        self.state.program(body=completion("ok"))
        self.env["SCRIBE_OPENAI_BASE_URL"] = "http://127.0.0.1:1/v1"  # nothing listens
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_OK, result.stderr)
        self.assertEqual(len(self.state.requests), 1)

    def test_environment_base_url_is_used_without_an_endpoint_option(self):
        self.state.program(body=completion("from env"))
        self.env["SCRIBE_OPENAI_BASE_URL"] = self.base_url
        result = subprocess.run(
            [sys.executable, SCRIBE, "run", "--stdin", "--no-copy", "--no-notify",
             "--no-history", "--backend", "openai", "--model", MODEL],
            input="x", capture_output=True, text=True, env=self.env, timeout=60)
        self.assertEqual(result.returncode, EXIT_OK, result.stderr)
        self.assertEqual(result.stdout, "from env\n")
        self.assertEqual(self.only_request()["path"], "/v1/chat/completions")

    def test_trailing_slash_on_the_endpoint_is_tolerated(self):
        self.state.program(body=completion("ok"))
        result = self.run_scribe("x", "--endpoint", self.base_url + "/")
        self.assertEqual(result.returncode, EXIT_OK, result.stderr)
        self.assertEqual(self.only_request()["path"], "/v1/chat/completions")

    # ------------------------------------------------------------- no key

    def test_without_a_key_no_authorization_header_is_sent(self):
        self.state.program(body=completion("local answer"))
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_OK, result.stderr)
        self.assertEqual(result.stdout, "local answer\n")
        self.assertNotIn("authorization", self.only_request()["headers"])

    def test_generic_openai_key_variable_is_also_read(self):
        self.state.program(body=completion("ok"))
        self.env["OPENAI_API_KEY"] = FAKE_KEY
        self.run_scribe("x")
        self.assertEqual(self.only_request()["headers"]["authorization"], "Bearer " + FAKE_KEY)

    # ------------------------------------------------------------- failures

    def test_401_is_a_config_error_with_the_providers_message(self):
        self.state.program(status=401, body={"error": {"message": "Incorrect API key provided"}})
        self.env["SCRIBE_OPENAI_API_KEY"] = FAKE_KEY
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_CONFIG, result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertIn("401", result.stderr)
        self.assertIn("Incorrect API key provided", result.stderr)
        self.assertNoTraceback(result)
        self.assertEqual(len(self.state.requests), 1)

    def test_401_without_a_json_body_still_gives_a_clean_message(self):
        self.state.program(status=401, raw=b"Unauthorized", content_type="text/plain")
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_CONFIG, result.stderr)
        self.assertIn("401", result.stderr)
        self.assertNoTraceback(result)

    def test_403_is_a_config_error_too(self):
        self.state.program(status=403, body={"error": {"message": "forbidden"}})
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_CONFIG, result.stderr)
        self.assertIn("403", result.stderr)

    def test_500_is_an_upstream_error(self):
        self.state.program(status=500, body={"error": {"message": "the model fell over"}})
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_UPSTREAM, result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertIn("500", result.stderr)
        self.assertIn("the model fell over", result.stderr)
        self.assertNoTraceback(result)

    def test_503_with_an_html_body_is_an_upstream_error(self):
        self.state.program(status=503, raw=b"<html>Service Unavailable</html>", content_type="text/html")
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_UPSTREAM, result.stderr)
        self.assertIn("503", result.stderr)
        self.assertNoTraceback(result)

    def test_malformed_json_response_is_an_upstream_error(self):
        self.state.program(raw=b'{"choices": [ {"mess')
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_UPSTREAM, result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertIn("Bad response", result.stderr)
        self.assertNoTraceback(result)

    def test_non_json_response_is_an_upstream_error(self):
        self.state.program(raw=b"<html>captive portal</html>", content_type="text/html")
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_UPSTREAM, result.stderr)
        self.assertNoTraceback(result)

    def test_response_without_choices_is_an_upstream_error(self):
        self.state.program(body={"choices": []})
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_UPSTREAM, result.stderr)
        self.assertIn("no choices", result.stderr)
        self.assertNoTraceback(result)

    def test_empty_content_is_an_upstream_error(self):
        self.state.program(body=completion("   "))
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_UPSTREAM, result.stderr)
        self.assertIn("no text", result.stderr)
        self.assertNoTraceback(result)

    def test_null_content_is_an_upstream_error(self):
        body = completion("x")
        body["choices"][0]["message"]["content"] = None
        self.state.program(body=body)
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_UPSTREAM, result.stderr)
        self.assertNoTraceback(result)

    def test_truncated_completion_is_reported_not_returned(self):
        body = completion("half a corr")
        body["choices"][0]["finish_reason"] = "length"
        self.state.program(body=body)
        result = self.run_scribe("x")
        self.assertEqual(result.returncode, EXIT_UPSTREAM, result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertIn("cut off", result.stderr)

    def test_json_array_response_is_an_error_not_a_traceback(self):
        self.state.program(raw=b"[1, 2, 3]")
        result = self.run_scribe("x")
        self.assertNotEqual(result.returncode, EXIT_OK)
        self.assertNoTraceback(result)

    def test_unreachable_endpoint_is_an_upstream_error(self):
        # Bind-and-close to get a port nothing is listening on.
        import socket
        with socket.socket() as probe:
            probe.bind(("127.0.0.1", 0))
            port = probe.getsockname()[1]
        result = self.run_scribe("x", "--endpoint", "http://127.0.0.1:%d/v1" % port)
        self.assertEqual(result.returncode, EXIT_UPSTREAM, result.stderr)
        self.assertIn("Could not reach", result.stderr)
        self.assertNoTraceback(result)

    # ------------------------------------------------------------- doctor

    def test_doctor_check_probes_models_with_the_key(self):
        self.state.program(body={"data": [{"id": "b-model"}, {"id": "a-model"}]})
        self.env["SCRIBE_OPENAI_API_KEY"] = FAKE_KEY
        result = subprocess.run(
            [sys.executable, os.path.join(PLUGIN_DIR, "backends", "openai"),
             "--check", "--endpoint", self.base_url],
            capture_output=True, text=True, env=self.env, timeout=60)
        self.assertEqual(result.returncode, EXIT_OK, result.stderr)
        request = self.only_request()
        self.assertEqual(request["method"], "GET")
        self.assertEqual(request["path"], "/v1/models")
        self.assertEqual(request["headers"]["authorization"], "Bearer " + FAKE_KEY)
        self.assertIn("a-model, b-model", result.stdout)
        self.assertNotIn(FAKE_KEY, result.stdout)  # only the last four characters


if __name__ == "__main__":
    unittest.main()
