/// Les images jointes aux rapports, sans ce que l'appareil y a caché : position,
/// date, nom du propriétaire, logiciel. L'image elle-même ne change pas.
library;

import 'dart:typed_data';

Uint8List plainPicture(Uint8List b) {
  try {
    if (b.length > 4 && b[0] == 0xFF && b[1] == 0xD8) return _jpeg(b);
    if (b.length > 8 && b[0] == 0x89 && b[1] == 0x50) return _png(b);
  } on RangeError {
    // Fichier tronqué : il sera refusé plus loin.
  }
  return b;
}

Uint8List _jpeg(Uint8List b) {
  final out = BytesBuilder()..add([0xFF, 0xD8]);
  var i = 2, turn = 1;
  final keep = <Uint8List>[];
  while (b[i] == 0xFF && b[i + 1] != 0xDA) {
    if (b[i + 1] == 0xFF) {
      i++;
      continue;
    }
    final m = b[i + 1], n = (b[i + 2] << 8 | b[i + 3]) + 2, part = Uint8List.sublistView(b, i, i + n);
    if (m == 0xE1) turn = _turn(part) ?? turn;
    // JFIF, profil de couleur et Adobe servent à l'affichage ; le reste parle.
    final shown = m == 0xE0 || m == 0xEE || m == 0xE2 && n > 16 && String.fromCharCodes(part, 4, 15) == 'ICC_PROFILE';
    if (shown || !(m >= 0xE0 && m <= 0xEF || m == 0xFE)) keep.add(part);
    i += n;
  }
  if (turn > 1) {
    // Sans ce réglage, une photo prise de côté s'afficherait couchée.
    out.add([0xFF, 0xE1, 0, 34, 0x45, 0x78, 0x69, 0x66, 0, 0, 0x4D, 0x4D, 0, 42, 0, 0, 0, 8, 0, 1, 1, 0x12, 0, 3, 0, 0, 0, 1, 0, turn, 0, 0, 0, 0, 0, 0]);
  }
  keep.forEach(out.add);
  out.add(Uint8List.sublistView(b, i));
  return out.toBytes();
}

int? _turn(Uint8List p) {
  if (p.length < 20 || String.fromCharCodes(p, 4, 8) != 'Exif') return null;
  final d = ByteData.sublistView(p, 10), e = d.getUint8(0) == 0x49 ? Endian.little : Endian.big, at = d.getUint32(4, e);
  for (var i = 0; i < d.getUint16(at, e); i++) {
    final o = at + 2 + i * 12;
    if (d.getUint16(o, e) != 0x112) continue;
    final v = d.getUint16(o + 8, e);
    return v >= 1 && v <= 8 ? v : null;
  }
  return null;
}

Uint8List _png(Uint8List b) {
  final out = BytesBuilder()..add(Uint8List.sublistView(b, 0, 8)), d = ByteData.sublistView(b);
  for (var i = 8; i + 12 <= b.length;) {
    final n = d.getUint32(i) + 12;
    if (!const {'tEXt', 'zTXt', 'iTXt', 'eXIf', 'tIME'}.contains(String.fromCharCodes(b, i + 4, i + 8))) out.add(Uint8List.sublistView(b, i, i + n));
    i += n;
  }
  return out.toBytes();
}
