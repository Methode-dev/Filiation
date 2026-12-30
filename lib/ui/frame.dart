/// Le cadre : l'ascendance peinte à l'encre, à accrocher au mur.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/tree.dart';
import 'look.dart';
import 'state.dart';
import 'theme.dart';

class Palette {
  final String fr, en;
  final Color paper, ink, accent;
  const Palette(this.fr, this.en, this.paper, this.ink, this.accent);
}

const palettes = [
  Palette('Encre de Chine', 'India ink', Color(0xFFDADBD8), Color(0xFF0C0E13), Color(0xFFB3200F)),
  Palette('Sépia', 'Sepia', Color(0xFFE9DFC9), Color(0xFF3B2314), Color(0xFF9C2F12)),
  Palette('Bleu nuit', 'Night blue', Color(0xFFE3E5E4), Color(0xFF13264A), Color(0xFFB3200F)),
  Palette('Craie sur ardoise', 'Chalk on slate', Color(0xFF20262A), Color(0xFFE9E7DF), Color(0xFFE2705A)),
  Palette('Laines', 'Wools', Color(0xFFEDE8DA), Color(0xFF2A2C2B), Color(0xFFD63A24)),
];

enum Wood { none, black, oak, gold }

class PageShape {
  final String label;
  final double w, h;
  const PageShape(this.label, this.w, this.h);
}

const shapes = [PageShape('3:2', 1500, 1000), PageShape('A · ↔', 1414, 1000), PageShape('A · ↕', 1000, 1414), PageShape('1:1', 1100, 1100)];
String shapeName(int i) => [tr('Panorama', 'Wide'), tr('Paysage A4, A3', 'Landscape A4, A3'), tr('Portrait A4, A3', 'Portrait A4, A3'), tr('Carré', 'Square')][i];

class FrameOptions extends ChangeNotifier {
  int palette = 0, shape = 1, names = 4;
  Wood wood = Wood.black;
  bool mat = true, portraits = true;
  String? title, subtitle;
  void set(VoidCallback f) {
    f();
    notifyListeners();
  }
}

String defaultTitle(AppState st) => st.root.surname.isEmpty ? tr('L’ARBRE', 'THE TREE') : st.root.surname;
String defaultSubtitle(AppState st) {
  final who = [for (final e in st.kinship.rootAncestors.entries) if (e.value <= st.depths[ViewKind.frame]!) e.key];
  final years = who.map((p) => p.birthYear).nonNulls;
  final from = years.isEmpty ? '' : tr(', depuis ${years.reduce(min)}', ', since ${years.reduce(min)}');
  return tr('Les ancêtres de ${st.root.name}$from', 'The ancestors of ${st.root.name}$from');
}

ui.Image? _grain;
Future<ui.Image> paperGrain() async {
  if (_grain != null) return _grain!;
  const n = 512;
  final rnd = Random(9);
  final v = List<double>.filled(n * n, 0);
  // Fibres : des traits très courts, presque droits, dans les deux sens.
  for (var k = 0; k < 5200; k++) {
    var x = rnd.nextDouble() * n, y = rnd.nextDouble() * n;
    final flat = rnd.nextBool(), a = (rnd.nextDouble() - .5) * .5 + (flat ? 0 : pi / 2);
    final tone = (rnd.nextDouble() - .5) * 13, len = 10 + rnd.nextInt(46);
    for (var i = 0; i < len; i++) {
      v[(y.floor() % n) * n + x.floor() % n] += tone;
      x += cos(a);
      y += sin(a);
    }
  }
  final px = Uint8List(n * n * 4);
  for (var i = 0; i < n * n; i++) {
    px[i * 4] = px[i * 4 + 1] = px[i * 4 + 2] =
        (128 + v[i] + (rnd.nextDouble() - .5) * 15).clamp(60, 196).round();
    px[i * 4 + 3] = 255;
  }
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(px, n, n, ui.PixelFormat.rgba8888, c.complete);
  return _grain = await c.future;
}

class _Limb {
  final Person person;
  final int gen;
  final _Limb? below;
  final List<_Limb> above = [];
  double leaves = 1, weight = 0, angle = 0;
  Offset at = Offset.zero, dir = const Offset(0, -1);
  _Limb(this.person, this.gen, this.below);
}

