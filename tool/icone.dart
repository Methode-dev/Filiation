/// Dessine le logo et toutes les icônes de l'application, et l'en-tête du README.
///   flutter test tool/icone.dart
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const linen = Color(0xFFF3EDE0), deep = Color(0xFF0D2F2D);

const colours = [Color(0xFFE5A823), Color(0xFF6AAA3C), Color(0xFFE8482F), Color(0xFF3F96D8), Color(0xFF9A80E6)];

/// Un arbre couché, d'un seul tenant : cinq rubans se partagent le tronc bord à
/// bord, à droite, puis s'écartent vers la gauche en prenant leur couleur.
/// Deux voisins partent du même point : rien ne se recouvre.
List<(Path, double)> ribbons({double lane = 32, double wide = 86, double gap = 138, double tip = 192, double fork = 610, double late = 26, double base = 832}) {
  final n = colours.length, h = wide / 2, out = <(Path, double)>[];
  for (var i = 0; i < n; i++) {
    final a = 512 + (i - n / 2) * lane, b = a + lane, y = 512 + (i - (n - 1) / 2) * gap;
    final x = tip + h;
    // Les bords extérieurs quittent le tronc plus à droite : l'épaisseur se garde dans la courbe.
    final fa = fork + (i - n / 2).abs() * late, fb = fork + (i + 1 - n / 2).abs() * late;
    out.add((
      Path()
        ..moveTo(base, i == 0 ? b : a)
        ..arcToPoint(Offset(base - (i == 0 ? lane : 0), a), radius: Radius.circular(lane), clockwise: false)
        ..lineTo(fa, a)
        ..cubicTo(fa - (fa - x) * .56, a, x + (fa - x) * .56, y - h, x, y - h)
        ..arcToPoint(Offset(x, y + h), radius: Radius.circular(h), clockwise: false)
        ..cubicTo(x + (fb - x) * .56, y + h, fb - (fb - x) * .56, b, fb, b)
        ..lineTo(base - (i == n - 1 ? lane : 0), b)
        ..arcToPoint(Offset(base, i == n - 1 ? a : b), radius: Radius.circular(lane), clockwise: false)
        ..close(),
      x
    ));
  }
  return out;
}

void tree(Canvas c, List<(Path, double)> all, {required Color trunk, double fork = 610}) {
  for (final (i, (path, x)) in all.indexed) {
    c.drawPath(
        path,
        Paint()
          ..isAntiAlias = false
          ..shader = ui.Gradient.linear(Offset(x + (fork - x) * .5, 0), Offset(fork + 50, 0), [colours[i], trunk]));
  }
}

void logo(Canvas c, {Color ground = deep, Color trunk = linen}) {
  c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(92, 92, 840, 840), const Radius.circular(188)), Paint()..isAntiAlias = false..color = ground);
  tree(c, ribbons(), trunk: trunk);
}

/// Dessiné quatre fois plus grand sans lissage, puis réduit : aucun filet clair
/// n'apparaît entre deux rubans voisins.
Future<ui.Image> master({Color ground = deep, Color trunk = linen}) {
  final r = ui.PictureRecorder();
  logo(Canvas(r)..scale(4), ground: ground, trunk: trunk);
  return r.endRecording().toImage(4096, 4096);
}

Future<Uint8List> png(ui.Image m, int size) async {
  final r = ui.PictureRecorder();
  Canvas(r).drawImageRect(m, const Rect.fromLTWH(0, 0, 4096, 4096), Rect.fromLTWH(0, 0, size * 1.0, size * 1.0), Paint()..filterQuality = FilterQuality.medium);
  return (await (await r.endRecording().toImage(size, size)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

/// L'en-tête du README : les branches entrent par la gauche, le tronc mène au nom.
Future<Uint8List> banner() async {
  final font = FontLoader('Titre')..addFont(File('assets/fonts/Bricolage-800.ttf').readAsBytes().then((b) => ByteData.sublistView(b)));
  await font.load();
  const w = 1600.0, h = 420.0;
  // Les rubans d'abord, en grand et sans lissage, comme pour l'icône.
  final big = ui.PictureRecorder(), b = Canvas(big)..scale(4);
  b.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, w, h), const Radius.circular(36)), Paint()..isAntiAlias = false..color = deep);
  b.clipRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, w, h), const Radius.circular(36)), doAntiAlias: false);
  b.translate(0, h / 2 - 512 * .56);
  b.scale(.56);
  tree(b, ribbons(tip: -120, fork: 720, base: 1060, gap: 142), trunk: linen, fork: 720);
  final image = await big.endRecording().toImage(w.toInt() * 4, h.toInt() * 4);
  final r = ui.PictureRecorder(), c = Canvas(r);
  c.drawImageRect(image, const Rect.fromLTWH(0, 0, w * 4, h * 4), const Rect.fromLTWH(0, 0, w, h), Paint()..filterQuality = FilterQuality.medium);
  final t = TextPainter(
      textDirection: TextDirection.ltr,
      text: const TextSpan(text: 'Filiation', style: TextStyle(fontFamily: 'Titre', fontSize: 196, height: 1, letterSpacing: -6, color: linen, fontWeight: FontWeight.w800, fontVariations: [FontVariation('wght', 800)])))
    ..layout();
  t.paint(c, Offset(668, h / 2 - t.height / 2 + 12));
  return (await (await r.endRecording().toImage(w.toInt(), h.toInt())).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

/// Un fichier .ico : un sommaire, puis les PNG à la suite.
List<int> ico(Map<int, List<int>> images) {
  final head = BytesBuilder(), body = BytesBuilder();
  List<int> le(int v, int n) => [for (var i = 0; i < n; i++) v >> (8 * i) & 0xFF];
  head.add([0, 0, 1, 0, ...le(images.length, 2)]);
  for (final MapEntry(key: s, value: b) in images.entries) {
    head.add([s & 0xFF, s & 0xFF, 0, 0, 1, 0, 32, 0, ...le(b.length, 4), ...le(6 + 16 * images.length + body.length, 4)]);
    body.add(b);
  }
  return [...head.takeBytes(), ...body.takeBytes()];
}

void main() => testWidgets('icônes', (t) => t.runAsync(() async {
      final all = ribbons();
      for (var i = 0; i < all.length; i++) {
        for (var j = i + 1; j < all.length; j++) {
          final both = Path.combine(PathOperation.intersect, all[i].$1, all[j].$1).getBounds();
          expect(both.width * both.height, lessThan(1), reason: 'les rubans $i et $j se recouvrent');
        }
      }
      final m = await master();
      for (final s in [16, 32, 64, 128, 256, 512, 1024]) {
        File('macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$s.png').writeAsBytesSync(await png(m, s));
      }
      File('windows/runner/resources/app_icon.ico').writeAsBytesSync(ico({for (final s in [16, 24, 32, 48, 64, 128, 256]) s: await png(m, s)}));
      File('docs/images/banner.png').writeAsBytesSync(await banner());
    }));
