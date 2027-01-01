/// Le film de la carte dans le temps : ce que montre chaque image.
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../i18n.dart';
import '../model/line.dart';
import '../model/travels.dart';
import '../model/tree.dart';
import '../ui/scenes/scene.dart';
import '../ui/scenes/trip_scene.dart';
import '../ui/scenes/world_map.dart';
import '../ui/state.dart';
import '../ui/theme.dart';
import '../ui/trip.dart';
import 'encoder.dart';

enum FilmShape {
  wide(1920, 1080),
  square(1080, 1080);

  final int width, height;
  const FilmShape(this.width, this.height);
}

enum FilmFrame { places, view, france }

/// Un événement à l'écran, en secondes.
class Caption {
  final String title, dates;
  final double from, to;
  final int slot;
  const Caption(this.title, this.dates, this.from, this.to, this.slot);
}

/// Quand passe chaque année, et quels événements ont le temps d'être lus.
class FilmPlan {
  final int first, last, seconds;
  const FilmPlan(this.first, this.last, this.seconds);

  /// Un temps d'arrêt au début, un autre sur la dernière année.
  static const lead = 1.0, tail = 1.5;
  static const fps = 30, least = 2.5, slots = 2;
  int get frames => seconds * fps;
  double get _each => (seconds - lead - tail) / (last - first + 1);

  int yearAt(double t) => (first + ((t - lead) / _each).floor()).clamp(first, last);

  /// L'instant où commence l'année [y].
  double startOf(int y) => y <= first ? 0 : lead + (y - first) * _each;

  /// Place [all] (titre, dates, années, importance) sans qu'aucun ne reste
  /// moins de [least] secondes : faute de place, les moins importants sont omis.
  List<Caption> captions(List<(String, String, int, int, int)> all) {
    final out = <Caption>[], busy = List.generate(slots, (_) => <(double, double)>[]);
    for (final (title, dates, from, to, _) in [...all]..sort((a, b) => a.$5 != b.$5 ? b.$5 - a.$5 : a.$3 - b.$3)) {
      if (to < first || from > last) continue;
      final end = to >= last ? seconds.toDouble() : startOf(to + 1);
      var a = startOf(max(from, first)), b = min(max(end, a + least), a + 5);
      // Tout à la fin, l'événement entre un peu plus tôt pour rester lisible.
      if (b > seconds) (a, b) = (max(0, seconds - least), seconds.toDouble());
      final free = [for (var i = 0; i < slots; i++) if (busy[i].every((x) => b <= x.$1 || a >= x.$2)) i].firstOrNull;
      if (free == null) continue;
      busy[free].add((a, b));
      out.add(Caption(title, dates, a, b, free));
    }
    return out..sort((a, b) => a.from.compareTo(b.from));
  }
}

class Film {
  final AppState st;
  final Trip trip;
  late TripScene scene;
  FilmShape shape = FilmShape.wide;
  FilmFrame frame = FilmFrame.places;
  int seconds = 30;
  String title;
  late int first, last;

  /// La zone montrée à l'écran, pour « la vue actuelle ».
  final Rect? view;

  /// Les personnes peut-être en vie n'entrent jamais dans un film.
  Film(this.st, {this.view, int? span}) : trip = Trip(st, hideLiving: true), title = _named(st) {
    if (span != null) trip.span = span;
    scene = TripScene(trip);
    reset();
  }

  static String _named(AppState st) => st.root.surname.isEmpty ? tr('Mon arbre', 'My tree') : tr('Au fil des ${st.root.surname}', 'The ${st.root.surname} thread');

  /// Suit une seule personne quand elle est donnée.
  Person? get hero => trip.hero;
  void follow(Person? who) {
    trip.hero = who;
    title = who?.name ?? _named(st);
    reset();
  }

  bool get isEmpty => _spots(trip.first, trip.last).isEmpty;

  void reset() {
    first = trip.first;
    last = trip.last;
    final l = trip.hero == null ? null : trip.travels.of[trip.hero!];
    final r = trip.hero == null ? null : trip.travels.range(trip.hero!, trip.span);
    if (l != null && l.isNotEmpty) {
      first = l.first.year;
      last = max(r?.$2 ?? l.last.year, l.last.year);
      if (last == first) last++;
    } else if (trip.only case final keep?) {
      final years = [for (final e in trip.travels.of.entries) if (keep.contains(e.key)) for (final t in e.value) t.year];
      if (years.isNotEmpty) {
        first = years.reduce(min);
        last = max(years.reduce(max), first + 1);
      }
    }
    stale();
  }

  String? get note => trip.hero == null ? _label : ageAt(trip.hero!, trip.year);

