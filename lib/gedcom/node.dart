/// Lecture et écriture du format GEDCOM, sans interprétation.
///
/// Le fichier est gardé sous forme d'arbre de lignes. Tout ce que le logiciel
/// ne connaît pas (balises d'Heredis, de Gramps…) y reste et repart tel quel
/// à l'enregistrement.
library;

import 'dart:convert';
import 'dart:typed_data';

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
  final String message;
  GedcomFormatException(this.message);
  @override
  String toString() => message;
}

final _line = RegExp(r'^\s*(\d+)\s+(?:@([^@\s][^@]*)@\s+)?([A-Za-z0-9_]+)(?: (.*))?$');

List<GedNode> parseGedcom(String text) {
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
        throw GedcomFormatException('Ce fichier ne ressemble pas à un GEDCOM.');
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
    throw GedcomFormatException('Ce fichier ne ressemble pas à un GEDCOM.');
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
  if (starts([0xEF, 0xBB, 0xBF])) return utf8.decode(bytes, allowMalformed: true);

  final head = latin1.decode(bytes.sublist(0, bytes.length < 4000 ? bytes.length : 4000));
  final charset = RegExp(r'^\s*1 CHAR\s+(.+?)\s*$', multiLine: true, caseSensitive: false)
          .firstMatch(head)?[1]
          ?.toUpperCase() ??
      '';
  if (charset == 'ANSEL') return _ansel(bytes);
  // Beaucoup de fichiers annoncent un jeu de caractères et en utilisent un autre :
  // un texte accentué qui se lit comme de l'UTF-8 valide en est toujours.
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return _cp1252(bytes);
  }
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

// ANSEL place l'accent avant la lettre. On compose les couples courants.
const _anselMarks = {
  0xE1: ['aeiouAEIOU', 'àèìòùÀÈÌÒÙ'],
  0xE2: ['aeiouyAEIOUYcCnNsSzZ', 'áéíóúýÁÉÍÓÚÝćĆńŃśŚźŹ'],
  0xE3: ['aeiouAEIOU', 'âêîôûÂÊÎÔÛ'],
  0xE4: ['anoANO', 'ãñõÃÑÕ'],
  0xE8: ['aeiouyAEIOUY', 'äëïöüÿÄËÏÖÜŸ'],
  0xE9: ['cszrenCSZREN', 'čšžřěňČŠŽŘĚŇ'],
  0xEA: ['aA', 'åÅ'],
  0xF0: ['csCS', 'çşÇŞ'],
};
const _anselSingles = {
  0xA1: 'Ł', 0xA2: 'Ø', 0xA3: 'Đ', 0xA4: 'Þ', 0xA5: 'Æ', 0xA6: 'Œ', //
  0xB1: 'ł', 0xB2: 'ø', 0xB3: 'đ', 0xB4: 'þ', 0xB5: 'æ', 0xB6: 'œ',
  0xB9: '£', 0xBA: 'ð', 0xC0: '°', 0xC3: '©', 0xCF: 'ß',
};

String _ansel(Uint8List b) {
  final out = StringBuffer();
  for (var i = 0; i < b.length; i++) {
    final c = b[i];
    final mark = _anselMarks[c];
    if (mark != null && i + 1 < b.length) {
      final base = String.fromCharCode(b[i + 1]);
      final at = mark[0].indexOf(base);
      out.write(at >= 0 ? mark[1][at] : base);
      i++;
    } else if (c < 0x80) {
      out.writeCharCode(c);
    } else {
      out.write(_anselSingles[c] ?? '');
    }
  }
  return out.toString();
}
