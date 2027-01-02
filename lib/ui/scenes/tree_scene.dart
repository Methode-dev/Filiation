/// Fil, ascendance, descendance et sablier : le passé à gauche, chaque
/// génération dans sa colonne.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import '../../i18n.dart';
import '../../model/layout.dart';
import '../../model/bond.dart';
import '../../model/proof.dart';
import '../../model/tree.dart';
import '../state.dart';
import '../theme.dart';
import 'scene.dart';

class TreeScene extends Scene {
  final AppState state;
  final TreeLayout layout;
  final Map<Person, Offset> at = {};
  final Map<Person, Offset> _old = {};
  final List<(Person, Person)> _links = []; // enfant, parent
  final Set<(Person, Person)> _notBlood = {};
  final List<(Person, Person)> _couples = [];
  late final List<Person> _byWeight;

  TreeScene._(this.state, this.layout) {
    layout.spots.forEach((p, s) => at[p] = Offset(-s.generation.toDouble(), s.row));
    for (final p in at.keys) {
      for (final q in p.parents) {
        if (!at.containsKey(q)) continue;
        _links.add((p, q));
        if (p.bondWith(q) != Bond.birth) _notBlood.add((p, q));
      }
      for (final f in p.families) {
        final q = f.other(p);
        if (q != null && p.id.compareTo(q.id) < 0 && at.containsKey(q) && !f.children.any(at.containsKey)) {
          _couples.add((p, q));
        }
      }
    }
    // Les brins épais passent par-dessus les autres.
    int w((Person, Person) l) => layout.weight[l.$1] != null ? (layout.weight[l.$2] ?? -1) : -1;
    _links.sort((a, b) => w(a).compareTo(w(b)));
    _byWeight = at.keys.toList()
      ..sort((a, b) => (layout.weight[b] ?? -1).compareTo(layout.weight[a] ?? -1));
  }

  factory TreeScene(AppState st) {
    final r = st.root, d = st.depth;
    return TreeScene._(
        st,
        switch (st.view) {
          ViewKind.up => TreeLayout.build(st.tree, r, only: ancestorsWithin(r, d)),
          ViewKind.down => TreeLayout.build(st.tree, r, only: descendantsOf(r, d), spread: true),
          ViewKind.hourglass => TreeLayout.build(st.tree, r,
              only: {...ancestorsWithin(r, d), ...descendantsOf(r, d)}, spread: true),
          _ => TreeLayout.build(st.tree, r),
        });
  }

  @override
  bool get isotropic => false;
  @override
  double get maxSx => 236 * max(1, drawingScale);
  @override
  double get maxSy => 46 * max(1, drawingScale);
  @override
  EdgeInsets get margin => EdgeInsets.fromLTRB(40, 84 + 16 * max(1, drawingScale), max(190, layoutText(state.root.name, labelStyle).width + 30), 46);
  @override
  Rect get bounds =>
      Rect.fromLTRB(-layout.maxGen.toDouble(), 0, -layout.minGen.toDouble(), max(layout.rows, 1).toDouble());

  @override
  void continueFrom(Scene? old) {
    if (old is TreeScene) _old.addAll(old.at);
  }

  @override
  Offset? whereIs(Person p) => at[p];

  double _cardW(Camera c) => min(196 * max(1, drawingScale), c.sx - 30);
  bool _cards(Camera c) => c.sy >= 19 * max(1, drawingScale) && c.sx >= 130 * max(1, drawingScale);

  @override
  Person? hit(Offset p, Size s, Camera cam) {
    final cards = _cards(cam);
    Person? best;
    var d = cards ? double.infinity : 14.0;
    final w = cards ? _cardW(cam) : 0.0;
    for (final e in at.entries) {
      final o = cam.toScreen(e.value, s);
      if ((o.dy - p.dy).abs() > max(cam.sy / 2, 14)) continue;
      if (cards) {
        if (p.dx < o.dx - 6 || p.dx > o.dx + w || (o.dy - p.dy).abs() > cam.sy / 2) continue;
        return e.key;
      }
      final x = (o - p).distance;
      if (x < d) {
        d = x;
        best = e.key;
      }
    }
    return best;
  }