  /// Le nom du filtre, sauf s'il désigne quelqu'un peut-être en vie.
  late final String? _label = switch (st.highlightLabel) {
    final String l when !st.tree.persons.values.any((p) => p.maybeLiving && p.name.isNotEmpty && l.contains(p.name)) => l,
    _ => null
  };

  Iterable<Person> get _cast => trip.hero != null ? [trip.hero!] : trip.only ?? trip.travels.of.keys;
  List<Spot> _spots(int a, int b) => [for (final p in _cast) for (final t in trip.travels.of[p] ?? const <Trace>[]) if (t.year >= a && t.year <= b) t.spot];

  // ------------------------------------------------------------------ prêt ?

  FilmPlan get plan => FilmPlan(first, last, seconds);
  List<Caption>? _captions;
  ui.Image? _ground;
  Camera? _cam;
  List<(Color, String, ui.Image?)> _lines = const [];
  /// Ce que la légende des lignées écrit.
  Iterable<String> get lineNames => _lines.map((l) => l.$2);
  final Map<String, ui.Image> _pictures = {};

  /// Un réglage a changé : le cadrage et les textes sont à refaire.
  void stale() {
    _captions = null;
    _cam = null;
    _ground?.dispose();
    _ground = null;
  }

  Size get size => Size(720.0 * shape.width / shape.height, 720);
  double get k => shape.height / 720;
  bool get _wide => shape == FilmShape.wide;

  Camera get cam {
    if (_cam != null) return _cam!;
    final at = _spots(first, last);
    final r = switch (frame) { FilmFrame.view when view != null => view!, FilmFrame.france => TripScene.around(const []), _ => TripScene.around(at) };
    final s = size, m = _wide ? const EdgeInsets.fromLTRB(300, 60, 70, 175) : const EdgeInsets.fromLTRB(70, 180, 70, 260);
    final z = min((s.width - m.horizontal) / r.width, (s.height - m.vertical) / r.height).clamp(3.0, scene.maxSx);
    return _cam = Camera(r.center + Offset((m.right - m.left) / 2 / z, (m.bottom - m.top) / 2 / z), z, z);
  }

  List<Caption> get captions {
    if (_captions != null) return _captions!;
    // Un événement ne compte que s'il touche un lieu où le film montre quelqu'un.
    final seen = <String, (String, String, int, int, int)>{}, was = trip.year;
    for (var y = first; y <= last; y++) {
      final where = [for (final p in _cast) if (trip.travels.at(p, y, trip.span) case final w?) w.spot];
      for (final (e, n) in trip.history.of(y, where)) {
        if (n == 0) continue;
        final old = seen[e.id];
        seen[e.id] = (e.title, e.dates, old?.$3 ?? y, y, max(old?.$5 ?? 0, n));
      }
    }
    trip.setYear(was);
    return _captions = plan.captions(seen.values.toList());
  }

  /// Lit d'avance portraits et images : une vidéo ne peut pas les attendre.
  Future<void> prepare() async {
    scene.scale = 1.25;
    if (st.gazetteer != null) await st.book.load(st.gazetteer!.zones);
    for (final who in _cast) {
      final f = trip.travels.of.containsKey(who) ? st.portrait(who) : null;
      if (f != null && !trip.hasFace(f)) await trip.loadFace(f);
    }
    final shown = <int>{for (final p in _cast) if (trip.travels.of.containsKey(p)) ...[if (st.lineOf[p] case final n?) n]};
    final living = {for (final q in st.tree.persons.values) if (q.maybeLiving) ...[for (final m in q.media) m.file]};
    final lines = <(Color, String, ui.Image?)>[];
    final names = [for (final l in st.lines) lineName(l.head)];
    for (final l in trip.hero != null ? const [] : st.lines) {
      if (!shown.contains(l.index)) continue;
      final sheet = sheetOf(st.tree, l.head), m = sheet?.image;
      // L'image d'une lignée liée à quelqu'un en vie reste hors du film.
      final f = m == null || living.contains(m.file) ? null : st.mediaPath(m);
      if (f != null && !_pictures.containsKey(f)) {
        try {
          _pictures[f] = (await (await ui.instantiateImageCodec(await File(f).readAsBytes(), targetWidth: 120)).getNextFrame()).image;
        } catch (_) {
          // Illisible : la lignée garde sa couleur.
        }
      }
      // Une tête de lignée en vie n'est désignée que par son nom de famille.
      final name = l.head.maybeLiving && l.head.surname.isEmpty ? tr('Une lignée', 'A line') : l.head.maybeLiving ? lineName(l.head) : names.where((n) => n == lineName(l.head)).length > 1 ? l.head.name : sheet?.name ?? lineName(l.head);
      lines.add((C.lines[l.index % C.lines.length], name, _pictures[f]));
    }
    _lines = lines;
    if (_ground == null) {
      final rec = ui.PictureRecorder(), c = Canvas(rec)..scale(k);
      paintCloth(c, size);
      WorldMap.instance?.backdrop.vector(c, size, cam);
      _ground = rec.endRecording().toImageSync(shape.width, shape.height);
    }
  }

