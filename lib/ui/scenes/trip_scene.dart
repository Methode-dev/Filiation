/// Un point par personne sur la carte, à l'année choisie.
library;

import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../i18n.dart';
import '../../model/travels.dart';
import '../../model/tree.dart';
import '../theme.dart';
import '../trip.dart';
import 'scene.dart';
import 'world_map.dart';

class Dot {
  final Person p;
  final Presence w;

  /// Place en pixels du monde à l'échelle du moment.
  final Offset at;
  final double r;
  final ui.Image? face;
  const Dot(this.p, this.w, this.at, this.r, this.face);
}

class TripScene extends Scene {
  final Trip trip;
  TripScene(this.trip);

  @override
  Listenable? get redraw => Listenable.merge([WorldMap.instance?.backdrop, trip, trip.motion]);
  @override
  double get maxSx => 900;
  @override
  double get maxSy => 900;
  @override
  EdgeInsets get margin => const EdgeInsets.fromLTRB(50, 150, 90, 40);

  /// Agrandit points et textes, pour une vidéo.
  double scale = 1;

  /// Vrai quand le fond de carte est déjà dessiné.
  bool grounded = false;

  /// Oublie les places précédentes : le film repart du début.
  void forget() {
    _last.clear();
    _before = {};
    _stamp = -1;
  }

  static Offset world(Spot s) => project(s.lat, s.lon);

  /// Cadre [spots] sans qu'un lieu lointain écrase les autres.
  static Rect around(List<Spot> spots) {
    if (spots.isEmpty) return Rect.fromPoints(project(51.3, -5), project(42.2, 8.3));
    final pts = spots.map(world);
    double q(Iterable<double> v, double f) {
      final l = v.toList()..sort();
      return l[((l.length - 1) * f).round()];
    }

    final xs = pts.map((o) => o.dx), ys = pts.map((o) => o.dy);
    final r = Rect.fromLTRB(q(xs, .04), q(ys, .04), q(xs, .96), q(ys, .96));
    return Rect.fromCenter(center: r.center, width: max(r.width * 1.25, 2.4), height: max(r.height * 1.25, 2));
  }

  @override
  late final Rect bounds = around([for (final l in trip.travels.of.values) for (final t in l) t.spot]);

  @override
  void zoom(Camera cam, double f, Offset focal, Size s) {
    final w = cam.toWorld(focal, s);
    cam.sx = cam.sy = (cam.sx * f).clamp(3, 900);
    cam.center += w - cam.toWorld(focal, s);
  }

  @override
  Offset? whereIs(Person p) {
    final w = trip.travels.at(p, trip.year, trip.span);
    return w == null ? null : world(w.spot);
  }

  // ------------------------------------------------------- places des points

  List<Dot> dots = const [];
  List<(Offset, String, int)> _names = const [];
  int _stamp = -1;
  double _sx = 0;
  final Map<Person, Offset> _last = {};
  Map<Person, Offset> _before = {};

  /// Les lieux qui se chevauchent à l'écran se regroupent autour du plus peuplé.
  void arrange(double sx) {
    final fresh = _stamp != trip.stamp;
    if (!fresh && _sx == sx) return;
    if (fresh) _before = {..._last};
    _stamp = trip.stamp;
    _sx = sx;
    final by = <Spot, List<(Person, Presence)>>{};
    for (final x in trip.now) {
      (by[x.$2.spot] ??= []).add(x);
    }
    // Les visages demandent de la place : de près, et pour peu de monde.
    final small = (sx > 300 ? 5.0 : 4.0) * scale, big = 15.0 * scale;
    final faces = <Person, ui.Image>{};
    if (sx >= 110 || trip.hero != null) {
      for (final l in by.values) {
        final seen = {for (final (p, _) in l) if (trip.face(p) case final f?) p: f};
        if (seen.length <= 30) faces.addAll(seen);
      }
    }
    // Chaque point prend sa part de surface autour du centre, les visages d'abord.
    double area(Person p) => pow(1.95 * (faces.containsKey(p) ? big : small), 2).toDouble();
    double reach(List<(Person, Presence)> l) => sqrt(l.fold(0.0, (n, x) => n + area(x.$1))) + small;
    final groups = <_Group>[];
    for (final e in by.entries.toList()..sort((a, b) => b.value.length != a.value.length ? b.value.length - a.value.length : a.key.name.compareTo(b.key.name))) {
      final o = world(e.key) * sx, r = reach(e.value);
      final near = groups.where((g) => (g.at - o).distance < g.reach + r).firstOrNull;
      (near ?? (groups..add(_Group(o, e.key))).last)
        ..add(e.value)
        ..reach = reach((near ?? groups.last).who);
    }
    final out = <Dot>[], names = <(Offset, String, int)>[];
    for (final g in groups) {
      int rank((Person, Presence) x) => (faces.containsKey(x.$1) ? 10 : 0) + x.$2.sure.index;
      g.who.sort((a, b) => rank(a) != rank(b) ? rank(b) - rank(a) : a.$1.id.compareTo(b.$1.id));
      var sum = 0.0, d = 0.0, r = small;
      for (final (j, (p, w)) in g.who.indexed) {
        final f = faces[p], a = j * 2.39996;
        r = f == null ? small : big;
        if (j > 0) sum += area(p);
        d = sqrt(sum) + (f == null && faces.containsKey(g.who.first.$1) ? big - small : 0);
        out.add(Dot(p, w, g.at + Offset(cos(a), sin(a)) * d, r, f));
      }
      final n = g.places - 1;
      final more = n < 1 ? '' : tr(n == 1 ? ' et 1 autre lieu' : ' et $n autres lieux', n == 1 ? ' and 1 other place' : ' and $n other places');
      names.add((g.at + Offset(0, d + r + 11 * scale), '${g.spot.name}$more', g.who.length));
    }
    dots = out;
    _names = names;
  }