/// Dessine la feuille seule (sans cadre) dans un rectangle [w] × [h].
class InkTree {
  final AppState st;
  final FrameOptions o;
  final double w, h;
  final Map<Person, ui.Image> photos;
  final ui.Image? grain;
  final int seed;
  late final Palette pal = palettes[o.palette];
  late final Random rnd = Random(seed);
  InkTree(this.st, this.o, this.w, this.h, this.photos, this.grain) : seed = st.root.id.hashCode & 0xFFFF;

  void paint(Canvas c) {
    final page = Rect.fromLTWH(0, 0, w, h);
    c.drawRect(page, Paint()..color = pal.paper);
    if (grain != null) {
      final m = Matrix4.diagonal3Values(.62, .62, 1).storage;
      c.drawRect(
          page,
          Paint()
            ..blendMode = BlendMode.softLight
            ..shader = ImageShader(grain!, TileMode.mirror, TileMode.mirror, m));
    }
    final dark = pal.paper.computeLuminance() < .3;
    c.drawRect(
        page,
        Paint()
          ..shader = ui.Gradient.radial(page.center, page.longestSide * .72,
              [(dark ? Colors.white : Colors.white).withValues(alpha: dark ? .05 : .16), Colors.transparent, Colors.black.withValues(alpha: dark ? .3 : .1)], const [0, .5, 1]));

    final tall = h > w * 1.1;
    final foot = Offset(w * (tall ? .5 : .53), h * (tall ? .8 : .83));
    _washes(c, foot);
    final limbs = _grow(foot);
    for (final l in limbs.reversed) {
      if (l.below != null) _branch(c, l);
    }
    _trunk(c, foot, limbs.first);
    for (final l in limbs) {
      if (l.below != null) _knot(c, l);
    }
    _splatter(c, foot);
    _faces(c, limbs);
    _names(c, limbs);
    _title(c, tall);
  }

  List<_Limb> _grow(Offset foot) {
    final depth = st.depths[ViewKind.frame]!;
    final first = _Limb(st.root, 0, null);
    final all = [first];
    final seen = {st.root};
    for (var i = 0; i < all.length; i++) {
      final l = all[i];
      if (l.gen >= depth) continue;
      for (final p in [l.person.father, l.person.mother, ...l.person.lineParents].nonNulls) {
        if (!seen.add(p)) continue;
        final n = _Limb(p, l.gen + 1, l);
        l.above.add(n);
        all.add(n);
      }
    }
    for (final l in all.reversed) {
      if (l.above.isNotEmpty) l.leaves = l.above.fold(0.0, (a, k) => a + k.leaves);
      l.weight = l.above.fold(0.0, (a, k) => a + k.weight + 1);
    }
    final gens = all.map((l) => l.gen).reduce(max);
    final tall = h > w * 1.1;
    final heart = foot - Offset(0, h * (tall ? .13 : .15));
    // La ramure s'étale en ellipse autour du cœur, bornée par la feuille.
    final rx = w * (tall ? .42 : .40), up = heart.dy - h * (tall ? .16 : .09), down = h * .04;
    const half = pi * .62;
    void spread(_Limb l, double from, double sweep) {
      l.angle = from + sweep / 2;
      if (l.gen > 0) {
        final t = pow(l.gen / gens, .80).toDouble();
        final jitter = 1 + (rnd.nextDouble() - .5) * .16;
        final a = l.angle + (rnd.nextDouble() - .5) * min(.12, sweep * .35);
        final s = sin(a), k = cos(a);
        final r = t * jitter;
        l.at = heart + Offset(s * rx * r, k > 0 ? -k * up * r : -k * (down + (foot.dy - heart.dy) * .55) * r);
        final d = l.at - l.below!.at;
        l.dir = d / max(d.distance, 1);
      } else {
        l.at = heart;
      }
      // Une petite branche garde assez de place pour rester lisible.
      double share(_Limb k) => pow(k.leaves, .8).toDouble();
      final total = l.above.fold(0.0, (a, k) => a + share(k));
      var x = from;
      for (final k in l.above) {
        final w = sweep * share(k) / total;
        spread(k, x, w);
        x += w;
      }
    }

    spread(first, -half, half * 2);
    return all;
  }

