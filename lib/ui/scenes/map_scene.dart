/// La carte des lieux, dessinée sur place : aucune tuile n'est téléchargée.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../i18n.dart';
import '../../model/gazetteer.dart';
import '../../model/tree.dart';
import '../state.dart';
import '../theme.dart';
import 'scene.dart';

double _mercY(double lat) => -log(tan(pi / 4 + lat.clamp(-84, 84) * pi / 360)) * 180 / pi;
Offset project(double lat, double lon) => Offset(lon, _mercY(lat));

class WorldMap {
  final Path land = Path(), areas = Path(), rivers = Path();
  static WorldMap? instance;
  static Future<WorldMap> load() async {
    if (instance != null) return instance!;
    final gz = (await rootBundle.load('assets/geo/monde.json.gz')).buffer.asUint8List();
    final data = await Isolate.run(() => jsonDecode(utf8.decode(gzip.decode(gz))) as Map<String, dynamic>);
    final w = WorldMap();
    void fill(Path p, List lines, bool close) {
      for (final l in lines) {
        final v = l as List;
        for (var i = 0; i + 1 < v.length; i += 2) {
          final o = project((v[i + 1] as num) / 1000, (v[i] as num) / 1000);
          i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
        }
        if (close) p.close();
      }
    }

    fill(w.land, data['pays'] as List, true);
    fill(w.areas, data['deps'] as List, true);
    fill(w.rivers, data['fleuves'] as List, false);
    return instance = w;
  }
}

class Site {
  final String name;
  final Offset at;
  final Map<Person, List<Event>> people = {};
  Site(this.name, this.at);
}

/// Regroupe les lieux cités et met à part ceux qu'on ne sait pas situer.
class Sites {
  final List<Site> all = [];
  final Map<String, int> unknown = {};
  final Map<Person, List<Site>> of = {};

  Sites(AppState st) {
    final byKey = <String, Site>{};
    void add(Person p, Event e) {
      final place = e.place;
      if (place == null) return;
      final pin = mapOf(e), town = pin == null ? st.gazetteer?.locate(place) : null;
      if (pin == null && town == null) {
        unknown[place] = (unknown[place] ?? 0) + 1;
        return;
      }
      final lat = pin?.$1 ?? town!.lat, lon = pin?.$2 ?? town!.lon;
      final s = byKey.putIfAbsent('${lat.toStringAsFixed(2)}/${lon.toStringAsFixed(2)}',
          () => Site(town?.name ?? shortPlace(place), project(lat, lon)));
      (s.people[p] ??= []).add(e);
      final mine = of[p] ??= [];
      if (mine.isEmpty || mine.last != s) mine.add(s);
    }

    for (final p in st.tree.persons.values) {
      final life = [
        ...p.events,
        for (final f in p.families) ...f.events,
      ]..sort((a, b) => _rank(a).compareTo(_rank(b)));
      for (final e in life) {
        add(p, e);
      }
    }
    all
      ..addAll(byKey.values)
      ..sort((a, b) => b.people.length.compareTo(a.people.length));
  }

  static double _rank(Event e) =>
      e.date?.ordinal ?? switch (e.tag) { 'BIRT' || 'CHR' || 'BAPM' => 0, 'DEAT' || 'BURI' || 'CREM' => 9999, _ => 5000 };
}

class MapScene extends Scene {
  final AppState state;
  late final Sites sites = Sites(state);
  MapScene(this.state);

  @override
  double get maxSx => 900;
  @override
  double get maxSy => 900;
  @override
  EdgeInsets get margin => const EdgeInsets.fromLTRB(50, 100, 90, 60);

  @override
  late final Rect bounds = () {
    if (sites.all.isEmpty) return Rect.fromPoints(project(51.3, -5), project(42.2, 8.3));
    // Quelques lieux lointains ne doivent pas écraser l'essentiel : on cadre
    // sur la région où se trouvent 92 % des personnes.
    final pts = [for (final s in sites.all) for (var i = 0; i < s.people.length; i++) s.at];
    double q(List<double> v, double f) => (v..sort())[((v.length - 1) * f).round()];
    final xs = pts.map((o) => o.dx).toList(), ys = pts.map((o) => o.dy).toList();
    final r = Rect.fromLTRB(q(xs, .04), q(ys, .04), q(xs, .96), q(ys, .96));
    return Rect.fromCenter(center: r.center, width: max(r.width * 1.25, 2.4), height: max(r.height * 1.25, 2));
  }();

  @override
  void zoom(Camera cam, double f, Offset focal, Size s) {
    final w = cam.toWorld(focal, s);
    cam.sx = cam.sy = (cam.sx * f).clamp(3, 900);
    cam.center += w - cam.toWorld(focal, s);
  }

  @override
  Offset? whereIs(Person p) => sites.of[p]?.first.at;

  static double _radius(int n) => n == 0 ? 3 : 4 + 2.1 * sqrt(n.toDouble());

  static const _pick = 'site:';
  static String _key(Site x) => '$_pick${x.at.dx}/${x.at.dy}';

  /// Les lieux et leurs personnes retenues par le filtre, les plus peuplés
  /// d'abord. Un lieu choisi d'un clic ne change pas la taille des autres.
  List<(Site, List<Person>)> get counted {
    final picked = state.bar?.startsWith(_pick) ?? false;
    final who = picked ? state.matching : state.highlightLabel == null ? null : state.highlight;
    if (_counted == null || !identical(who, _for)) {
      _for = who;
      _counted = [for (final x in sites.all) (x, [for (final p in x.people.keys) if (who == null || who.contains(p)) p])]..sort((a, b) => b.$2.length.compareTo(a.$2.length));
    }
    return _counted!;
  }

