/// Lecture seule d'une base SQLite, écrite d'après le format publié
/// (sqlite.org/fileformat2.html). Le fichier n'est jamais modifié.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class SqliteException implements Exception {
  final String message;
  SqliteException(this.message);
  @override
  String toString() => message;
}

/// Une ligne : les colonnes se demandent par leur nom, sans égard à la casse.
class Row {
  final Map<String, Object?> _values;
  Row(this._values);
  Object? operator [](String column) => _values[column.toLowerCase()];

  /// Un texte utile, sinon null.
  String? text(String column) {
    final v = this[column];
    final s = v == null || v is Uint8List ? '' : '$v'.replaceAll('\u0000', '').trim();
    return s.isEmpty ? null : s;
  }

  double? number(String column) => switch (this[column]) { num n => n.toDouble(), String s => double.tryParse(s.trim().replaceFirst(',', '.')), _ => null };

  /// Un renvoi vers une autre table : 0 et moins valent « aucun ».
  int? ref(String column) {
    final n = switch (this[column]) { int n => n, String s => int.tryParse(s.trim()), _ => null };
    return n == null || n <= 0 ? null : n;
  }
}

class _Table {
  final int root;
  final List<String> columns;
  final int? rowid; // colonne INTEGER PRIMARY KEY, rangée à part
  final bool plain;
  _Table(this.root, this.columns, this.rowid, this.plain);
}

class Sqlite {
  final RandomAccessFile _file;
  final int _size, _usable, _pages;
  final int _encoding;
  final Map<int, Uint8List> _cache = {};
  final Map<String, _Table> _tables = {};
  Sqlite._(this._file, this._size, this._usable, this._pages, this._encoding);

  static bool isSqlite(File f) {
    final r = f.openSync();
    try {
      return latin1.decode(r.readSync(16)) == 'SQLite format 3\u0000';
    } finally {
      r.closeSync();
    }
  }

  static Sqlite open(File f) {
    final r = f.openSync();
    try {
      final h = r.readSync(100);
      if (h.length < 100 || latin1.decode(h.sublist(0, 16)) != 'SQLite format 3\u0000') throw SqliteException('not SQLite');
      final d = ByteData.sublistView(h);
      final raw = d.getUint16(16), size = raw == 1 ? 65536 : raw;
      if (size < 512 || size & (size - 1) != 0 || size - h[20] < 480) throw SqliteException('page size');
      final db = Sqlite._(r, size, size - h[20], r.lengthSync() ~/ size, d.getUint32(56));
      for (final row in db._walk(1, const ['type', 'name', 'tbl_name', 'rootpage', 'sql'], null, null)) {
        final sql = row.text('sql'), name = row.text('name'), root = row.ref('rootpage');
        if (row.text('type') != 'table' || sql == null || name == null || root == null) continue;
        final t = _describe(sql, root);
        if (t != null) db._tables[name.toLowerCase()] = t;
      }
      return db;
    } catch (_) {
      r.closeSync();
      rethrow;
    }
  }

  void close() => _file.closeSync();

  bool has(String table) => _tables.containsKey(table.toLowerCase());
  List<String> columns(String table) => _tables[table.toLowerCase()]?.columns ?? const [];

  /// Les lignes de [table], réduites aux colonnes [only]. Rien si elle manque.
  Iterable<Row> rows(String table, [List<String>? only]) {
    final t = _tables[table.toLowerCase()];
    if (t == null) return const [];
    if (!t.plain) throw SqliteException('WITHOUT ROWID: $table');
    return _walk(t.root, t.columns, t.rowid, only == null ? null : {for (final c in only) c.toLowerCase()});
  }

  // ------------------------------------------------------------- description

  static _Table? _describe(String sql, int root) {
    final open = sql.indexOf('(');
    if (open < 0 || !RegExp(r'^\s*CREATE\s+TABLE', caseSensitive: false).hasMatch(sql)) return null;
    final parts = <String>[], cur = StringBuffer();
    var depth = 0, i = open + 1, end = sql.length;
    for (; i < sql.length; i++) {
      final c = sql[i];
      if (c == '-' && sql.startsWith('--', i)) {
        final n = sql.indexOf('\n', i);
        i = n < 0 ? sql.length : n;
        cur.write(' ');
      } else if (sql.startsWith('/*', i)) {
        final n = sql.indexOf('*/', i + 2);
        i = n < 0 ? sql.length : n + 1;
        cur.write(' ');
      } else if (c == "'" || c == '"' || c == '`' || c == '[') {
        final n = sql.indexOf(c == '[' ? ']' : c, i + 1);
        final to = n < 0 ? sql.length - 1 : n;
        cur.write(sql.substring(i, to + 1));
        i = to;
      } else if (c == '(') {
        depth++;
        cur.write(c);
      } else if (c == ')' && depth == 0) {
        end = i;
        break;
      } else if (c == ')') {
        depth--;
        cur.write(c);
      } else if (c == ',' && depth == 0) {
        parts.add('$cur'.trim());
        cur.clear();
      } else {
        cur.write(c);
      }
    }
    if ('$cur'.trim().isNotEmpty) parts.add('$cur'.trim());
    final columns = <String>[], types = <String>[];
    int? rowid;
    String? key;
    for (final part in parts) {
      final m = RegExp(r'^("[^"]*"|`[^`]*`|\[[^\]]*\]|' "'[^']*'" r'|[^\s(]+)\s*(.*)$', dotAll: true).firstMatch(part);
      if (m == null) continue;
      final quoted = '"`[\''.contains(m[1]![0]), name = quoted ? m[1]!.substring(1, m[1]!.length - 1) : m[1]!;
      if (!quoted && const {'CONSTRAINT', 'PRIMARY', 'UNIQUE', 'CHECK', 'FOREIGN'}.contains(name.toUpperCase())) {
        key ??= RegExp(r'PRIMARY\s+KEY\s*\(\s*["`\[]?(\w+)["`\]]?\s*(?:ASC\s*)?\)', caseSensitive: false).firstMatch(part)?[1];
        continue;
      }
      if (RegExp(r'^INTEGER\b(?!\s*\().*\bPRIMARY\s+KEY\b(?!\s+DESC)', caseSensitive: false, dotAll: true).hasMatch(m[2]!)) rowid = columns.length;
      columns.add(name);
      types.add(m[2]!);
    }
    if (rowid == null && key != null) {
      final at = columns.indexWhere((c) => c.toLowerCase() == key!.toLowerCase());
      if (at >= 0 && RegExp(r'^INTEGER\b(?!\s*\()', caseSensitive: false).hasMatch(types[at])) rowid = at;
    }
    final tail = end < sql.length ? sql.substring(end) : '';
    return _Table(root, columns, rowid, !RegExp(r'WITHOUT\s+ROWID', caseSensitive: false).hasMatch(tail));
  }