  double _width(double weight) => (1.3 + 1.12 * pow(weight, .46)) * min(w, h) / 1000;

  Color _ink(Person p) {
    if (o.palette != 4) return pal.ink;
    final l = st.lineOf[p];
    return l == null ? pal.ink : Color.lerp(builtInLooks.first.lines[l % 6], Colors.black, .22)!;
  }

  /// Un coup de pinceau : épaisseur variable, bords irréguliers, encre qui boit.
  void _stroke(Canvas c, Offset a, Offset k1, Offset k2, Offset b, double w0, double w1, Color ink) {
    final len = (b - a).distance;
    final n = max(8, (len / 7).round());
    final left = <Offset>[], right = <Offset>[];
    var drift = 0.0;
    Offset? prev;
    for (var i = 0; i <= n; i++) {
      final t = i / n, u = 1 - t;
      var p = a * (u * u * u) + k1 * (3 * u * u * t) + k2 * (3 * u * t * t) + b * (t * t * t);
      drift = drift * .8 + (rnd.nextDouble() - .5) * min(1.7, len * .02);
      final d = prev == null ? k1 - a : p - prev;
      final l = max(d.distance, .001);
      final nrm = Offset(-d.dy / l, d.dx / l);
      prev = p;
      if (i > 0 && i < n) p += nrm * drift;
      final half = (w0 + (w1 - w0) * t) / 2 * (1 + sin(t * pi) * -.12);
      double rough() => half * (.86 + rnd.nextDouble() * .3) + rnd.nextDouble() * .35;
      left.add(p + nrm * rough());
      right.add(p - nrm * rough());
    }
    final shape = Path()..addPolygon([...left, ...right.reversed], true);
    c.drawPath(shape, Paint()..color = ink.withValues(alpha: .24)..maskFilter = MaskFilter.blur(BlurStyle.normal, 1.6 + w0 * .28));
    c.drawPath(shape, Paint()..color = ink.withValues(alpha: .93));
    if (w0 < 7) return;
    // Pinceau sec : quelques poils laissent voir le papier.
    for (var k = 0; k < w0 / 2.2; k++) {
      final side = rnd.nextDouble(), s = rnd.nextInt(max(1, n - 4)), e = min(n, s + 3 + rnd.nextInt(max(2, n ~/ 3)));
      final hair = Path();
      for (var i = s; i <= e; i++) {
        final q = Offset.lerp(left[i], right[i], .12 + side * .76)!;
        i == s ? hair.moveTo(q.dx, q.dy) : hair.lineTo(q.dx, q.dy);
      }
      c.drawPath(
          hair,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = .4 + rnd.nextDouble() * .7
            ..color = pal.paper.withValues(alpha: .10 + rnd.nextDouble() * .25));
    }
  }

  void _branch(Canvas c, _Limb l) {
    final a = l.below!.at, b = l.at, d = (b - a).distance;
    final start = l.below!.below == null ? const Offset(0, -1) : l.below!.dir;
    final k1 = a + start * d * .42;
    final k2 = b - Offset(l.dir.dx * .55 + start.dx * .2, l.dir.dy * .55 - .12) * d * .5;
    final w1 = _width(l.weight), w0 = max(w1, min(_width(l.below!.weight) * .82, w1 * 1.5));
    _stroke(c, a, k1, k2, b, w0, w1, _ink(l.person));
  }

  void _trunk(Canvas c, Offset foot, _Limb first) {
    final top = first.at, w0 = _width(first.weight) * 1.25;
    _stroke(c, foot + const Offset(3, 0), foot + Offset(-7, (top.dy - foot.dy) * .35), top + const Offset(8, 34), top - const Offset(0, 4), w0 * 1.3, w0, pal.ink);
    // Le pied s'accroche au sol.
    for (final s in [-1.0, 1.0, -.45]) {
      _stroke(c, foot - const Offset(0, 10), foot + Offset(s * 8, -2), foot + Offset(s * w0 * .9, 3), foot + Offset(s * w0 * (1.5 + rnd.nextDouble() * .7), 7), w0 * .55, 1.2, pal.ink);
    }
  }

