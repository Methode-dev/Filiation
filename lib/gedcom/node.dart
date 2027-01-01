/// Lecture et écriture du format GEDCOM, sans interprétation.
///
/// Le fichier est gardé sous forme d'arbre de lignes. Tout ce que le logiciel
/// ne connaît pas (balises d'Heredis, de Gramps…) y reste et repart tel quel
/// à l'enregistrement.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../i18n.dart';
import 'charsets.dart';

class GedNode {
  String tag;
  String? xref;
  String value;
  final List<GedNode> children;

  GedNode(this.tag, {this.xref, this.value = '', List<GedNode>? children})
      : children = children ?? [];

  /// Valeur d'un pointeur (`@I12@` donne `I12`), sinon null.
  String? get pointer =>
      value.length > 2 && value.startsWith('@') && value.endsWith('@') && !value.startsWith('@#')
          ? value.substring(1, value.length - 1)
          : null;

  GedNode? child(String tag) {
    for (final c in children) {
      if (c.tag == tag) return c;
    }
    return null;
  }

  Iterable<GedNode> all(String tag) => children.where((c) => c.tag == tag);

  String? text(String tag) {
    final v = child(tag)?.value.trim();
    return v == null || v.isEmpty ? null : v;
  }

  GedNode add(String tag, [String value = '']) {
    final n = GedNode(tag, value: value);
    children.add(n);
    return n;
  }

  /// Pose, remplace ou retire (valeur vide) une valeur simple.
  /// Un nœud qui porte encore des sous-lignes est conservé.
  void setText(String tag, String? value) {
    final v = value?.trim() ?? '';
    final existing = child(tag);
    if (v.isEmpty) {
      if (existing == null) return;
      if (existing.children.isEmpty) {
        children.remove(existing);
      } else {
        existing.value = '';
      }
    } else if (existing != null) {
      existing.value = v;
    } else {
      add(tag, v);
    }
  }

  GedNode clone() => GedNode(tag,
      xref: xref, value: value, children: [for (final c in children) c.clone()]);
}

class GedcomFormatException implements Exception {
  final String _fr;
  final String? _en;

  /// La langue se choisit à l'affichage : la lecture se fait dans un autre
  /// isolat, qui ne connaît pas celle de l'application.
  String get message => isFrench ? _fr : _en ?? _fr;
  GedcomFormatException(this._fr, [this._en]);
  @override
  String toString() => message;
}

// Une norme limite les niveaux à 99 : « 1850 mariage » est la suite d'une note.
final _line = RegExp(r'^\s*(\d{1,2})\s+(?:@([^@\s][^@]*)@\s+)?([A-Za-z0-9_]+)(?:[ \t](.*))?$');