  @override
  void paint(Canvas c, Size s, Camera cam, Moment m) {
    final cards = _cards(cam);
    final pos = <Person, Offset>{};
    for (final e in at.entries) {
      final from = m.morph < 1 ? _old[e.key] : null;
      pos[e.key] = cam.toScreen(from == null ? e.value : Offset.lerp(from, e.value, m.morph)!, s);
    }
    final view = (Offset.zero & s).inflate(220);

    // Repères de générations
    final step = cam.sx < 24 ? 2 : 1;
    for (var g = layout.minGen; g <= layout.maxGen; g++) {
      final x = cam.toScreen(Offset(-g.toDouble(), 0), s).dx;
      if (x < 0 || x > s.width || g % step != 0) continue;
      c.drawLine(Offset(x, 80 + 16 * max(1, drawingScale)), Offset(x, s.height), Paint()..color = C.veil(0.071));
    }

    final cardW = cards ? _cardW(cam) : 0.0;
    // Le brin part du bord droit de la carte du parent.
    Path link(Offset child, Offset parent) {
      final a = parent + Offset(cardW, 0);
      if (a.dx > child.dx) {
        // Même colonne ou colonne inversée : une boucle courte.
        final k = 26.0 + (a.dy - child.dy).abs() * .1;
        return Path()
          ..moveTo(child.dx, child.dy)
          ..cubicTo(child.dx - k, child.dy, parent.dx - k, parent.dy, parent.dx, parent.dy);
      }
      final k = (child.dx - a.dx) * .52;
      return Path()
        ..moveTo(child.dx, child.dy)
        ..cubicTo(child.dx - k, child.dy, a.dx + k, a.dy, a.dx, a.dy);
    }

    bool seen(Offset a, Offset b) => view.overlaps(Rect.fromPoints(a, b).inflate(1));
    final dimAll = m.state.threadPath.isNotEmpty ? .5 : 1.0;
    for (final (a, b) in _couples) {
      if (seen(pos[a]!, pos[b]!)) {
        c.drawPath(
            link(pos[a]!, pos[b]! - Offset(cardW, 0)),
            Paint()
              ..style = PaintingStyle.stroke
              ..color = C.other.withValues(alpha: .4 * dimAll));
      }
    }
    final zoomed = (cam.sy / 9).clamp(.55, 1.5);
    final contested = <(Path, double)>[];
    for (final (child, parent) in _links) {
      final a = pos[child]!, b = pos[parent]!;
      if (!seen(a, b)) continue;
      final w = layout.weight[child] == null ? null : layout.weight[parent];
      final off = m.faded(child) || m.faded(parent);
      final main = w != null && layout.weight.containsKey(child);
      final width = main ? (1.3 + 1.05 * log(w + 1)) * zoomed : 1.0;
      final way = link(a, b);
      final alpha = (off ? .22 : main ? 1.0 : .55) * dimAll;
      if (state.showsProofs) {
        final s = Proofs.of(state.tree).state((child, parent)), w = max(width.clamp(0, 5.0).toDouble(), 1.2);
        final stroke = switch (s) { LinkState.proven || LinkState.contested => way, LinkState.none => dashed(way, .1, max(5, w * 2.4)), _ => dashed(way, 7 + w, 6 + w) };
        drawWool(c, stroke, s == LinkState.contested ? C.redSoft : main ? m.colorOf(parent) : C.other, w, alpha: alpha, shadow: s == LinkState.proven || s == LinkState.contested);
        if (s == LinkState.contested) contested.add((way, alpha));
        continue;
      }
      drawWool(c, _notBlood.contains((child, parent)) ? dashed(way) : way, main ? m.colorOf(parent) : C.other, max(width, .9), alpha: alpha);
    }

    for (final (way, alpha) in contested) {
      final k = way.computeMetrics().first, o = k.getTangentForOffset(k.length / 2)!.position;
      c.drawCircle(o, 8, Paint()..color = C.deep);
      c.drawCircle(o, 8, Paint()..color = C.redSoft.withValues(alpha: alpha)..style = PaintingStyle.stroke..strokeWidth = 1.6);
      final bang = layoutText('!', labelStyle.copyWith(color: C.redSoft.withValues(alpha: alpha), fontWeight: FontWeight.w800));
      bang.paint(c, o - Offset(bang.width / 2, bang.height / 2));
    }

    final path = m.state.threadPath;
    if (path.length > 1) {
      final parts = <Path>[];
      for (var i = 0; i + 1 < path.length; i++) {
        final a = pos[path[i]], b = pos[path[i + 1]];
        if (a == null || b == null) continue;
        // Toujours tracé dans le sens de la marche, pour que l'aiguille avance.
        if (path[i + 1].parents.contains(path[i])) {
          parts.add(_reverse(link(b, a)));
        } else {
          parts.add(link(a, b));
        }
      }
      drawRedThread(c, parts, m.pull, (3.6 * zoomed).clamp(3, 6));
    }

    final onPath = path.toSet();
    final labels = Labels(s);
    if (cards) {
      for (final p in at.keys) {
        final o = pos[p]!;
        if (view.contains(o)) _card(c, p, o, cardW, min(36.0 * max(1, drawingScale), cam.sy - 5), m, onPath);
      }
    } else {
      final r = (cam.sy * .34).clamp(1.5, 7.0);
      for (final p in at.keys) {
        final o = pos[p]!;
        if (!view.contains(o)) continue;
        final sel = p == m.state.selected || p == m.hovered;
        drawButton(c, o, sel ? max(r, 6) : r, p, onPath.contains(p) ? C.red : m.colorOf(p),
            alpha: m.faded(p) ? .25 : dimAll == 1 || onPath.contains(p) || sel ? 1 : .6, ring: p.hasRecord && r > 2.5);
      }
      void name(Person p, {Color? chip, bool force = false}) =>
          labels.draw(c, p.name, pos[p]! + Offset(r + 9, 0), chip: chip, force: force);
      if (m.hovered != null && pos.containsKey(m.hovered)) name(m.hovered!, chip: C.wool, force: true);
      final sel = m.state.selected;
      if (sel != null && sel != m.hovered && pos.containsKey(sel)) name(sel, chip: C.red, force: true);
      for (final p in path) {
        if (pos.containsKey(p)) name(p, chip: C.wool);
      }
      if (pos.containsKey(m.state.root)) name(m.state.root);
      if (m.state.highlightLabel != null) {
        m.state.highlight.where(pos.containsKey).forEach(name);
      } else {
        // En vue lointaine, seules les têtes de branches ; de près, tout ce qui tient.
        final wanted = cam.sy > 11 ? _byWeight.length : (s.height / 48).round();
        for (final p in _byWeight.take(wanted)) {
          if (path.isEmpty || cam.sy > 11) name(p);
        }
      }
    }

    // Bandeau des générations, par-dessus.
    for (var g = layout.minGen; g <= layout.maxGen; g++) {
      final x = cam.toScreen(Offset(-g.toDouble(), 0), s).dx;
      if (x < 0 || x > s.width || g % step != 0) continue;
      final t = layoutText(g == 0 ? '0' : '${g.abs()}', axisStyle);
      final o = Offset(x - t.width / 2, 74);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(o.dx - 5, o.dy - 1, t.width + 10, t.height + 2), const Radius.circular(3)),
          Paint()..color = C.cloth.withValues(alpha: 0.8));
      t.paint(c, o);
    }
    if (cam.sx > 90) {
      final x = cam.toScreen(const Offset(0, 0), s).dx;
      final t = layoutText(tr('génération', 'generation'), axisStyle.copyWith(fontWeight: FontWeight.w400));
      if (x > 0 && x < s.width) t.paint(c, Offset(x + 14, 74));
    }
  }

  static Path _reverse(Path p) {
    final m = p.computeMetrics().first;
    final out = Path();
    const n = 24;
    for (var i = 0; i <= n; i++) {
      final o = m.getTangentForOffset(m.length * (1 - i / n))!.position;
      i == 0 ? out.moveTo(o.dx, o.dy) : out.lineTo(o.dx, o.dy);
    }
    return out;
  }

  void _card(Canvas c, Person p, Offset o, double w, double h, Moment m, Set<Person> onPath) {
    final sel = p == m.state.selected;
    final alpha = m.faded(p) ? .3 : 1.0;
    paintCard(c, Rect.fromLTWH(o.dx, o.dy - h / 2, w, h), p, m.colorOf(p),
        selected: sel, thread: onPath.contains(p), hovered: p == m.hovered, center: p == m.state.root, alpha: alpha, sosa: m.state.sosa[p]);
  }
}