  void _blot(Canvas c, Offset at, double r, Color ink, {bool square = false, double alpha = .93}) {
    final n = square ? 16 : 14;
    final turn = square ? (rnd.nextDouble() - .5) * .5 : rnd.nextDouble() * 6;
    final pts = [
      for (var i = 0; i < n; i++)
        () {
          final a = i / n * 2 * pi;
          final k = square ? 1 / max(cos(a).abs(), sin(a).abs()) * .9 : 1.0;
          return at + Offset.fromDirection(a + turn, r * k * (.88 + rnd.nextDouble() * .24));
        }()
    ];
    final p = Path()..addPolygon(pts, true);
    c.drawPath(p, Paint()..color = ink.withValues(alpha: alpha * .3)..maskFilter = MaskFilter.blur(BlurStyle.normal, r * .55));
    c.drawPath(p, Paint()..color = ink.withValues(alpha: alpha));
  }

  void _knot(Canvas c, _Limb l) {
    final r = max(_width(l.weight) * .62, 3.1 * min(w, h) / 1000);
    _blot(c, l.at, r, _ink(l.person), square: !l.person.isFemale);
    if (l.person.hasRecord && l.above.isEmpty) {
      c.drawCircle(l.at, r * 1.9, Paint()..style = PaintingStyle.stroke..strokeWidth = .7..color = _ink(l.person).withValues(alpha: .6));
    }
  }

