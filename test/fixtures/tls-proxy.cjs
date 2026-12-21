#!/usr/bin/env node
// A tiny self-signed HTTPS LiteLLM (OpenAI-compatible) proxy for TLS 2e
// verification. Serves just enough of the OpenAI-compatible surface for the
// LiteLLM plugin's discovery phase:
//   GET /v1/models        -> JSON array of model catalog entries
//   GET /v1/models/{id}   -> a single model info object
//   GET /v1/model/info    -> JSON array of management-host info entries
//
// The cert is self-signed, generated on first run with the `openssl` CLI into
// test/fixtures/tls/ (gitignored). The plugin is configured with
// `insecure-tls: on` (NODE_TLS_REJECT_UNAUTHORIZED=0), so it talks to this
// server without a CA. Without that knob the TLS handshake fails; with it,
// discovery + completion succeed.
const https = require("https");
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const PORT = Number(process.argv[2] || 8443);
const HOST = process.argv[3] || "0.0.0.0";
const CERT_DIR = path.join(__dirname, "..", "fixtures", "tls");
const CERT = path.join(CERT_DIR, "2e-server.crt");
const KEY = path.join(CERT_DIR, "2e-server.key");

// Generate the self-signed cert/key once if they are not on disk yet.
function ensureCert() {
  if (fs.existsSync(CERT) && fs.existsSync(KEY)) return;
  fs.mkdirSync(CERT_DIR, { recursive: true });
  execFileSync(
    "openssl",
    [
      "req", "-x509", "-newkey", "rsa:2048", "-nodes",
      "-keyout", KEY, "-out", CERT, "-days", "825",
      "-subj", "/CN=tls.2e.local/O=2e Fixture/C=US",
      "-addext", "subjectAltName=DNS:tls.2e.local,DNS:localhost,IP:127.0.0.1",
    ],
    { stdio: "ignore" }
  );
}
ensureCert();

const MODELS = [
  {
    id: "qwen-ollama",
    name: "Qwen Ollama",
    provider: "ollama",
    context_window: 4096,
    description: "Qwen via the local Ollama endpoint",
    capabilities: ["chat", "completion"],
    input: { modalities: ["text"] },
    pricing: { input: 0, output: 0, cache_read: 0, cache_write: 0 },
  },
  {
    id: "gpt-4o-mini",
    name: "GPT-4o mini",
    provider: "openai",
    context_window: 128000,
    description: "GPT-4o mini",
    capabilities: ["chat", "vision"],
    input: { modalities: ["text", "image"] },
    pricing: { input: 0, output: 0, cache_read: 0, cache_write: 0 },
  },
];

function send(res, code, obj) {
  const body = Buffer.from(JSON.stringify(obj));
  res.writeHead(code, {
    "Content-Type": "application/json",
    "Content-Length": body.length,
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve) => {
    const chunks = [];
    req.on("data", (c) => chunks.push(c));
    req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")));
  });
}

const server = https.createServer({ cert: fs.readFileSync(CERT), key: fs.readFileSync(KEY) }, async (req, res) => {
  const p = (req.url || "").replace(/\/+$/, "") || "/";
  console.log(`REQ ${req.method} ${req.url} auth=${req.headers.authorization ? "present" : "none"} ua=${req.headers["user-agent"] || "-"}`);
  if (req.url === "/v1/models") {
    return send(res, 200, MODELS);
  }
  // /v1/models/{id}
  if (p === "/v1/models" && req.url.startsWith("/v1/models/")) {
    const mid = req.url.slice("/v1/models/".length);
    const m = MODELS.find((x) => x.id === mid);
    if (m) return send(res, 200, m);
    return send(res, 404, { error: `model '${mid}' not found` });
  }
  if (req.url === "/v1/model/info") {
    return send(res, 200, [{ management_base_url: "https://tls.2e.local", display_name: "Management" }]);
  }
  // Minimal OpenAI-compatible chat completion so the "completion succeeds" half
  // of the verification can run. Supports both streaming (SSE, what the
  // OpenAI-compatible client asks for by default) and non-streaming JSON.
  if (p === "/v1/chat/completions") {
    const raw = await readBody(req);
    let body = {};
    try {
      body = JSON.parse(raw || "{}");
    } catch {}
    const model = body.model || "qwen-ollama";
    const created = Math.floor(Date.now() / 1000);
    const text = "PONG";
    if (body.stream) {
      res.writeHead(200, {
        "Content-Type": "text/event-stream",
        "Cache-Control": "no-cache",
        Connection: "keep-alive",
      });
      const chunk = (delta, finish) =>
        `data: ${JSON.stringify({
          id: "chatcmpl-2e-" + created,
          object: "chat.completion.chunk",
          created,
          model,
          choices: [{ index: 0, delta, finish_reason: finish }],
        })}\n\n`;
      res.write(chunk({ role: "assistant", content: text }, null));
      res.write(chunk({}, "stop"));
      res.write("data: [DONE]\n\n");
      res.end();
      return;
    }
    return send(res, 200, {
      id: "chatcmpl-2e-" + created,
      object: "chat.completion",
      created,
      model,
      choices: [
        {
          index: 0,
          message: { role: "assistant", content: text },
          finish_reason: "stop",
        },
      ],
      usage: { prompt_tokens: 5, completion_tokens: 1, total_tokens: 6 },
    });
  }
  send(res, 404, { error: "not found" });
}).on("error", (e) => {
  console.error("tls-proxy error:", e.message);
  process.exit(1);
});

server.listen(PORT, HOST, () => {
  console.log(`tls-proxy listening on https://${HOST}:${PORT} (self-signed cert: ${path.basename(CERT)})`);
});
