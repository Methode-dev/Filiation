/// Serveur MCP local (Model Context Protocol), en HTTP sur cet ordinateur seul.
///
/// Deux générations du protocole coexistent : celle à poignée de main
/// (jusqu'à 2025-11-25) et celle sans session (2026-07-28).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../update.dart' show appVersion;

const _modern = '2026-07-28';
const _legacy = ['2025-11-25', '2025-06-18', '2025-03-26', '2024-11-05'];
const _ns = 'io.modelcontextprotocol';
const _maxBody = 1 << 20;

/// Message rendu à l'assistant, qui peut corriger sa demande.
/// Une réponse qui se regarde au lieu de se lire.
class ImageAnswer {
  final Uint8List jpeg;
  final String text;

  /// Le fichier d'origine, gardé ici : l'assistant ne reçoit que l'image réduite.
  final String? file;
  ImageAnswer(this.jpeg, this.text, {this.file});
}

class ToolError implements Exception {
  final String message;
  ToolError(this.message);
}

class _Refusal implements Exception {
  final int status, code;
  final String message;
  final Object? data;
  _Refusal(this.status, this.code, this.message, [this.data]);
}

class McpServer {
  final String token, instructions;
  final List<Map<String, dynamic>> tools;
  final Future<Object> Function(String tool, Map<String, dynamic> args, String client) call;
  McpServer({required this.token, required this.instructions, required this.tools, required this.call});

  HttpServer? _http;
  String _client = '';
  int? get port => _http?.port;

  /// Reprend [wanted] s'il est libre, pour que l'adresse ne change pas.
  Future<int> start([int wanted = 0]) async {
    try {
      _http = await HttpServer.bind(InternetAddress.loopbackIPv4, wanted);
    } on SocketException {
      _http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }
    _http!.listen((r) => unawaited(_serve(r)), onError: (_) {});
    return port!;
  }

  Future<void> stop() async {
    final h = _http;
    _http = null;
    await h?.close(force: true);
  }

  Future<void> _serve(HttpRequest q) async {
    final a = q.response;
    try {
      final (status, body) = await _answer(q);
      a.statusCode = status;
      if (body != null) {
        a.headers.contentType = ContentType.json;
        a.write(jsonEncode(body));
      }
    } on _Refusal catch (e) {
      a.statusCode = e.status;
      if (e.status == 401) a.headers.set(HttpHeaders.wwwAuthenticateHeader, 'Bearer');
      if (e.status == 405) a.headers.set(HttpHeaders.allowHeader, 'POST');
      a.headers.contentType = ContentType.json;
      a.write(jsonEncode(_error(null, e.code, e.message, e.data)));
    } catch (_) {
      a.statusCode = 500;
    }
    try {
      await a.close();
    } catch (_) {
      // Le client est déjà parti.
    }
  }

  static bool _local(String host) => const {'127.0.0.1', 'localhost'}.contains(host);

  /// Durée indépendante du premier caractère faux.
  bool _known(String? given) {
    final want = 'Bearer $token', got = given ?? '';
    var diff = want.length ^ got.length;
    for (var i = 0; i < want.length; i++) {
      diff |= want.codeUnitAt(i) ^ (i < got.length ? got.codeUnitAt(i) : 0);
    }
    return diff == 0;
  }

  Future<(int, Object?)> _answer(HttpRequest q) async {
    // Une page web ne doit pas pouvoir atteindre l'arbre par un détour de nom.
    final host = Uri.tryParse('http://${q.headers.value(HttpHeaders.hostHeader) ?? ''}');
    final origin = q.headers.value('origin');
    if (host == null || !_local(host.host) || host.port != port || (origin != null && !_local(Uri.tryParse(origin)?.host ?? ''))) {
      throw _Refusal(403, -32600, 'Forbidden origin');
    }
    if (!_known(q.headers.value(HttpHeaders.authorizationHeader))) throw _Refusal(401, -32600, 'Missing or wrong key');
    if (q.uri.path != '/mcp') throw _Refusal(404, -32600, 'Unknown path');
    if (q.method != 'POST') throw _Refusal(405, -32600, 'Use POST');
    final bytes = BytesBuilder(copy: false);
    await for (final part in q.timeout(const Duration(seconds: 20))) {
      bytes.add(part);
      if (bytes.length > _maxBody) throw _Refusal(413, -32600, 'Request too large');
    }
    Object? j;
    try {
      j = jsonDecode(utf8.decode(bytes.takeBytes()));
    } on FormatException {
      throw _Refusal(400, -32700, 'Not JSON');
    }
    if (j is List) {
      final all = [for (final m in j) (await _message(m, q.headers)).$2].nonNulls.toList();
      return all.isEmpty ? (202, null) : (200, all);
    }
    return _message(j, q.headers);
  }