  Offset _at(Dot d) {
    final from = _before[d.p], t = trip.ease;
    return from == null || t >= 1 ? d.at : Offset.lerp(from * _sx, d.at, t)!;
  }

  @override
  Person? hit(Offset p, Size s, Camera cam) {
    arrange(cam.sx);
    final shift = cam.toScreen(Offset.zero, s);
    Person? best;
    var least = double.infinity;
    for (final d in dots) {
      final k = (_at(d) + shift - p).distance;
      if (k < max(d.r, 10) && k < least) (best, least) = (d.p, k);
    }
    return best;
  }

  @override
  void continueFrom(Scene? old) {
    if (old is TripScene) _last.addAll({for (final e in old._last.entries) if (trip.st.tree.persons[e.key.id] case final p?) p: e.value});
  }

  // ------------------------------------------------------------------ dessin

  final Map<(bool, double), Path> _dash = {};
  static RRect _shape(Person p, Offset o, double r) => p.isFemale
      ? RRect.fromRectAndRadius(Rect.fromCircle(center: o, radius: r), Radius.circular(r))
      : RRect.fromRectAndRadius(Rect.fromCircle(center: o, radius: r * .9), Radius.circular(r * .3));

  /// Plein : prouvé. Anneau clair : probable. Pointillé : lieu inconnu.
  void mark(Canvas c, Person p, Offset o, double r, Sure sure, Color color, [ui.Image? face]) {
    final shape = _shape(p, o, r);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = face != null ? 2.4 * scale : max(1.4, r * .36)
      ..color = color;
    if (face != null) {
      c.save();
      c.clipRRect(shape);
      final w = face.width.toDouble(), h = face.height.toDouble(), side = min(w, h);
      // Un visage est plutôt en haut d'un portrait en hauteur.
      final src = Rect.fromLTWH((w - side) / 2, (h - side) * .2, side, side);
      c.drawImageRect(face, src, shape.outerRect, Paint()..filterQuality = FilterQuality.medium..color = Color.fromRGBO(0, 0, 0, sure == Sure.unknown ? .45 : 1.0));
      c.restore();
    }
    switch (sure) {
      case Sure.proven:
        face == null ? c.drawRRect(shape, Paint()..color = color) : c.drawRRect(shape, line);
      case Sure.probable:
        if (face == null) c.drawRRect(shape, Paint()..color = C.land);
        if (face == null) c.drawRRect(shape, Paint()..color = color.withValues(alpha: .3));
        c.drawRRect(shape.deflate(line.strokeWidth / 2), line);
      case Sure.unknown:
        if (face == null) c.drawRRect(shape, Paint()..color = C.land);
        final path = _dash.putIfAbsent((p.isFemale, r), () => dashed(Path()..addRRect(_shape(p, Offset.zero, r * .88)), 2.4 * scale, 2 * scale));
        c.drawPath(path.shift(o), line..strokeWidth = 1.3 * scale);
    }
  }

