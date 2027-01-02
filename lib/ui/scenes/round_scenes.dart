/// Les deux vues rondes : la roue des ancêtres et l'entourage.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import '../../i18n.dart';
import '../../model/bond.dart';
import '../../model/tree.dart';
import '../state.dart';
import '../theme.dart';
import 'scene.dart';
import 'tree_scene.dart';

class _Slice {
  final Person? person;
  final int gen, index; // place 0..2^gen-1
  _Slice(this.person, this.gen, this.index);
}

class WheelScene extends Scene {
  final AppState state;
  final int depth;
  final List<_Slice> _slices = [];
  static const _hub = 74.0;
  WheelScene(this.state) : depth = state.depth {
    var ring = <Person?>[state.root];
    for (var g = 1; g <= depth; g++) {
      final next = <Person?>[];
      for (final p in ring) {
        next
          ..add(p?.father)
          ..add(p?.mother ?? (p != null && p.father == null && p.lineParents.isNotEmpty ? p.lineParents.first : null));
      }
      for (var i = 0; i < next.length; i++) {
        // Une case vide se dessine tant que l'enfant est connu : c'est là qu'il reste à chercher.
        if (next[i] != null || ring[i ~/ 2] != null) _slices.add(_Slice(next[i], g, i));
      }
      ring = next;
    }
  }

  static double _outer(int g) => g == 0 ? _hub : _hub + min(g, 3) * 62 + max(0, g - 3) * 104;
  // Une ouverture en bas laisse la roue se lire comme un éventail très ouvert.
  static const _sweep = pi * 1.72, _start = -pi / 2 - _sweep / 2;

  @override
  double get maxSx => 6;
  @override
  EdgeInsets get margin => const EdgeInsets.fromLTRB(24, 76, 24, 20);
  @override
  Rect get bounds {
    final r = _outer(depth);
    return Rect.fromLTRB(-r, -r, r, max(_hub, -cos(_sweep / 2) * r));
  }

  (double, double) _angles(_Slice s) {
    final w = _sweep / (1 << s.gen);
    return (_start + w * s.index, w);
  }

  @override
  Offset? whereIs(Person p) {
    if (p == state.root) return Offset.zero;
    for (final s in _slices) {
      if (s.person == p) {
        final (a, w) = _angles(s);
        return Offset.fromDirection(a + w / 2, (_outer(s.gen) + _outer(s.gen - 1)) / 2);
      }
    }
    return null;
  }

  @override
  Person? hit(Offset p, Size s, Camera cam) {
    final w = cam.toWorld(p, s), d = w.distance;
    if (d < _hub) return state.root;
    var a = w.direction - _start;
    while (a < 0) {
      a += 2 * pi;
    }
    if (a > _sweep) return null;
    for (var g = 1; g <= depth; g++) {
      if (d >= _outer(g)) continue;
      final i = (a / _sweep * (1 << g)).floor();
      return _slices.where((x) => x.gen == g && x.index == i).firstOrNull?.person;
    }
    return null;
  }