  Future<(int, Object?)> _message(Object? j, HttpHeaders h) async {
    if (j is! Map || j['method'] is! String) {
      // Les réponses d'un client ancien n'appellent rien.
      if (j is Map && (j.containsKey('result') || j.containsKey('error'))) return (202, null);
      throw _Refusal(400, -32600, 'Not a JSON-RPC request');
    }
    final method = j['method'] as String, id = j['id'];
    if (id == null) return (202, null);
    final params = j['params'] is Map ? (j['params'] as Map).cast<String, dynamic>() : <String, dynamic>{};
    final meta = params['_meta'] is Map ? params['_meta'] as Map : const {};
    final version = meta['$_ns/protocolVersion'], header = h.value('mcp-protocol-version');
    final modern = version != null || method == 'server/discover';
    try {
      if (modern) {
        _checkHeaders(method, params, '$version', h);
      } else if (header != null && !_legacy.contains(header)) {
        throw _Refusal(400, -32022, 'Unsupported protocol version', {'supported': [_modern, ..._legacy], 'requested': header});
      }
      final info = modern ? meta['$_ns/clientInfo'] : method == 'initialize' ? params['clientInfo'] : null;
      if (info is Map && info['name'] is String) _client = (info['name'] as String).replaceAll(RegExp(r'[\x00-\x1F]'), ' ').trim();
      if (_client.length > 40) _client = _client.substring(0, 40);
      final r = await _run(method, params, modern);
      if (modern) {
        r['resultType'] = 'complete';
        r['_meta'] = {'$_ns/serverInfo': _info};
      }
      return (200, {'jsonrpc': '2.0', 'id': id, 'result': r});
    } on _Refusal catch (e) {
      return (modern || e.status == 400 ? e.status : 200, _error(id, e.code, e.message, e.data));
    }
  }

  void _checkHeaders(String method, Map<String, dynamic> params, String version, HttpHeaders h) {
    void same(String name, String want) {
      var got = h.value(name);
      final m = got == null ? null : RegExp(r'^=\?base64\?(.*)\?=$').firstMatch(got);
      if (m != null) {
        try {
          got = utf8.decode(base64.decode(m[1]!));
        } on FormatException {
          got = null;
        }
      }
      if (got != want) throw _Refusal(400, -32020, 'Header mismatch: $name');
    }

    same('mcp-protocol-version', version);
    if (version != _modern) throw _Refusal(400, -32022, 'Unsupported protocol version', {'supported': [_modern, ..._legacy], 'requested': version});
    same('mcp-method', method);
    if (method == 'tools/call') same('mcp-name', '${params['name']}');
  }

  static const _info = {'name': 'filiation', 'title': 'Filiation', 'version': appVersion};
  Future<Map<String, dynamic>> _run(String method, Map<String, dynamic> params, bool modern) async {
    switch (method) {
      case 'initialize':
        final asked = params['protocolVersion'];
        return {
          'protocolVersion': _legacy.contains(asked) ? asked : _legacy.first,
          'capabilities': {'tools': <String, dynamic>{}},
          'serverInfo': _info,
          'instructions': instructions
        };
      case 'server/discover':
        return {
          'supportedVersions': [_modern, ..._legacy],
          'capabilities': {'tools': <String, dynamic>{}},
          'instructions': instructions,
          'ttlMs': 3600000,
          'cacheScope': 'private'
        };
      case 'ping':
        return {};
      case 'tools/list':
        return {
          'tools': tools,
          if (modern) ...{'ttlMs': 3600000, 'cacheScope': 'private'}
        };
      case 'tools/call':
        final name = params['name'];
        if (!tools.any((t) => t['name'] == name)) throw _Refusal(modern ? 400 : 200, -32602, 'Unknown tool: $name');
        final args = params['arguments'];
        try {
          final r = await call(name as String, args is Map ? args.cast<String, dynamic>() : {}, _client);
          if (r is ImageAnswer) {
            return {
              'content': [
                {'type': 'image', 'data': base64Encode(r.jpeg), 'mimeType': 'image/jpeg'},
                {'type': 'text', 'text': r.text}
              ],
              'isError': false
            };
          }
          return _text(jsonEncode(r), false);
        } on ToolError catch (e) {
          return _text(e.message, true);
        } catch (e) {
          return _text('Filiation could not answer this request.', true);
        }
      default:
        throw _Refusal(404, -32601, 'Unknown method: $method');
    }
  }

  static Map<String, dynamic> _text(String t, bool failed) => {
        'content': [
          {'type': 'text', 'text': t}
        ],
        'isError': failed
      };

  static Map<String, dynamic> _error(Object? id, int code, String message, [Object? data]) => {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message, if (data != null) 'data': data}
      };
}