/// [renamed] reçoit les numéros portés par plusieurs fiches. La première garde
/// le sien ; les suivantes en reçoivent un autre, toujours le même, pour
/// qu'aucune ne cache les autres.
List<GedNode> parseGedcom(String text, {List<String>? renamed}) {
  final roots = <GedNode>[];
  final stack = <GedNode>[];
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  for (final raw in text.split(RegExp(r'\r\n|\n|\r'))) {
    if (raw.trim().isEmpty) continue;
    final m = _line.firstMatch(raw);
    final level = m == null ? null : int.parse(m[1]!);
    if (m == null || level! > stack.length) {
      // Certains logiciels coupent une note en plein milieu : la ligne orpheline
      // appartient à la précédente.
      if (stack.isEmpty) {
        throw GedcomFormatException('Ce fichier ne ressemble pas à un GEDCOM.', 'This file does not look like a GEDCOM.');
      }
      stack.last.value += '\n$raw';
      continue;
    }
    final tag = m[3]!.toUpperCase();
    final value = m[4] ?? '';
    stack.length = level;
    if (level > 0 && (tag == 'CONT' || tag == 'CONC')) {
      final parent = stack.last;
      parent.value += tag == 'CONT' ? '\n$value' : value;
      // Garde le niveau occupé pour les lignes orphelines qui suivraient.
      continue;
    }
    final node = GedNode(tag, xref: m[2], value: value);
    if (level == 0) {
      roots.add(node);
    } else {
      stack.last.children.add(node);
    }
    stack.add(node);
  }
  if (roots.isEmpty || roots.first.tag != 'HEAD') {
    throw GedcomFormatException('Ce fichier ne ressemble pas à un GEDCOM.', 'This file does not look like a GEDCOM.');
  }
  final v7 = isVersion7(roots);
  void unescape(GedNode n) {
    if (n.value.contains('@') && n.pointer == null) {
      if (v7) {
        n.value = n.value
            .split('\n')
            .map((l) => l.startsWith('@@') ? l.substring(1) : l)
            .join('\n');
      } else {
        n.value = n.value.replaceAll('@@', '@');
      }
    }
    n.children.forEach(unescape);
  }

  roots.forEach(unescape);
  final taken = <String>{}, twins = <GedNode>[];
  for (final r in roots) {
    if (r.xref != null && !taken.add(r.xref!)) twins.add(r);
  }
  for (final r in twins) {
    var n = 2;
    while (!taken.add('${r.xref}_$n')) {
      n++;
    }
    renamed?.add(r.xref!);
    r.xref = '${r.xref}_$n';
  }
  return roots;
}

bool isVersion7(List<GedNode> roots) =>
    (roots.firstOrNull?.child('GEDC')?.text('VERS') ?? '').startsWith('7');

String writeGedcom(List<GedNode> roots) {
  final v7 = isVersion7(roots);
  final out = StringBuffer('\uFEFF');

  String escape(String s) => v7
      ? (s.startsWith('@') ? '@$s' : s)
      : s.replaceAllMapped(RegExp('@'), (_) => '@@');

  void write(GedNode n, int level) {
    out.write('$level ');
    if (n.xref != null) out.write('@${n.xref}@ ');
    out.write(n.tag);
    // Les séquences de calendrier « @#DFRENCH R@ » ne doivent pas être doublées.
    final raw = n.pointer != null || (n.tag == 'DATE' && n.value.contains('@#'));
    final lines = n.value.split('\n');
    for (var i = 0; i < lines.length; i++) {
      var rest = raw ? lines[i] : escape(lines[i]);
      if (i > 0) out.write('${level + 1} CONT');
      while (!v7 && rest.length > 240) {
        var cut = 240;
        // Ni sur une espace (souvent perdue à la relecture), ni dans un « @@ »,
        // ni au milieu d'un caractère codé sur deux unités.
        while (cut > 1 &&
            (rest[cut - 1] == ' ' ||
                rest[cut] == ' ' ||
                rest[cut - 1] == '@' ||
                (rest.codeUnitAt(cut) & 0xFC00) == 0xDC00)) {
          cut--;
        }
        if (cut == 1) cut = 240;
        out.write(' ${rest.substring(0, cut)}\r\n${level + 1} CONC');
        rest = rest.substring(cut);
      }
      if (rest.isNotEmpty) out.write(' $rest');
      out.write('\r\n');
    }
    for (final c in n.children) {
      write(c, level + 1);
    }
  }

  for (final r in roots) {
    write(r, 0);
  }
  return out.toString();
}

