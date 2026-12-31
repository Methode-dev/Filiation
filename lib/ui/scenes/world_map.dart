/// Le fond de carte : contours allégés selon l'échelle, limités à la fenêtre.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'scene.dart';

double _mercY(double lat) => -log(tan(pi / 4 + lat.clamp(-84, 84) * pi / 360)) * 180 / pi;
Offset project(double lat, double lon) => Offset(lon, _mercY(lat));

/// Un contour : ses points x, y à la suite, et le rectangle qui le contient.
class Outline {
  final Float32List points;
  final double left, top, right, bottom;
  const Outline._(this.points, this.left, this.top, this.right, this.bottom);
  factory Outline(Float32List v) {
    var l = double.infinity, t = double.infinity, r = -double.infinity, b = -double.infinity;
    for (var i = 0; i < v.length; i += 2) {
      l = min(l, v[i]);
      r = max(r, v[i]);
      t = min(t, v[i + 1]);
      b = max(b, v[i + 1]);
    }
    return Outline._(v, l, t, r, b);
  }
  bool touches(Rect w) => left <= w.right && right >= w.left && top <= w.bottom && bottom >= w.top;
}

/// Retire les points qui s'écartent de moins de [tolerance] du trait
/// (Douglas-Peucker). Les deux bouts restent en place.
Float32List simplify(Float32List v, double tolerance) {
  final n = v.length ~/ 2;
  if (n < 3) return v;
  final keep = Uint8List(n)
    ..[0] = 1
    ..[n - 1] = 1;
  final todo = [0, n - 1];
  while (todo.isNotEmpty) {
    final b = todo.removeLast(), a = todo.removeLast();
    final ax = v[2 * a], ay = v[2 * a + 1], dx = v[2 * b] - ax, dy = v[2 * b + 1] - ay;
    final len = dx * dx + dy * dy;
    var far = tolerance * tolerance, at = -1;
    for (var i = a + 1; i < b; i++) {
      final px = v[2 * i] - ax, py = v[2 * i + 1] - ay;
      final t = len == 0 ? 0.0 : ((px * dx + py * dy) / len).clamp(0.0, 1.0);
      final ex = px - t * dx, ey = py - t * dy, d = ex * ex + ey * ey;
      if (d > far) {
        far = d;
        at = i;
      }
    }
    if (at < 0) continue;
    keep[at] = 1;
    todo.addAll([a, at, at, b]);
  }
  final out = <double>[
    for (var i = 0; i < n; i++)
      if (keep[i] == 1) ...[v[2 * i], v[2 * i + 1]]
  ];
  return Float32List.fromList(out);
}

/// Une couche du fond, en plusieurs finesses.
class Layer {
  /// Échelle (pixels par degré) jusqu'à laquelle chaque finesse convient.
  static const scales = [8.0, 16.0, 32.0, double.infinity];

  final List<List<Outline>> levels;
  final bool closed;
  Layer._(this.levels, this.closed);

  factory Layer(List<Float32List> lines, {required bool closed}) => Layer._([
        for (final sx in scales)
          [
            for (final l in lines)
              if (sx.isInfinite) Outline(l) else ...[Outline(simplify(l, .5 / sx))].where((o) => max(o.right - o.left, o.bottom - o.top) * sx > .5)
          ]
      ], closed);

  /// Nombre de points du dernier tracé, pour les essais.
  int points = 0;

  /// Le tracé à l'échelle [sx], limité aux contours qui touchent [view].
  Path around(Rect view, double sx) {
    final p = Path();
    points = 0;
    for (final o in levels[scales.indexWhere((s) => sx <= s)]) {
      if (!o.touches(view)) continue;
      final v = o.points;
      points += v.length ~/ 2;
      p.moveTo(v[0], v[1]);
      for (var i = 2; i < v.length; i += 2) {
        p.lineTo(v[i], v[i + 1]);
      }
      if (closed) p.close();
    }
    return p;
  }
}

class WorldMap {
  final Layer land, areas, rivers;

  /// Partagée d'un dessin à l'autre : un simple changement de fiche la garde.
  late final backdrop = Backdrop(this);
  WorldMap._(this.land, this.areas, this.rivers);
  static WorldMap? instance;

  static Future<WorldMap> load() async {
    if (instance != null) return instance!;
    final gz = (await rootBundle.load('assets/geo/monde.json.gz')).buffer.asUint8List();
    final w = await Isolate.run(() => _prepare(gz));
    return instance = w;
  }