  // ------------------------------------------------------------------ dessin

  void _seek(double t, bool still) {
    final plan = this.plan, y = plan.yearAt(t);
    trip.setYear(y);
    final since = t - (y == first ? -1 : plan.startOf(y)) + 1 / FilmPlan.fps;
    trip.progress = still ? 1 : Curves.easeOutCubic.transform((since / .38).clamp(0, 1));
  }

  TextPainter _text(String s, double size, {FontWeight w = FontWeight.w600, Color? color, double width = 400, int lines = 1, double spacing = 0}) => TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontFamily: labelStyle.fontFamily, fontSize: size, height: 1.15, fontWeight: w, color: color ?? C.wool, letterSpacing: spacing, fontFeatures: const [FontFeature.tabularFigures()], shadows: [for (final b in const [3.0, 9.0]) Shadow(color: C.land, blurRadius: b)])),
      textDirection: TextDirection.ltr, maxLines: lines, ellipsis: '…')
    ..layout(maxWidth: width);

  /// Dessine l'instant [t] dans un cadre de [size] ; [still] sans mouvement.
  void paint(Canvas c, double t, {bool still = false}) {
    final s = size, plan = this.plan;
    _seek(t, still);
    final ground = _ground;
    ground == null ? paintCloth(c, s) : c.drawImageRect(ground, Offset.zero & Size(ground.width.toDouble(), ground.height.toDouble()), Offset.zero & s, Paint()..filterQuality = FilterQuality.medium);
    scene.grounded = ground != null;
    c.save();
    c.clipRect(Offset.zero & s);
    scene.paint(c, s, cam, Moment(st, export: true));
    c.restore();

    const x = 30.0;
    final head = _text(title, 23, w: FontWeight.w700, width: s.width - 60)..paint(c, const Offset(x, 24));
    var y = 24 + head.height;
    final note = this.note;
    if (note != null && note.isNotEmpty) {
      final n = _text(note, 15, width: _wide ? 300 : s.width - 60)..paint(c, Offset(x, y + 2));
      y += n.height + 2;
    }
    final year = _text('${trip.year}', _wide ? 104 : 84, w: FontWeight.w800, spacing: -3)..paint(c, Offset(x - 3, y));
    y += year.height + 4;
    final wide = _wide ? 260.0 : s.width - x * 2 - year.width - 24;
    var side = _wide ? Offset(x, y) : Offset(x + year.width + 24, 24 + head.height + 14);
    final now = [for (final e in captions) if (t >= e.from && t < e.to) e]..sort((a, b) => a.slot - b.slot);
    for (final e in now) {
      final a = _text(e.title, 17, width: wide, lines: 2), b = _text(e.dates, 14, w: FontWeight.w400, width: wide);
      final seen = still ? 1.0 : (min(t - e.from, e.to - t) / .25).clamp(0.0, 1.0);
      c.saveLayer((side - const Offset(12, 12)) & Size(wide + 24, 90), Paint()..color = Color.fromRGBO(0, 0, 0, max(seen, .01)));
      a.paint(c, side);
      b.paint(c, side + Offset(0, a.height));
      c.restore();
      side += Offset(0, a.height + b.height + 9);
    }
    _legend(c, s, x);
    _progress(c, s, x, t / plan.seconds);
  }

  void _legend(Canvas c, Size s, double x) {
    final y = s.height - 84, marks = [(Sure.proven, tr('prouvé', 'proven')), (Sure.probable, tr('probable', 'probable')), (Sure.unknown, tr('lieu inconnu', 'place unknown'))];
    final names = [for (final (_, name) in marks) _text(name, 14)];
    final spots = _rows(s, x, names.fold(x + 14, (n, t) => n + t.width + 38));
    final top = y - 14 + (spots.isEmpty ? 0 : min(0, spots.first.$1.dy));
    c.drawRect(Rect.fromLTRB(0, top, s.width, s.height), Paint()..color = C.cloth.withValues(alpha: .9));
    var left = x;
    for (final (i, (sure, _)) in marks.indexed) {
      scene.mark(c, trip.travels.of.keys.where((p) => p.isFemale).firstOrNull ?? _cast.first, Offset(left + 7, y + 10), 7, sure, trip.hero == null ? C.wool : C.red);
      final n = names[i]..paint(c, Offset(left + 20, y + 1));
      left += n.width + 38;
    }
    for (final (at, color, name, img) in spots) {
      final o = at + Offset(0, y);
      if (img != null) {
        final side = min(img.width, img.height).toDouble(), r = Rect.fromLTWH(o.dx, o.dy - 3, 26, 26);
        c.drawImageRect(img, Rect.fromLTWH((img.width - side) / 2, (img.height - side) * .2, side, side), r, Paint()..filterQuality = FilterQuality.medium);
        c.drawRect(r.deflate(1), Paint()..style = PaintingStyle.stroke..strokeWidth = 2.4..color = color);
      } else {
        c.drawCircle(o + const Offset(7, 10), 6, Paint()..color = color);
      }
      name.paint(c, o + Offset(img == null ? 20 : 32, 1));
    }
  }

  /// Toutes les lignées, à la suite de [left] si elles tiennent, sinon en
  /// rangées au-dessus ; les hauteurs sont relatives à la dernière rangée.
  List<(Offset, Color, TextPainter, ui.Image?)> _rows(Size s, double x, double left) {
    final items = [for (final (color, name, img) in _lines) (color, _text(name, 14, w: FontWeight.w400, width: 190), img)];
    double wide((Color, TextPainter, ui.Image?) i) => i.$2.width + (i.$3 == null ? 20 : 32) + 22;
    final beside = items.fold(left, (n, i) => n + wide(i)) <= s.width - x + 22;
    final out = <(Offset, Color, TextPainter, ui.Image?)>[];
    var at = Offset(beside ? left : x, 0);
    for (final i in items) {
      if (at.dx > x && at.dx + wide(i) > s.width - x + 22) at = Offset(x, at.dy + 32);
      out.add((at, i.$1, i.$2, i.$3));
      at += Offset(wide(i), 0);
    }
    return beside ? out : [for (final (o, a, b, c) in out) (o - Offset(0, at.dy + 32), a, b, c)];
  }

  void _progress(Canvas c, Size s, double x, double f) {
    final y = s.height - 42, w = s.width - x * 2, plan = this.plan;
    final bar = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, 5), const Radius.circular(3));
    c.drawRRect(bar, Paint()..color = C.veil(.25));
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w * f.clamp(0, 1), 5), const Radius.circular(3)), Paint()..color = C.red);
    final span = last - first, step = [1, 2, 5, 10, 20, 25, 50, 100].firstWhere((n) => span / n <= (_wide ? 9 : 6), orElse: () => 200);
    for (var n = (first / step).ceil() * step; n <= last; n += step) {
      final t = _text('$n', 13), at = x + w * plan.startOf(n) / plan.seconds;
      t.paint(c, Offset((at - t.width / 2).clamp(x, x + w - t.width), y + 10));
    }
  }

  ui.Image image(double t) {
    final rec = ui.PictureRecorder(), c = Canvas(rec)..scale(k);
    paint(c, t);
    final pic = rec.endRecording();
    final img = pic.toImageSync(shape.width, shape.height);
    pic.dispose();
    return img;
  }

  /// Écrit le film dans [path]. Un fichier existant n'est remplacé qu'à la fin.
  /// Rend faux si [cancelled] l'a interrompu.
  Future<bool> write(String path, {VideoEncoder? encoder, required bool Function() cancelled, void Function(double done, ui.Image? shown)? onProgress}) async {
    await prepare();
    final out = encoder ?? VideoEncoder.forSystem(), dir = await Directory.systemTemp.createTemp('filiation-video');
    final part = p.join(dir.path, 'film.mp4');
    var open = false;
    try {
      scene.forget();
      await out.start(part, shape.width, shape.height, FilmPlan.fps);
      open = true;
      for (var n = 0; n < plan.frames; n++) {
        if (cancelled()) return false;
        final img = image(n / FilmPlan.fps);
        final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (data == null) {
          img.dispose();
          throw VideoFailure(tr('Une image n’a pas pu être dessinée.', 'A frame could not be drawn.'));
        }
        await out.add(Uint8List.sublistView(data));
        // L'aperçu change deux fois par seconde de film ; il rend l'image ensuite.
        if (n % 15 == 0 && onProgress != null) {
          onProgress(n / plan.frames, img);
        } else {
          img.dispose();
        }
      }
      if (cancelled()) return false;
      await out.finish();
      open = false;
      await File(part).copy(path);
      return true;
    } finally {
      if (open) {
        try {
          await out.cancel();
        } catch (_) {
          // L'erreur d'origine compte davantage.
        }
      }
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // Le système videra son dossier temporaire.
      }
    }
  }

  void dispose() {
    _ground?.dispose();
    for (final i in _pictures.values) {
      i.dispose();
    }
    trip.dispose();
  }
}