  /// Lavis au sol, avec l'auréole plus sombre que laisse l'eau en séchant.
  void _washes(Canvas c, Offset foot) {
    for (var k = 0; k < 9; k++) {
      final at = foot + Offset((rnd.nextDouble() - .5) * w * .62, (rnd.nextDouble() - .32) * h * .15);
      final rx = w * (.05 + rnd.nextDouble() * .15), ry = rx * (.2 + rnd.nextDouble() * .24);
      final phase = [for (var i = 0; i < 4; i++) rnd.nextDouble() * 6];
      final p = Path();
      for (var i = 0; i <= 60; i++) {
        final a = i / 60 * 2 * pi;
        final r = 1 + .13 * sin(a * 2 + phase[0]) + .08 * sin(a * 5 + phase[1]) + .045 * sin(a * 11 + phase[2]) + .02 * sin(a * 23 + phase[3]);
        final q = at + Offset(cos(a) * rx * r, sin(a) * ry * r);
        i == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
      }
      p.close();
      c.drawPath(p, Paint()..color = pal.ink.withValues(alpha: .045)..maskFilter = MaskFilter.blur(BlurStyle.normal, rx * .16));
      c.drawPath(p, Paint()..color = pal.ink.withValues(alpha: .035)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5));
      c.drawPath(p, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = pal.ink.withValues(alpha: .06)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1));
    }
  }

  void _splatter(Canvas c, Offset foot) {
    for (var k = 0; k < 46; k++) {
      final at = foot + Offset((rnd.nextDouble() + rnd.nextDouble() - 1) * w * .4, -rnd.nextDouble() * h * .5 + h * .08);
      _blot(c, at, .5 + pow(rnd.nextDouble(), 5) * 4, pal.ink, alpha: .25 + rnd.nextDouble() * .4);
    }
  }

  void _faces(Canvas c, List<_Limb> limbs) {
    if (!o.portraits) return;
    for (final l in limbs) {
      final img = photos[l.person];
      if (img == null) continue;
      final r = min(w, h) * (l.gen == 0 ? .05 : l.gen == 1 ? .043 : .034);
      final at = l.at, box = Rect.fromCircle(center: at, radius: r);
      _blot(c, at, r * 1.16, _ink(l.person), alpha: .95);
      c.save();
      c.clipPath(Path()..addOval(box));
      final side = min(img.width, img.height).toDouble();
      c.drawImageRect(img, Rect.fromLTWH((img.width - side) / 2, (img.height - side) * .3, side, side), box,
          Paint()
            ..filterQuality = FilterQuality.high
            // Tirage monochrome, pour que des photos d'époques différentes aillent ensemble.
            ..colorFilter = const ColorFilter.matrix([.3, .59, .11, 0, 6, .3, .59, .11, 0, 3, .29, .57, .1, 0, 0, 0, 0, 0, 1, 0]));
      c.restore();
    }
  }

  void _names(Canvas c, List<_Limb> limbs) {
    final used = <Rect>[];
    final unit = min(w, h) / 1000;
    for (final l in limbs) {
      if (l.gen > o.names || o.names < 0) continue;
      final size = (l.gen == 0 ? 21 : l.gen < 3 ? 17 : l.gen < 5 ? 14 : 11.5) * unit;
      final t = TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
              text: l.person.name,
              style: TextStyle(
                  fontFamily: 'AlegreyaSans', fontSize: size, color: pal.ink, fontWeight: l.gen < 2 ? FontWeight.w700 : FontWeight.w400)))
        ..layout();
      final off = l.gen == 0 ? _width(l.weight) * .9 + 8 : max(_width(l.weight) * .7, 5 * unit) + 6 * unit;
      final base = l.gen == 0 ? l.at + Offset(0, h * .07) : l.at;
      final r = photos.containsKey(l.person) && o.portraits ? min(w, h) * .05 : 0.0;
      final spots = [
        base + Offset(off + r, -t.height / 2),
        base + Offset(-off - r - t.width, -t.height / 2),
        base + Offset(-t.width / 2, -t.height - off - r),
        base + Offset(-t.width / 2, off + r),
        base + Offset(off, -t.height - off * .4),
        base + Offset(off, off * .4),
      ];
      for (final s in spots) {
        final box = (s & t.size).inflate(2 * unit);
        if (box.left < w * .03 || box.right > w * .97 || used.any(box.overlaps)) continue;
        used.add(box);
        // Un voile de papier sous le nom, comme si l'encre s'arrêtait là.
        c.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(8 * unit)),
            Paint()..color = pal.paper.withValues(alpha: .74)..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 * unit));
        t.paint(c, s);
        break;
      }
    }
  }

  void _title(Canvas c, bool tall) {
    final unit = min(w, h) / 1000;
    final title = (o.title ?? defaultTitle(st)).toUpperCase();
    final sub = o.subtitle ?? defaultSubtitle(st);
    TextPainter text(String s, TextStyle st, double width) => TextPainter(
        textDirection: TextDirection.ltr, textAlign: tall ? TextAlign.center : TextAlign.left, maxLines: 2, text: TextSpan(text: s, style: st))
      ..layout(maxWidth: width);
    var size = 66.0 * unit;
    TextStyle slab(double s, [Paint? p]) =>
        TextStyle(fontFamily: 'AlfaSlabOne', fontSize: s, height: 1.02, color: p == null ? pal.ink : null, foreground: p);
    final room = tall ? w * .84 : w * .5;
    while (size > 24 * unit && text(title, slab(size), double.infinity).width > room) {
      size *= .93;
    }
    final t = text(title, slab(size), room);
    final s = text(sub, TextStyle(fontFamily: 'AlegreyaSans', fontSize: 19 * unit, height: 1.25, color: pal.ink), tall ? room : w * .34);
    final x = tall ? (w - t.width) / 2 : w * .055;
    final y = tall ? h * .865 : h * .985 - (h * .05) - s.height - t.height;
    if (title.isNotEmpty) {
      final bleed = Paint()..color = pal.ink.withValues(alpha: .35)..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 * unit);
      text(title, slab(size, bleed), room).paint(c, Offset(x, y));
      t.paint(c, Offset(x, y));
    }
    s.paint(c, Offset(tall ? (w - s.width) / 2 : x + 2 * unit, y + t.height + 6 * unit));
    // Le sceau.
    final k = 40.0 * unit, at = Offset(w - w * .055 - k, h * .985 - h * .05 - k);
    final seal = RRect.fromRectAndRadius(at & Size(k, k), Radius.circular(3.5 * unit));
    c.drawRRect(seal, Paint()..color = pal.accent);
    c.save();
    c.translate(at.dx, at.dy);
    c.scale(k / 40);
    final v = Path()
      ..moveTo(20, 34)..lineTo(20, 16)
      ..moveTo(20, 24)..cubicTo(19, 18, 14, 17, 10, 10)
      ..moveTo(20, 19)..cubicTo(21, 14, 26, 13, 29, 6)
      ..moveTo(20, 29)..cubicTo(24, 25, 28, 26, 32, 20);
    c.drawPath(v, Paint()..style = PaintingStyle.stroke..strokeWidth = 3.2..strokeCap = StrokeCap.round..color = const Color(0xFFE4E5E1));
    c.restore();
  }
}