/// Décode les octets d'un fichier GEDCOM selon sa marque d'ordre ou sa ligne CHAR.
String decodeGedcom(Uint8List bytes) {
  bool starts(List<int> sig) {
    if (bytes.length < sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (bytes[i] != sig[i]) return false;
    }
    return true;
  }

  if (starts([0xFF, 0xFE]) || starts([0x30, 0x00])) return _utf16(bytes, Endian.little);
  if (starts([0xFE, 0xFF]) || starts([0x00, 0x30])) return _utf16(bytes, Endian.big);
  if (starts([0xEF, 0xBB, 0xBF])) return _mostlyUtf8(Uint8List.sublistView(bytes, 3));

  final head = latin1.decode(bytes.sublist(0, bytes.length < 4000 ? bytes.length : 4000));
  final charset = RegExp(r'^\s*1 CHAR\s+(.+?)\s*$', multiLine: true, caseSensitive: false)
          .firstMatch(head)?[1]
          ?.toUpperCase() ??
      '';
  // Beaucoup de fichiers annoncent un jeu de caractères et en utilisent un autre :
  // un texte accentué qui se lit comme de l'UTF-8 valide en est toujours.
  try {
    return utf8.decode(bytes);
  } on FormatException {
    if (charset == 'ANSEL') return _ansel(bytes);
    if (RegExp('UTF|UNICODE').hasMatch(charset)) return _mostlyUtf8(bytes);
    final old = RegExp('MAC').hasMatch(charset) ? macRoman : RegExp(r'IBM ?PC|IBM$|DOS|OEM|850|437').hasMatch(charset) ? dosLatin : null;
    return old != null && _lowAccents(bytes) ? _table(bytes, old) : _cp1252(bytes);
  }
}

/// Mac OS et MS-DOS rangent leurs minuscules accentuées avant 0xA6, Windows
/// après 0xC0. Des logiciels Windows annonçaient pourtant « IBMPC ».
bool _lowAccents(Uint8List b) {
  var low = 0, high = 0;
  for (final c in b) {
    if (c >= 0x80 && c < 0xA6) low++;
    if (c >= 0xC0) high++;
  }
  return low >= high;
}

String _utf16(Uint8List b, Endian e) {
  final d = ByteData.sublistView(b);
  return String.fromCharCodes([
    for (var i = 0; i + 1 < b.length; i += 2) d.getUint16(i, e),
  ]);
}

const _cp = [
  0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, //
  0x2039, 0x0152, 0x8D, 0x017D, 0x8F, 0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022,
  0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178
];

String _cp1252(Uint8List b) =>
    String.fromCharCodes([for (final c in b) c >= 0x80 && c < 0xA0 ? _cp[c - 0x80] : c]);

String _table(Uint8List b, String high) => String.fromCharCodes([for (final c in b) c < 0x80 ? c : high.codeUnitAt(c - 0x80)]);

String _ansel(Uint8List b) {
  final out = StringBuffer();
  for (var i = 0; i < b.length; i++) {
    final marks = <(int, String, String)>[];
    for (; i < b.length && anselMarks[b[i]] != null; i++) {
      marks.add(anselMarks[b[i]]!);
    }
    String one(int c) => c < 0x80 ? String.fromCharCode(c) : anselSingles[c] ?? String.fromCharCode(c);
    // Un accent en fin de ligne n'a pas de lettre : il reste seul.
    final alone = i >= b.length || b[i] == 10 || b[i] == 13;
    var base = alone ? '' : one(b[i]);
    final rest = StringBuffer();
    for (final (mark, from, to) in marks) {
      final at = base.isEmpty ? -1 : from.indexOf(base);
      at >= 0 ? base = to[at] : rest.writeCharCode(mark);
    }
    out.write('$base$rest');
    if (alone && i < b.length) out.writeCharCode(b[i]);
  }
  return out.toString();
}

/// Un texte en UTF-8 dont quelques lignes viennent d'un autre logiciel : elles
/// seules sont lues autrement.
String _mostlyUtf8(Uint8List b) {
  final out = StringBuffer();
  for (var from = 0; from < b.length;) {
    final at = b.indexOf(10, from), to = at < 0 ? b.length : at + 1, line = Uint8List.sublistView(b, from, to);
    try {
      out.write(utf8.decode(line));
    } on FormatException {
      out.write(_cp1252(line));
    }
    from = to;
  }
  return out.toString();
}
