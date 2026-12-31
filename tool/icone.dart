/// Dessine le logo et toutes les icônes de l'application, macOS et Windows.
///   flutter test tool/icone.dart
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const linen = Color(0xFFF3EDE0), deep = Color(0xFF0D2F2D);

/// Un arbre d'un seul tenant : trois rubans qui se partagent le tronc bord à
/// bord, puis s'écartent en prenant leur couleur. Rien ne se recouvre.
void tree(Canvas c, {required Color trunk, double lane = 50, double wide = 96, double fork = 640, double base = 806, double spread = 220, double side = 300, double top = 200, double flare = 30}) {
  void ribbon(double x, double tip, int way, Color color) {
    final a = 512 + (way - .5) * lane, b = a + lane, h = wide / 2, y = tip + h;
    // Le bord extérieur part plus bas que l'intérieur : l'épaisseur se garde dans la courbe.
    final fa = fork + (way < 0 ? 44 : -44), fb = fork + (way > 0 ? 44 : -44);
    const pull = .58;
    final path = Path()
      ..moveTo(a + (way < 0 ? -flare : 0), base)
      ..quadraticBezierTo(a, base - 26, a, base - 70)
      ..lineTo(a, fa)
      ..cubicTo(a, fa - (fa - y) * pull, x - h, y + (fa - y) * pull, x - h, y)
      ..arcToPoint(Offset(x + h, y), radius: Radius.circular(h))
      ..cubicTo(x + h, y + (fb - y) * pull, b, fb - (fb - y) * pull, b, fb)
      ..lineTo(b, base - 70)
      ..quadraticBezierTo(b, base - 26, b + (way > 0 ? flare : 0), base)
      ..close();
    c.drawPath(
        path,
        Paint()
          ..isAntiAlias = false
          ..shader = ui.Gradient.linear(Offset(0, y + (fork - y) * .5), Offset(0, fork + 30), [color, trunk]));
  }

  ribbon(512 - spread, side, -1, const Color(0xFFE0A21B));
  ribbon(512, top, 0, const Color(0xFFE8482F));
  ribbon(512 + spread, side, 1, const Color(0xFF3F96D8));
}

void logo(Canvas c, {Color ground = deep, Color trunk = linen}) {
  c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(92, 92, 840, 840), const Radius.circular(188)), Paint()..isAntiAlias = false..color = ground);
  tree(c, trunk: trunk);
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

void main() => test('icônes', () async {
      final m = await master();
      for (final s in [16, 32, 64, 128, 256, 512, 1024]) {
        File('macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$s.png').writeAsBytesSync(await png(m, s));
      }
      File('windows/runner/resources/app_icon.ico').writeAsBytesSync(ico({for (final s in [16, 24, 32, 48, 64, 128, 256]) s: await png(m, s)}));
    });