/// L'étiquette de tissu qui porte un nom et deux dates.
void paintCard(Canvas c, Rect r, Person p, Color color,
    {bool selected = false, bool thread = false, bool hovered = false, bool center = false, double alpha = 1, BigInt? sosa}) {
  if (alpha < 1) c.saveLayer(r.inflate(4), Paint()..color = Color.fromRGBO(0, 0, 0, alpha));
  final box = RRect.fromRectAndRadius(r, const Radius.circular(2));
  c.drawRRect(box.shift(const Offset(2, 3)), Paint()..color = C.shade(.4));
  c.drawRRect(box, Paint()..color = selected ? C.red : C.wool);
  c.save();
  c.clipRRect(box);
  c.drawRect(Rect.fromLTWH(r.left, r.top, 6, r.height), Paint()..color = thread ? C.red : color);
  c.restore();
  if (hovered || center) {
    c.drawRRect(
        box.inflate(3),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = center ? 2.4 : 1.6
          ..color = center && !hovered ? C.red : C.wool);
  }
  final left = r.left + 13, room = r.width - 20;
  final dim = selected ? cardDim.copyWith(color: C.deep) : cardDim, ink = selected ? cardStyle.copyWith(color: C.deep) : cardStyle;
  final k = drawingScale;
  if (r.height >= 31 * max(1, k)) {
    layoutName(p, ink, room).paint(c, Offset(left, r.top + r.height / 2 - 16 * k));
    final n = sosa == null || sosa.bitLength > 24 ? null : layoutText('$sosa', dim);
    if (n != null) n.paint(c, Offset(r.right - 7 - n.width, r.top + r.height / 2 + 1));
    layoutText(p.vitals, dim, maxWidth: room - (n == null ? 0 : n.width + 6)).paint(c, Offset(left, r.top + r.height / 2 + 1));
  } else {
    final size = min(13.0 * k, r.height * .72);
    final st = ink.copyWith(fontSize: size), ds = dim.copyWith(fontSize: size - 1);
    final years = layoutText(p.span, ds, maxWidth: room * .5);
    final showYears = room > 150 * max(1, k);
    final name = layoutName(p, st, (showYears ? room - years.width - 6 : room).floorToDouble());
    name.paint(c, Offset(left, r.center.dy - name.height / 2));
    if (showYears) years.paint(c, Offset(r.right - 7 - years.width, r.center.dy - years.height / 2));
  }
  if (alpha < 1) c.restore();
}