  // ------------------------------------------------------------------- pages

  Uint8List _page(int n) {
    if (n < 1 || n > _pages) throw SqliteException('page $n');
    final known = _cache[n];
    if (known != null) return known;
    if (_cache.length > 4000) _cache.clear();
    _file.setPositionSync((n - 1) * _size);
    final b = _file.readSync(_size);
    if (b.length < _size) throw SqliteException('page $n');
    return _cache[n] = b;
  }

  static (int, int) _varint(Uint8List b, int at) {
    var v = 0;
    for (var i = 0; i < 8; i++) {
      final x = b[at + i];
      v = (v << 7) | (x & 0x7F);
      if (x < 0x80) return (v, at + i + 1);
    }
    return ((v << 8) | b[at + 8], at + 9);
  }

  Iterable<Row> _walk(int root, List<String> columns, int? rowid, Set<String>? only) sync* {
    final names = [for (final c in columns) c.toLowerCase()];
    final keep = [for (final n in names) only == null || only.contains(n)];
    final stack = [root], seen = <int>{};
    while (stack.isNotEmpty) {
      final n = stack.removeLast();
      if (!seen.add(n)) throw SqliteException('loop');
      final b = _page(n), d = ByteData.sublistView(b), at = n == 1 ? 100 : 0;
      final kind = b[at], cells = d.getUint16(at + 3);
      if (kind == 5) {
        final kids = [for (var i = 0; i < cells; i++) d.getUint32(d.getUint16(at + 12 + 2 * i)), d.getUint32(at + 8)];
        stack.addAll(kids.reversed);
      } else if (kind == 13) {
        for (var i = 0; i < cells; i++) {
          var (size, p) = _varint(b, d.getUint16(at + 8 + 2 * i));
          final (id, q) = _varint(b, p);
          final values = _record(_payload(b, q, size), names, keep);
          if (rowid != null && keep[rowid]) values[names[rowid]] = id;
          yield Row(values);
        }
      } else {
        throw SqliteException('page type $kind');
      }
    }
  }

  Uint8List _payload(Uint8List b, int at, int size) {
    if (size < 0 || size > _pages * _size) throw SqliteException('record size');
    final max = _usable - 35;
    if (size <= max) {
      if (at + size > b.length) throw SqliteException('record size');
      return Uint8List.sublistView(b, at, at + size);
    }
    final min = (_usable - 12) * 32 ~/ 255 - 23, k = min + (size - min) % (_usable - 4), local = k <= max ? k : min;
    if (at + local + 4 > b.length) throw SqliteException('record size');
    final out = Uint8List(size)..setRange(0, local, b, at);
    var done = local, next = ByteData.sublistView(b).getUint32(at + local);
    while (done < size) {
      final o = _page(next), n = size - done < _usable - 4 ? size - done : _usable - 4;
      out.setRange(done, done + n, o, 4);
      done += n;
      next = ByteData.sublistView(o).getUint32(0);
    }
    return out;
  }

  Map<String, Object?> _record(Uint8List r, List<String> names, List<bool> keep) {
    final d = ByteData.sublistView(r), out = <String, Object?>{};
    var (head, h) = _varint(r, 0);
    var at = head;
    for (var i = 0; h < head && i < names.length; i++) {
      final (type, next) = _varint(r, h);
      h = next;
      final size = switch (type) { 0 || 8 || 9 => 0, <= 4 => type, 5 => 6, 6 || 7 => 8, _ => (type - 12) >> 1 };
      if (type == 10 || type == 11 || at + size > r.length) throw SqliteException('record');
      if (keep[i]) {
        out[names[i]] = switch (type) {
          0 => null,
          1 => d.getInt8(at),
          2 => d.getInt16(at),
          3 => (d.getInt8(at) << 16) | d.getUint16(at + 1),
          4 => d.getInt32(at),
          5 => (d.getInt16(at) << 32) | d.getUint32(at + 2),
          6 => d.getInt64(at),
          7 => d.getFloat64(at),
          8 => 0,
          9 => 1,
          _ when type.isEven => Uint8List.fromList(Uint8List.sublistView(r, at, at + size)),
          _ => _text(Uint8List.sublistView(r, at, at + size)),
        };
      }
      at += size;
    }
    return out;
  }

  String _text(Uint8List b) {
    if (_encoding != 2 && _encoding != 3) return utf8.decode(b, allowMalformed: true);
    final d = ByteData.sublistView(b), e = _encoding == 2 ? Endian.little : Endian.big;
    return String.fromCharCodes([for (var i = 0; i + 1 < b.length; i += 2) d.getUint16(i, e)]);
  }
}