  @override
  void paint(Canvas c, Size s, Camera cam, Moment m) {
    final path = m.state.threadPath.toSet();
    c.save();
    c.translate(s.width / 2, s.height / 2);
    c.scale(cam.sx);
    c.translate(-cam.center.dx, -cam.center.dy);
    c.drawCircle(const Offset(6, 12), _outer(depth) * .995,
        Paint()..color = C.shade(0.27)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18));
    final show = m.morph; // la roue s'ouvre
    for (final x in _slices) {
      final (a0, w0) = _angles(x);
      final mid = -pi / 2, a = mid + (a0 - mid) * show, w = w0 * show;
      final r0 = _outer(x.gen - 1), r1 = _outer(x.gen);
      final shape = Path()
        ..arcTo(Rect.fromCircle(center: Offset.zero, radius: r1), a, w, true)
        ..arcTo(Rect.fromCircle(center: Offset.zero, radius: r0), a + w, -w, false)
        ..close();
      final p = x.person;
      final edge = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = C.cloth;
      if (p == null) {
        c.drawPath(shape, Paint()..color = C.veil(0.071));
        c.drawPath(shape, edge);
        continue;
      }
      final red = p == m.state.selected || path.contains(p);
      final base = m.colorOf(p);
      // Le ton alterne d'une génération à l'autre, les femmes un peu plus claires.
      final tint = Color.lerp(base, C.wool, (x.gen.isEven ? .30 : .16) + (p.isFemale ? .14 : 0))!;
      final fill = red ? C.red : (p == m.hovered ? C.wool : tint);
      final shown = m.faded(p) ? Color.lerp(fill, C.cloth, .72)! : fill;
      c.drawPath(shape, Paint()..color = shown);
      c.drawPath(shape, edge);
      if (show == 1) _text(c, p, x, a + w / 2, w, r0, r1, cam.sx, m.export, C.on(shown));
    }
    final sel = m.state.selected == m.state.root;
    c.drawCircle(Offset.zero, _hub - 2, Paint()..color = sel ? C.red : C.wool);
    c.drawCircle(
        Offset.zero,
        _hub - 9,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = C.cloth.withValues(alpha: .35));
    final lines = TextPainter(
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: 4,
        ellipsis: '…',
        text: TextSpan(children: [
          TextSpan(text: m.state.root.name, style: cardStyle.copyWith(fontSize: _largest(m.state.root.name.split(' ').fold('', (a, b) => b.length > a.length ? b : a), min(15, 15 * drawingScale), 15 * drawingScale, (_) => _hub * 1.5), fontWeight: FontWeight.w800, color: sel ? C.deep : null)),
          TextSpan(text: '\n${m.state.root.span}', style: cardDim.copyWith(fontSize: 12 * min(drawingScale, 1.5), color: sel ? C.deep : null))
        ]))
      ..layout(maxWidth: _hub * 1.55);
    lines.paint(c, Offset(-lines.width / 2, -lines.height / 2));
    c.restore();
  }

  void _text(Canvas c, Person p, _Slice x, double mid, double w, double r0, double r1, double scale, bool export, Color ink) {
    final radial = x.gen > 3;
    final r = (r0 + r1) / 2;
    final high = radial ? w * r0 : r1 - r0;
    final base = radial ? min(14.0, high * .42) : (x.gen == 1 ? 15.0 : 13.5);
    // Un texte droit dans un anneau : la corde compte autant que l'arc.
    double roomAt(double size) => radial ? r1 - r0 - 10 : min(w * r * .94 - 8, 2 * sqrt(max(0, r1 * r1 - pow(r + size, 2))) - 4);
    // Agrandi tant que le nom tient dans sa case, qui ne grandit pas.
    final size = drawingScale <= 1 ? base * drawingScale : _largest(p.shortName, base, min(base * drawingScale, high * .6), roomAt);
    final room = roomAt(size);
    if (size * scale < (export ? 2 : 5.5)) return;
    final st = cardStyle.copyWith(fontSize: size, color: ink);
    final two = high > size * 2.5;
    final name = layoutName(p, st, room.floorToDouble());
    final years = two ? layoutText(p.span, st.copyWith(fontSize: size * .86, fontWeight: FontWeight.w400), maxWidth: room.floorToDouble()) : null;
    c.save();
    c.translate(cos(mid) * r, sin(mid) * r);
    var turn = radial ? mid : mid + pi / 2;
    // Jamais de texte à l'envers.
    while (turn > pi) {
      turn -= 2 * pi;
    }
    while (turn < -pi) {
      turn += 2 * pi;
    }
    if (turn > pi / 2 || turn < -pi / 2) turn += pi;
    c.rotate(turn);
    final h = name.height + (years?.height ?? 0);
    name.paint(c, Offset(-name.width / 2, -h / 2));
    years?.paint(c, Offset(-years.width / 2, -h / 2 + name.height));
    c.restore();
  }
}

/// La plus grande taille, entre [least] et [most], où [name] tient encore.
double _largest(String name, double least, double most, double Function(double) room) {
  for (var s = most; s > least; s -= 1) {
    if (layoutText(name, cardStyle.copyWith(fontSize: s), maxWidth: 4000).width <= room(s)) return s;
  }
  return least;
}

enum _Tie { parent, partner, child, sibling, record }

/// L'entourage : parents en haut, conjoints à droite, enfants en bas,
/// frères et sœurs à gauche, puis les proches de ces proches.
class RelationScene extends Scene {
  final AppState state;
  final Map<Person, Offset> at = {};
  final Map<Person, Offset> _old = {};
  final List<(Person, Person, _Tie)> _links = [];
  bool _blood((Person, Person, _Tie) l) => switch (l.$3) { _Tie.parent => l.$1.bondWith(l.$2) == Bond.birth, _Tie.child => l.$2.bondWith(l.$1) == Bond.birth, _ => true };
  final List<double> _rings = [];
  final double _w = 164 * max(1, drawingScale), _h = 36 * max(1, drawingScale);

