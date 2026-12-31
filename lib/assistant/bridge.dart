/// Le relais entre Claude Desktop, qui parle par l'entrée standard, et
/// Filiation, qui répond en HTTP. Écrit pour Node, fourni avec Claude Desktop.
library;

import 'dart:convert';

import '../update.dart' show appVersion;

String bridgeScript(String connectionFile, {required List<Map<String, dynamic>> tools, required String instructions}) => _js
    .replaceFirst('__FILE__', jsonEncode(connectionFile))
    .replaceFirst('__TOOLS__', jsonEncode(tools))
    .replaceFirst('__INSTRUCTIONS__', jsonEncode(instructions))
    .replaceFirst('__VERSION__', jsonEncode(appVersion));

const _js = r'''
"use strict";
const fs = require("fs"), http = require("http"), readline = require("readline");
const FILE = __FILE__;
const TOOLS = __TOOLS__;
const INSTRUCTIONS = __INSTRUCTIONS__;
const INFO = { name: "filiation", title: "Filiation", version: __VERSION__ };
const NS = "io.modelcontextprotocol/", MODERN = "2026-07-28";
const LEGACY = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"];
const CLOSED = "Filiation is not reachable. Ask the user to open Filiation and to turn on the connection in the menu, under AI assistants.";

// Le port et la clé peuvent changer : le fichier est relu à chaque demande.
function ask(message) {
  return new Promise((resolve, reject) => {
    const c = JSON.parse(fs.readFileSync(FILE, "utf8"));
    const body = Buffer.from(JSON.stringify(message));
    const p = message.params || {}, version = (p._meta || {})[NS + "protocolVersion"];
    const headers = { "Content-Type": "application/json", Accept: "application/json, text/event-stream", "Content-Length": body.length, Authorization: "Bearer " + c.token };
    if (version) {
      headers["MCP-Protocol-Version"] = version;
      headers["Mcp-Method"] = message.method;
      if (p.name) headers["Mcp-Name"] = "=?base64?" + Buffer.from(String(p.name)).toString("base64") + "?=";
    }
    const q = http.request({ host: "127.0.0.1", port: c.port, path: "/mcp", method: "POST", headers, timeout: 60000 }, (r) => {
      const parts = [];
      r.on("data", (d) => parts.push(d));
      r.on("error", reject);
      r.on("end", () => {
        if (r.statusCode === 202) return resolve(null);
        try {
          const j = JSON.parse(Buffer.concat(parts).toString("utf8"));
          j && j.jsonrpc && j.id === message.id ? resolve(j) : reject(new Error("unexpected answer"));
        } catch (e) { reject(e); }
      });
    });
    q.on("timeout", () => q.destroy(new Error("timeout")));
    q.on("error", reject);
    q.end(body);
  });
}

// La liste laissée par le dernier Filiation ouvert. L'extension, elle, garde la
// liste du jour où elle a été installée : elle ne sert qu'en dernier recours.
function latest() {
  try {
    const c = JSON.parse(fs.readFileSync(FILE, "utf8"));
    if (Array.isArray(c.tools) && c.tools.length) return { tools: c.tools, instructions: String(c.instructions || INSTRUCTIONS) };
  } catch (e) {}
  return { tools: TOOLS, instructions: INSTRUCTIONS };
}

// Filiation fermé : l'assistant connaît quand même les outils, et sait quoi dire.
function offline(m) {
  const p = m.params || {}, version = (p._meta || {})[NS + "protocolVersion"], modern = !!version || m.method === "server/discover";
  const cache = modern ? { ttlMs: 0, cacheScope: "private" } : {};
  const wrap = (r) => ({ jsonrpc: "2.0", id: m.id, result: modern ? Object.assign(r, { resultType: "complete", _meta: { [NS + "serverInfo"]: INFO } }) : r });
  const fail = (code, message, data) => ({ jsonrpc: "2.0", id: m.id, error: Object.assign({ code, message }, data && { data }) });
  if (version && version !== MODERN) return fail(-32022, "Unsupported protocol version", { supported: [MODERN].concat(LEGACY), requested: version });
  switch (m.method) {
    case "initialize": return wrap({ protocolVersion: LEGACY.includes(p.protocolVersion) ? p.protocolVersion : LEGACY[0], capabilities: { tools: {} }, serverInfo: INFO, instructions: latest().instructions });
    case "server/discover": return wrap(Object.assign({ supportedVersions: [MODERN].concat(LEGACY), capabilities: { tools: {} }, instructions: latest().instructions }, cache));
    case "ping": return wrap({});
    case "tools/list": return wrap(Object.assign({ tools: latest().tools }, cache));
    case "tools/call": return wrap({ content: [{ type: "text", text: CLOSED }], isError: true });
    default: return fail(-32601, "Unknown method: " + m.method);
  }
}

readline.createInterface({ input: process.stdin, terminal: false }).on("line", async (line) => {
  if (!line.trim()) return;
  let m;
  try { m = JSON.parse(line); } catch (e) {
    process.stdout.write(JSON.stringify({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "Not JSON" } }) + "\n");
    return;
  }
  if (!m || typeof m !== "object" || m.id === undefined || !m.method) return;
  let answer;
  try { answer = await ask(m); } catch (e) { answer = offline(m); }
  if (answer) process.stdout.write(JSON.stringify(answer) + "\n");
});
''';