  static WorldMap _prepare(Uint8List gz) {
    final data = jsonDecode(utf8.decode(gzip.decode(gz))) as Map<String, dynamic>;
    List<Float32List> lines(String key) => [
          for (final l in (data[key] as List).cast<List>())
            Float32List.fromList([
              for (var i = 0; i + 1 < l.length; i += 2) ...[(l[i] as num) / 1000, _mercY((l[i + 1] as num) / 1000)]
            ])
        ];
    return WorldMap._(Layer(lines('pays'), closed: true), Layer(lines('deps'), closed: true), Layer(lines('fleuves'), closed: false));
  }
}

/// L'image du fond de carte. Remplir et tracer des milliers de points prend
/// des dizaines de millisecondes : on ne le fait qu'en sortant de la zone déjà
/// dessinée ou en changeant d'échelle, et l'image sert entre-temps.
class Backdrop extends ChangeNotifier {
  final WorldMap map;
  Backdrop(this.map);

  ui.Image? _image;
  Rect _covers = Rect.zero; // en degrés
  double _sx = 0, _ratio = 0;
  Object? _look;
  Timer? _sharpen;

  /// Nombre d'images refaites, pour les essais.
  int drawn = 0;

  void paint(Canvas c, Size s, Camera cam) {
    final ratio = WidgetsBinding.instance.platformDispatcher.implicitView?.devicePixelRatio ?? 1;
    final view = _view(cam, s);
    final k = cam.sx / _sx;
    final usable = _image != null && identical(_look, C.look) && _ratio == ratio && k > .75 && k < 1.35 && _covers.contains(view.topLeft) && _covers.contains(view.bottomRight);
    if (!usable) {
      _render(s, cam, ratio);
    } else if (_sx != cam.sx) {
      // Pendant un zoom, l'image est étirée ; elle redevient nette à l'arrêt.
      _sharpen?.cancel();
      _sharpen = Timer(const Duration(milliseconds: 120), () {
        _sx = 0;
        notifyListeners();
      });
    }
    final image = _image!;
    var at = cam.toScreen(_covers.topLeft, s);
    final exact = _sx == cam.sx;
    // Calée sur les pixels de l'écran, l'image garde des traits nets.
    if (exact) at = Offset((at.dx * ratio).round() / ratio, (at.dy * ratio).round() / ratio);
    final scale = cam.sx / _sx / _ratio;
    c.drawImageRect(image, Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()), at & Size(image.width * scale, image.height * scale),
        Paint()..filterQuality = exact ? FilterQuality.none : FilterQuality.low);
  }

  void _render(Size s, Camera cam, double ratio) {
    _sharpen?.cancel();
    const spare = 1.4; // marge autour de la fenêtre, pour les déplacements
    final w = (s.width * spare * ratio).ceil(), h = (s.height * spare * ratio).ceil();
    final area = Size(w / ratio, h / ratio);
    final rec = ui.PictureRecorder();
    vector(Canvas(rec)..scale(ratio), area, cam);
    final pic = rec.endRecording();
    _image?.dispose();
    _image = pic.toImageSync(w, h);
    pic.dispose();
    _covers = _view(cam, area);
    _sx = cam.sx;
    _ratio = ratio;
    _look = C.look;
    drawn++;
  }

  static Rect _view(Camera cam, Size s) => Rect.fromPoints(cam.toWorld(Offset.zero, s), cam.toWorld(s.bottomRight(Offset.zero), s));

  /// Le fond tracé directement, pour les images exportées.
  void vector(Canvas c, Size s, Camera cam) {
    c.save();
    c.translate(s.width / 2, s.height / 2);
    c.scale(cam.sx);
    c.translate(-cam.center.dx, -cam.center.dy);
    Paint line(Color k, double px) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = px / cam.sx
      ..color = k;
    final view = _view(cam, s);
    final land = map.land.around(view, cam.sx);
    c.drawPath(land, Paint()..color = C.land);
    if (cam.sx > 24) c.drawPath(map.areas.around(view, cam.sx), line(C.veil(0.19), .8));
    if (cam.sx > 18) c.drawPath(map.rivers.around(view, cam.sx), line(C.cloth.withValues(alpha: 0.67), cam.sx > 120 ? 2.4 : 1.5));
    c.drawPath(land, line(C.veil(0.55), 1.3));
    c.restore();
  }
}