  RelationScene(this.state) {
    final root = state.root;
    final kids = <Person, List<Person>>{root: []};
    final level = {root: 0};
    var ring = [root];
    List<(Person, _Tie)> near(Person p) => [
          for (final q in p.parents) (q, _Tie.parent),
          for (final q in p.partners) (q, _Tie.partner),
          for (final q in p.children) (q, _Tie.child),
          for (final q in p.siblings) (q, _Tie.sibling),
          // Seulement autour du centre : un officier d'état civil relierait tout le village.
          if (p == root) for (final q in p.company) (q, _Tie.record),
        ];
    for (var d = 1; d <= state.depth; d++) {
      final next = <Person>[];
      for (final p in ring) {
        for (final (q, tie) in near(p)) {
          if (level.containsKey(q)) continue;
          level[q] = d;
          kids[p]!.add(q);
          kids[q] = [];
          _links.add((p, q, tie));
          next.add(q);
        }
      }
      ring = next;
    }
    final leaves = <Person, double>{};
    for (final p in level.keys.toList().reversed) {
      leaves[p] = max(1, kids[p]!.fold(0.0, (a, k) => a + leaves[k]!));
    }
    // Chaque anneau est assez grand pour ses étiquettes.
    var r = 0.0;
    _rings.add(0);
    for (var d = 1; d <= state.depth; d++) {
      final n = level.values.where((v) => v == d).length;
      if (n == 0) break;
      r = max(r + (d == 1 ? 165 : 200), n * 74 * max(1, drawingScale) / (2 * pi));
      _rings.add(r);
    }
    void place(Person p, double from, double sweep) {
      final d = level[p]!;
      final a = from + sweep / 2;
      at[p] = Offset(cos(a) * _rings[d] * 1.22, sin(a) * _rings[d]);
      var x = from;
      for (final k in kids[p]!) {
        final w = sweep * leaves[k]! / leaves[p]!;
        place(k, x, w);
        x += w;
      }
    }

    at[root] = Offset.zero;
    final ties = {for (final l in _links) if (l.$1 == root) l.$2: l.$3};
    final around = kids[root]!;
    // Dans le sens horaire à partir des parents, centrés en haut.
    double share(Person p) => sqrt(leaves[p]!) + .6;
    final total = around.fold(0.0, (a, k) => a + share(k));
    if (total > 0) {
      final up = around.where((k) => ties[k] == _Tie.parent).fold(0.0, (a, k) => a + share(k));
      var a = -pi / 2 - pi * up / total;
      for (final k in around) {
        final w = 2 * pi * share(k) / total;
        place(k, a, w);
        a += w;
      }
    }
    // Écarte les étiquettes qui se touchent encore.
    final all = at.keys.where((p) => p != root).toList();
    if (all.length < 700) {
      for (var pass = 0; pass < 60; pass++) {
        var moved = false;
        for (var i = 0; i < all.length; i++) {
          for (var j = -1; j < i; j++) {
            final q = j < 0 ? root : all[j];
            final d = at[all[i]]! - at[q]!;
            final ox = _w + 14 - d.dx.abs(), oy = _h + 12 - d.dy.abs();
            if (ox <= 0 || oy <= 0) continue;
            moved = true;
            final push = oy < ox
                ? Offset(0, (d.dy < 0 ? -1 : 1) * (oy / 2 + .5))
                : Offset((d.dx < 0 ? -1 : 1) * (ox / 2 + .5), 0);
            at[all[i]] = at[all[i]]! + push * (j < 0 ? 2 : 1);
            if (j >= 0) at[q] = at[q]! - push;
          }
        }
        if (!moved) break;
      }
    }
  }

  @override
  double get maxSx => 1.5;
  @override
  EdgeInsets get margin => const EdgeInsets.fromLTRB(40, 90, 40, 60);
  @override
  Rect get bounds {
    var r = Rect.fromCenter(center: Offset.zero, width: 760, height: 420);
    for (final o in at.values) {
      r = r.expandToInclude(Rect.fromCenter(center: o, width: _w, height: _h));
    }
    return r;
  }

  @override
  void continueFrom(Scene? old) {
    if (old is RelationScene) _old.addAll(old.at);
  }

  @override
  Offset? whereIs(Person p) => at[p];

  @override
  Person? hit(Offset p, Size s, Camera cam) {
    final w = cam.toWorld(p, s);
    for (final e in at.entries) {
      if (Rect.fromCenter(center: e.value, width: _w, height: _h).inflate(4).contains(w)) return e.key;
    }
    return null;
  }