  Set<Person>? _for;
  List<(Site, List<Person>)>? _counted;

  (Site, List<Person>)? _site(Offset p, Size s, Camera cam) {
    for (final x in counted.reversed) {
      if (x.$2.isNotEmpty && (cam.toScreen(x.$1.at, s) - p).distance < _radius(x.$2.length) + 4) return x;
    }
    return null;
  }

  @override
  Person? hit(Offset p, Size s, Camera cam) => null;

  @override
  bool tap(Offset p, Size s, Camera cam, AppState state) {
    final x = _site(p, s, cam);
    if (x == null) {
      if (state.bar?.startsWith(_pick) ?? false) {
        state.applyFilter();
        return true;
      }
      if (state.highlightLabel == null || !state.filter.isEmpty) return false;
      state.emphasize(null, const []);
      return true;
    }
    state.select(null);
    state.toggleBar(_key(x.$1), x.$1.name, x.$2);
    return true;
  }

  @override
  void paint(Canvas c, Size s, Camera cam, Moment m) {
    final w = WorldMap.instance;
    if (w != null) {
      c.save();
      c.translate(s.width / 2, s.height / 2);
      c.scale(cam.sx);
      c.translate(-cam.center.dx, -cam.center.dy);
      Paint line(Color k, double px) => Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = px / cam.sx
        ..color = k;
      c.drawPath(w.land, Paint()..color = C.land);
      if (cam.sx > 24) c.drawPath(w.areas, line(C.veil(0.19), .8));
      if (cam.sx > 18) c.drawPath(w.rivers, line(C.cloth.withValues(alpha: 0.67), cam.sx > 120 ? 2.4 : 1.5));
      c.drawPath(w.land, line(C.veil(0.55), 1.3));
      c.restore();
    }
    final sel = m.state.selected;
    final mine = sel == null ? const <Site>[] : sites.of[sel] ?? const <Site>[];

    // Le fil relie les lieux de vie, d'une génération à la suivante.
    final stops = <Offset>[];
    void stop(Site x) {
      if (stops.isEmpty || stops.last != x.at) stops.add(x.at);
    }

    for (final p in m.state.threadPath.isEmpty ? [sel].nonNulls : m.state.threadPath) {
      final life = sites.of[p];
      if (life == null) continue;
      p == sel ? life.forEach(stop) : stop(life.first);
    }
    final parts = <Path>[];
    for (var i = 0; i + 1 < stops.length; i++) {
      final a = cam.toScreen(stops[i], s), b = cam.toScreen(stops[i + 1], s);
      final d = b - a, mid = (a + b) / 2 + Offset(d.dy, -d.dx) * .16;
      parts.add(Path()..moveTo(a.dx, a.dy)..quadraticBezierTo(mid.dx, mid.dy, b.dx, b.dy));
    }
    drawRedThread(c, parts, m.pull, 3.4);

    final labels = Labels(s);
    final picked = m.state.bar?.startsWith(_pick) ?? false ? m.state.bar : null;
    bool isLit((Site, List<Person>) x) => x.$2.isNotEmpty && (picked == null || picked == _key(x.$1));
    // Les lieux vides d'abord, pour rester sous les autres.
    for (final entry in [...counted.where((x) => x.$2.isEmpty), ...counted.where((x) => x.$2.isNotEmpty)]) {
      final (x, who) = entry;
      final o = cam.toScreen(x.at, s);
      if (!(Offset.zero & s).inflate(40).contains(o)) continue;
      final lit = isLit(entry);
      final hot = mine.contains(x);
      final tone = <Color, int>{};
      for (final p in who) {
        final k = m.colorOf(p);
        tone[k] = (tone[k] ?? 0) + (k == C.other ? 1 : 3);
      }
      final color = tone.isEmpty ? C.other : tone.entries.reduce((a, b) => b.value > a.value ? b : a).key;
      final r = _radius(who.length) * (.4 + .6 * m.morph);
      if (who.isEmpty && !hot) {
        c.drawCircle(o, r, Paint()..color = C.other.withValues(alpha: .35));
        continue;
      }
      c.drawCircle(o + const Offset(1.5, 3), r, Paint()..color = C.shade(0.4));
      c.drawCircle(o, r, Paint()..color = (hot ? C.red : color).withValues(alpha: lit ? 1 : .25));
      c.drawCircle(o, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = C.deep.withValues(alpha: 0.6));
      if (r > 8) {
        final hole = Paint()..color = Color.fromRGBO(9, 36, 34, lit ? .8 : .3);
        c.drawCircle(o - Offset(r * .26, 0), r * .13, hole);
        c.drawCircle(o + Offset(r * .26, 0), r * .13, hole);
      }
    }
    for (final e in [...counted.where((e) => mine.contains(e.$1)), ...counted]) {
      final (x, who) = e;
      if (!isLit(e) && !mine.contains(x)) continue;
      labels.draw(c, who.length > 1 ? '${x.name}  ${who.length}' : x.name,
          cam.toScreen(x.at, s) + Offset(_radius(who.length) + 9, 0),
          chip: mine.contains(x) ? C.red : null);
    }
    if (m.state.gazetteer == null) {
      labels.draw(c, tr('Chargement des lieux…', 'Loading places…'), Offset(s.width / 2, s.height / 2), align: TextAlign.center, force: true);
    }
  }
}