/// Les moulures et le passe-partout autour de la feuille.
Rect paintFrame(Canvas c, Rect outer, FrameOptions o) {
  final k = outer.shortestSide / 1000;
  final wood = o.wood == Wood.none ? 0.0 : 30 * k, mat = o.mat ? 62 * k : 0.0;
  c.drawRect(outer.shift(Offset(0, 16 * k)), Paint()..color = const Color(0x66000000)..maskFilter = MaskFilter.blur(BlurStyle.normal, 24 * k));
  if (wood > 0) {
    final (a, b, d) = switch (o.wood) {
      Wood.oak => (const Color(0xFFB98A55), const Color(0xFF8A6236), const Color(0xFFD9B384)),
      Wood.gold => (const Color(0xFFC49A3F), const Color(0xFF8A6720), const Color(0xFFF0D58C)),
      _ => (const Color(0xFF1B1B1D), const Color(0xFF070708), const Color(0xFF47474B)),
    };
    final i = outer.deflate(wood);
    // Quatre montants coupés d'onglet, éclairés d'en haut.
    void side(List<Offset> p, Color x, Color y, Offset g0, Offset g1) =>
        c.drawPath(Path()..addPolygon(p, true), Paint()..shader = ui.Gradient.linear(g0, g1, [d, x, y], const [0, .22, 1]));
    side([outer.topLeft, outer.topRight, i.topRight, i.topLeft], a, b, outer.topLeft, i.topLeft.translate(-wood, 0));
    side([outer.bottomLeft, outer.bottomRight, i.bottomRight, i.bottomLeft], b, a, i.bottomLeft.translate(-wood, 0), outer.bottomLeft);
    side([outer.topLeft, i.topLeft, i.bottomLeft, outer.bottomLeft], a, b, outer.topLeft, i.topLeft.translate(0, -wood));
    side([outer.topRight, i.topRight, i.bottomRight, outer.bottomRight], b, a, i.topRight.translate(0, -wood), outer.topRight);
    if (o.wood == Wood.oak) {
      final r = Random(3);
      for (var n = 0; n < 90; n++) {
        final top = n.isEven, y = r.nextDouble() * wood, x = outer.left + r.nextDouble() * outer.width * .9;
        final yy = top ? outer.top + y : outer.bottom - y;
        c.drawLine(Offset(max(x, outer.left + y), yy), Offset(min(x + outer.width * .12, outer.right - y), yy + r.nextDouble()), Paint()..color = const Color(0x22402408)..strokeWidth = k);
      }
    }
  }
  final inner = outer.deflate(wood);
  if (mat > 0) {
    c.drawRect(inner, Paint()..color = const Color(0xFFF4F1E9));
    c.drawRect(inner, Paint()..style = PaintingStyle.stroke..strokeWidth = 7 * k..color = const Color(0x30000000)..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 * k));
    final cut = inner.deflate(mat).inflate(4 * k);
    c.drawRect(cut, Paint()..color = const Color(0xFFD9D4C6));
    c.drawLine(cut.topLeft, cut.topRight, Paint()..color = const Color(0xFFB4AE9D)..strokeWidth = 2 * k);
  }
  return inner.deflate(mat);
}

double _border(FrameOptions o) => (o.wood == Wood.none ? 0 : 30.0) + (o.mat ? 62.0 : 0);

class FrameView extends StatefulWidget {
  final AppState state;
  final FrameOptions options;
  const FrameView({super.key, required this.state, required this.options});
  @override
  State<FrameView> createState() => FrameViewState();
}

class FrameViewState extends State<FrameView> {
  ui.Image? _sheet;
  bool _busy = false, _again = false;

  @override
  void initState() {
    super.initState();
    widget.options.addListener(_draw);
    _draw();
  }