  @override
  void paint(Canvas c, Size s, Camera cam, Moment m) {
    final back = WorldMap.instance?.backdrop;
    if (!grounded) m.export ? back?.vector(c, s, cam) : back?.paint(c, s, cam);
    if (!trip.ready) {
      Labels(s).draw(c, tr('Chargement des lieux…', 'Loading places…'), s.center(Offset.zero), align: TextAlign.center, force: true);
      return;
    }
    arrange(cam.sx);
    final shift = cam.toScreen(Offset.zero, s), sel = trip.focus;
    if (sel != null) _journey(c, s, cam, sel, m);
    _last.clear();
    Dot? mine, pointed;
    for (final d in dots) {
      final w = _at(d);
      _last[d.p] = w / _sx;
      final o = w + shift;
      if (d.p == sel) mine = d;
      if (d.p == m.hovered) pointed = d;
      if (o.dx < -20 || o.dy < -20 || o.dx > s.width + 20 || o.dy > s.height + 20) continue;
      mark(c, d.p, o, d.r, d.w.sure, d.p == sel ? C.red : trip.tint(d.p) ?? m.colorOf(d.p), d.face);
    }
    if (mine != null) {
      c.drawRRect(_shape(mine.p, _at(mine) + shift, mine.r + 4 * scale), Paint()..style = PaintingStyle.stroke..strokeWidth = 2.6 * scale..color = C.red);
    }
    final labels = Labels(s);
    for (final (o, t, n) in _names) {
      final size = (13 + min(5.0, sqrt(n) * .6)) * scale * (m.export ? 1 : drawingScale);
      final text = layoutText(t, labelStyle.copyWith(fontSize: size.roundToDouble()));
      final at = o + shift + Offset(-text.width / 2, 0);
      final double x = at.dx + text.width < 0 || at.dx > s.width ? at.dx : at.dx.clamp(4.0, max(4.0, s.width - text.width - 4)).toDouble();
      if (labels.take(Rect.fromLTWH(x - 3, at.dy, text.width + 6, text.height))) text.paint(c, Offset(x, at.dy));
    }
    if (pointed != null && !m.export) _tip(c, s, pointed, _at(pointed) + shift);
  }

  /// Le parcours : d'un trait jusqu'à l'année montrée, en pointillé au-delà.
  void _journey(Canvas c, Size s, Camera cam, Person p, Moment m) {
    final l = trip.travels.of[p];
    if (l == null) return;
    final done = <Path>[], ahead = <Path>[];
    for (var i = 0; i + 1 < l.length; i++) {
      if (identical(l[i].spot, l[i + 1].spot)) continue;
      final a = cam.toScreen(world(l[i].spot), s), b = cam.toScreen(world(l[i + 1].spot), s), d = b - a;
      final mid = (a + b) / 2 + Offset(d.dy, -d.dx) * .16;
      (l[i + 1].year <= trip.year ? done : ahead).add(Path()..moveTo(a.dx, a.dy)..quadraticBezierTo(mid.dx, mid.dy, b.dx, b.dy));
    }
    if (!m.export) {
      for (final x in ahead) {
        c.drawPath(dashed(x, 5, 6), Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = C.red.withValues(alpha: .6));
      }
    }
    drawRedThread(c, done, 1, 3 * scale);
    for (final t in l) {
      if (t.year <= trip.year) c.drawCircle(cam.toScreen(world(t.spot), s), 4 * scale, Paint()..color = C.red);
    }
  }

  void _tip(Canvas c, Size s, Dot d, Offset o) {
    final face = trip.face(d.p), age = ageAt(d.p, trip.year);
    final a = layoutText(d.p.name, cardStyle, maxWidth: 260 * max(1, drawingScale)), b = layoutText([d.w.spot.name, if (age.isNotEmpty) age].join(', '), cardDim, maxWidth: 260 * max(1, drawingScale));
    final side = face == null ? 0.0 : 54.0;
    final w = max(a.width, b.width) + 22 + (face == null ? 0.0 : side + 9), h = max<double>(a.height + b.height + 14, side + 12);
    var at = o + const Offset(14, 14);
    if (at.dx + w > s.width - 8) at = Offset(o.dx - w - 14, at.dy);
    if (at.dy + h > s.height - 8) at = Offset(at.dx, o.dy - h - 14);
    c.drawRRect(RRect.fromRectAndRadius((at & Size(w, h)).shift(const Offset(1.5, 3)), const Radius.circular(6)), Paint()..color = C.shade(.45));
    c.drawRRect(RRect.fromRectAndRadius(at & Size(w, h), const Radius.circular(6)), Paint()..color = C.wool);
    var x = at.dx + 11;
    if (face != null) {
      final r = Rect.fromLTWH(at.dx + 6, at.dy + 6, side, side), k = min(face.width, face.height).toDouble();
      c.save();
      c.clipRRect(RRect.fromRectAndRadius(r, const Radius.circular(4)));
      c.drawImageRect(face, Rect.fromLTWH((face.width - k) / 2, (face.height - k) * .2, k, k), r, Paint()..filterQuality = FilterQuality.medium);
      c.restore();
      x = r.right + 10;
    }
    final y = at.dy + (h - a.height - b.height) / 2;
    a.paint(c, Offset(x, y));
    b.paint(c, Offset(x, y + a.height));
  }
}

class _Group {
  final Offset at;
  final Spot spot;
  final who = <(Person, Presence)>[];
  int places = 0;
  double reach = 0;
  _Group(this.at, this.spot);
  void add(List<(Person, Presence)> l) {
    who.addAll(l);
    places++;
  }
}