  @override
  void paint(Canvas c, Size s, Camera cam, Moment m) {
    c.save();
    c.translate(s.width / 2, s.height / 2);
    c.scale(cam.sx);
    c.translate(-cam.center.dx, -cam.center.dy);
    Offset pos(Person p) =>
        m.morph == 1 ? at[p]! : Offset.lerp(_old[p] ?? at[p]! * .6, at[p]!, m.morph)!;
    for (final r in _rings.skip(1)) {
      c.drawOval(
          Rect.fromCenter(center: Offset.zero, width: r * 2.44, height: r * 2),
          Paint()
            ..style = PaintingStyle.stroke
            ..color = C.veil(0.086));
    }
    final path = m.state.threadPath;
    Path curve(Offset x, Offset y) {
      final bend = (y - x) * .5;
      return Path()
        ..moveTo(x.dx, x.dy)
        ..cubicTo(x.dx + bend.dx * .3, x.dy + bend.dy * 1.1, y.dx - bend.dx * .3, y.dy - bend.dy * 1.1, y.dx, y.dy);
    }

    for (final (a, b, tie) in _links) {
      final line = curve(pos(a), pos(b));
      final alpha = m.faded(b) ? .25 : (path.isEmpty ? 1.0 : .5);
      switch (tie) {
        case _Tie.parent || _Tie.child:
          drawWool(c, _blood((a, b, tie)) ? line : dashed(line), m.colorOf(tie == _Tie.parent ? b : a), a == m.state.root ? 5 : 2.6, alpha: alpha);
        case _Tie.partner:
          drawWool(c, line.shift(const Offset(0, -2.4)), C.trunk, 2, alpha: alpha, shadow: false);
          drawWool(c, line.shift(const Offset(0, 2.4)), C.trunk, 2, alpha: alpha, shadow: false);
        case _Tie.sibling || _Tie.record:
          final dash = tie == _Tie.sibling ? 6.0 : .1;
          for (final k in line.computeMetrics()) {
            for (var d = 0.0; d < k.length; d += dash + 5) {
              c.drawPath(
                  k.extractPath(d, d + dash),
                  Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeCap = StrokeCap.round
                    ..strokeWidth = tie == _Tie.sibling ? 2 : 2.8
                    ..color = C.dim.withValues(alpha: alpha));
            }
          }
      }
    }
    final red = <Path>[];
    for (var i = 0; i + 1 < path.length; i++) {
      if (!at.containsKey(path[i]) || !at.containsKey(path[i + 1])) continue;
      red.add(curve(pos(path[i]), pos(path[i + 1])));
    }
    drawRedThread(c, red, m.pull, 4);
    for (final p in at.keys) {
      paintCard(c, Rect.fromCenter(center: pos(p), width: _w, height: _h), p, m.colorOf(p),
          selected: p == m.state.selected,
          hovered: p == m.hovered,
          center: p == m.state.root,
          thread: path.contains(p),
          sosa: m.state.sosa[p],
          alpha: m.faded(p) ? .3 : 1);
    }
    c.restore();
    if (m.export) return;
    // Au-dessus de l’état de l’enregistrement, écrit dans le coin.
    var x = 24.0, up = 52.0;
    for (final (name, tie) in [
      (tr('parent et enfant', 'parent and child'), _Tie.parent),
      // Le marqueur « enfant » sert ici aux liens qui ne sont pas de sang.
      if (!_links.every(_blood)) (tr('lien adoptif, d’accueil ou par remariage', 'adoptive, foster or step link'), _Tie.child),
      (tr('conjoints', 'partners'), _Tie.partner),
      (tr('frères et sœurs', 'siblings'), _Tie.sibling),
      if (_links.any((l) => l.$3 == _Tie.record)) (tr('témoin, parrain ou marraine', 'witness or godparent'), _Tie.record)
    ]) {
      final t = layoutText(name, axisStyle.copyWith(fontWeight: FontWeight.w400));
      // Une ligne au-dessus plutôt que sous les boutons de droite.
      if (x > 24 && x + 34 + t.width > s.width - 236) {
        x = 24;
        up += 22 * max(1, drawingScale);
      }
      final y = s.height - up, line = Paint()..strokeWidth = 2..color = C.trunk;
      if (tie == _Tie.parent) c.drawLine(Offset(x, y), Offset(x + 26, y), line..strokeWidth = 4.5);
      if (tie == _Tie.child) {
        c.drawLine(Offset(x, y), Offset(x + 10, y), line..strokeWidth = 4.5);
        c.drawLine(Offset(x + 16, y), Offset(x + 26, y), line);
      }
      if (tie == _Tie.partner) {
        c.drawLine(Offset(x, y - 2.4), Offset(x + 26, y - 2.4), line);
        c.drawLine(Offset(x, y + 2.4), Offset(x + 26, y + 2.4), line);
      }
      if (tie == _Tie.sibling) {
        for (var d = 0.0; d < 26; d += 10) {
          c.drawLine(Offset(x + d, y), Offset(x + d + 6, y), line);
        }
      }
      if (tie == _Tie.record) {
        for (var d = 1.0; d < 27; d += 6) {
          c.drawCircle(Offset(x + d, y), 1.4, line);
        }
      }
      t.paint(c, Offset(x + 34, y - t.height / 2));
      x += 34 + t.width + 26;
    }
  }
}