  int _rev = -1;
  @override
  void didUpdateWidget(FrameView old) {
    super.didUpdateWidget(old);
    if (_rev != widget.state.revision) _draw();
  }

  @override
  void dispose() {
    widget.options.removeListener(_draw);
    _sheet?.dispose();
    super.dispose();
  }

  Future<Map<Person, ui.Image>> _photos() async {
    final out = <Person, ui.Image>{};
    if (!widget.options.portraits) return out;
    for (final e in widget.state.kinship.rootAncestors.entries) {
      if (e.value > 4) continue;
      final f = widget.state.portrait(e.key);
      if (f == null) continue;
      try {
        final codec = await ui.instantiateImageCodec(await File(f).readAsBytes(), targetWidth: 600);
        out[e.key] = (await codec.getNextFrame()).image;
      } catch (_) {
        // Image illisible : le nœud garde sa tache d'encre.
      }
    }
    return out;
  }

  /// [framed] ajoute la moulure ; sans elle, la feuille est prête à imprimer.
  Future<ui.Image> render(int longSide, {bool framed = false}) async {
    final o = widget.options, s = shapes[o.shape];
    final grain = await paperGrain(), photos = await _photos();
    final b = framed ? _border(o) * min(s.w, s.h) / 1000 * 1.2 : 0.0;
    final w = s.w + 2 * b, h = s.h + 2 * b, k = longSide / max(w, h);
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)..scale(k);
    var page = Rect.fromLTWH(0, 0, w, h);
    if (framed) page = paintFrame(c, page, o);
    c.save();
    c.clipRect(page);
    c.translate(page.left, page.top);
    c.scale(page.width / s.w, page.height / s.h);
    InkTree(widget.state, o, s.w, s.h, photos, grain).paint(c);
    c.restore();
    final pic = rec.endRecording();
    final img = await pic.toImage((w * k).round(), (h * k).round());
    pic.dispose();
    for (final p in photos.values) {
      p.dispose();
    }
    return img;
  }

  Future<void> _draw() async {
    _rev = widget.state.revision;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    do {
      _again = false;
      final img = await render(2000);
      if (!mounted) return img.dispose();
      final old = _sheet;
      setState(() => _sheet = img);
      old?.dispose();
    } while (_again);
    _busy = false;
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
      color: C.cloth,
      child: _sheet == null
          ? const SizedBox.expand()
          : Semantics(
              image: true,
              label: tr('Arbre peint de ${widget.state.root.name}', 'Painted tree of ${widget.state.root.name}'),
              child: CustomPaint(size: Size.infinite, painter: _FramePainter(_sheet!, widget.options))));
}

class _FramePainter extends CustomPainter {
  final ui.Image sheet;
  final FrameOptions o;
  _FramePainter(this.sheet, this.o);
  @override
  void paint(Canvas c, Size s) {
    // Un mur, éclairé d'en haut à gauche.
    c.drawRect(
        Offset.zero & s,
        Paint()
          ..shader = ui.Gradient.radial(Offset(s.width * .4, s.height * .2), s.longestSide * .9,
              [for (final t in C.look.dark ? const [.24, .13, .02] : const [-.3, .08, .2]) Color.lerp(C.cloth, C.look.dark || t < 0 ? Colors.white : Colors.black, t.abs())!], const [0, .5, 1]));
    final area = Rect.fromLTRB(36, 78, s.width - 36, s.height - 40);
    if (area.width < 50 || area.height < 50) return;
    final ratio = sheet.width / sheet.height;
    // Le bord est proportionnel au petit côté extérieur.
    final f = _border(o) / 1000;
    double outerRatio() {
      final short = 1 / (1 - 2 * f);
      return ratio >= 1 ? (ratio + 2 * f * short) / short : 1 / ((1 / ratio + 2 * f * short) / short);
    }

    final r = outerRatio();
    final w = min(area.width, area.height * r);
    final outer = Rect.fromCenter(center: area.center, width: w, height: w / r);
    final inner = paintFrame(c, outer, o);
    c.drawImageRect(sheet, Rect.fromLTWH(0, 0, sheet.width.toDouble(), sheet.height.toDouble()), inner, Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_FramePainter old) => true;
}
