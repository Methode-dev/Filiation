/// Une vie par ligne, de la naissance au décès, sur une échelle d'années.
library;

import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../model/kinship.dart';
import '../../model/tree.dart';
import '../state.dart';
import '../theme.dart';
import 'scene.dart';

class _Life {
  final Person person;
  final double from, to;
  final bool sureStart, sureEnd;
  _Life(this.person, this.from, this.to, this.sureStart, this.sureEnd);
}

class TimeScene extends Scene {
  final AppState state;
  final List<_Life> _rows = [];
  final Map<Person, int> _row = {};
  late final double _min, _max;

  TimeScene(this.state) {
    final near = ancestors(state.root);
    final now = DateTime.now().year.toDouble();
    final who = <Person>[];
    void walk(Person p, Set<Person> seen) {
      if (!seen.add(p) || near[p]! > state.depth) return;
      if (p.father != null) walk(p.father!, seen);
      who.add(p);
      for (final q in p.lineParents.where((q) => q != p.father)) {
        walk(q, seen);
      }
    }

    walk(state.root, {});
    // La descendance de la racine et les fratries proches complètent le tableau.
    final close = {...state.root.siblings, ...state.root.partners, ...state.root.children}..removeAll(who);
    who.addAll(close);
    for (final p in who) {
      final known = p.birthDate?.ordinal;
      final est = known ?? state.tree.estimatedYear(p.id)?.toDouble();
      if (est == null) continue;
      final d = p.deathDate?.ordinal;
      final end = d ?? (p.maybeLiving ? now : est + 60);
      _rows.add(_Life(p, est, max(end, est + 1), known != null && p.birthDate!.qualifier.isEmpty, d != null || p.maybeLiving));
    }
    _rows.sort((a, b) {
      final la = state.lineOf[a.person] ?? -1, lb = state.lineOf[b.person] ?? -1;
      return la != lb ? la.compareTo(lb) : b.from.compareTo(a.from);
    });
    for (var i = 0; i < _rows.length; i++) {
      _row[_rows[i].person] = i;
    }
    _min = _rows.isEmpty ? 1800 : _rows.map((r) => r.from).reduce(min);
    _max = _rows.isEmpty ? now : _rows.map((r) => r.to).reduce(max);
  }

  @override
  bool get isotropic => false;
  @override
  double get maxSx => 12;
  @override
  double get maxSy => 30 * max(1, drawingScale);
  double get _head => 84 + 16 * max(1, drawingScale);
  @override
  EdgeInsets get margin => EdgeInsets.fromLTRB(36, _head + 12, 220 * max(1, drawingScale), 36);
  @override
  Rect get bounds => Rect.fromLTRB(_min, 0, _max, max(_rows.length - 1, 1).toDouble());

  @override
  Offset? whereIs(Person p) =>
      _row[p] == null ? null : Offset((_rows[_row[p]!].from + _rows[_row[p]!].to) / 2, _row[p]!.toDouble());

  @override
  Person? hit(Offset p, Size s, Camera cam) {
    final w = cam.toWorld(p, s);
    final i = w.dy.round();
    if (i < 0 || i >= _rows.length) return null;
    final r = _rows[i];
    return w.dx > r.from - 6 / cam.sx && w.dx < r.to + 160 / cam.sx ? r.person : null;
  }

  @override
  void paint(Canvas c, Size s, Camera cam, Moment m) {
    final step = [10, 20, 25, 50, 100, 200].firstWhere((k) => k * cam.sx > 54 * drawingScale, orElse: () => 500);
    final y0 = cam.toWorld(Offset.zero, s).dx, y1 = cam.toWorld(Offset(s.width, 0), s).dx;
    final ticks = [for (var y = (y0 / step).ceil() * step; y < y1; y += step) y];
    for (final y in ticks) {
      final x = cam.toScreen(Offset(y.toDouble(), 0), s).dx;
      c.drawLine(Offset(x, _head - 2), Offset(x, s.height),
          Paint()..color = y % 100 == 0 ? C.veil(0.19) : C.veil(0.078));
    }
    final path = m.state.threadPath, on = path.toSet();
    final thick = (cam.sy * .52).clamp(1.6, 13.0);
    final ends = <Person, Offset>{};
    for (var i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      final a = cam.toScreen(Offset(r.from, i.toDouble()), s);
      final b = cam.toScreen(Offset(r.from + (r.to - r.from) * m.morph, i.toDouble()), s);
      ends[r.person] = a;
      if (a.dy < 60 || a.dy > s.height + 20) continue;
      final hot = on.contains(r.person) || r.person == m.state.selected;
      final color = hot ? C.red : (r.person == m.hovered ? C.wool : m.colorOf(r.person));
      final alpha = m.faded(r.person) ? .2 : 1.0;
      if (thick < 3.4) {
        c.drawLine(a, b, Paint()..strokeWidth = thick..color = color.withValues(alpha: alpha));
      } else {
        drawWool(c, Path()..moveTo(a.dx, a.dy)..lineTo(b.dx, b.dy), color, thick, alpha: alpha);
      }
      // Une extrémité supposée s'effiloche.
      void fray(Offset at, double dir) {
        for (var k = -1; k <= 1; k++) {
          c.drawLine(
              at,
              at + Offset(dir * thick * 1.1, k * thick * .55),
              Paint()
                ..strokeWidth = max(.8, thick * .13)
                ..color = color.withValues(alpha: alpha * .8));
        }
      }

      if (thick > 4) {
        if (!r.sureStart) fray(a - Offset(thick * .4, 0), -1);
        if (!r.sureEnd) fray(b + Offset(thick * .4, 0), 1);
      }
    }
    if (path.length > 1) {
      final parts = <Path>[];
      for (var i = 0; i + 1 < path.length; i++) {
        final a = ends[path[i]], b = ends[path[i + 1]];
        if (a == null || b == null) continue;
        final k = (b.dx - a.dx) * .5;
        parts.add(Path()..moveTo(a.dx, a.dy)..cubicTo(a.dx + k, a.dy, b.dx - k, b.dy, b.dx, b.dy));
      }
      drawRedThread(c, parts, m.pull, 2.6);
    }
    final labels = Labels(s);
    final order = [
      ..._rows.where((r) => r.person == m.hovered || r.person == m.state.selected),
      ..._rows.where((r) => on.contains(r.person)),
      ..._rows
    ];
    final done = <Person>{};
    for (final r in order) {
      if (!done.add(r.person) || m.faded(r.person)) continue;
      final o = cam.toScreen(Offset(r.to, _row[r.person]!.toDouble()), s) + Offset(thick / 2 + 12, 0);
      if (o.dy < _head + 4 || o.dy > s.height) continue;
      final hot = r.person == m.hovered || r.person == m.state.selected;
      labels.draw(c, cam.sy > 13 || hot ? '${r.person.name}  ${r.person.span}' : r.person.name, o,
          chip: r.person == m.state.selected ? C.red : (r.person == m.hovered ? C.wool : null), force: hot);
    }
    c.drawRect(
        Rect.fromLTWH(0, 0, s.width, _head),
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, _head - 16), Offset(0, _head), [C.cloth, C.cloth.withValues(alpha: 0)]));
    for (final y in ticks) {
      final t = layoutText('$y', axisStyle.copyWith(color: y % 100 == 0 ? C.wool : C.dim));
      t.paint(c, Offset(cam.toScreen(Offset(y.toDouble(), 0), s).dx - t.width / 2, 74));
    }
  }
}
