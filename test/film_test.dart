import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:filiation/i18n.dart';
import 'package:filiation/ui/film_dialog.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/video/encoder.dart';
import 'package:filiation/video/film.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' as screens;

/// Garde le compte des images sans rien encoder.
class Counter implements VideoEncoder {
  int n = 0, bytes = 0, width = 0, height = 0;
  bool finished = false, cancelled = false;
  final int? breaksAt;
  String path = '';
  Counter([this.breaksAt]);
  @override
  Future<void> start(String p, int w, int h, int fps) async {
    path = p;
    width = w;
    height = h;
  }
  @override
  Future<void> add(Uint8List rgba) async {
    if (n == breaksAt) throw const VideoFailure('disque plein');
    n++;
    bytes = rgba.length;
  }

  @override
  Future<void> finish() async {
    finished = true;
    File(path).writeAsStringSync('film');
  }

  @override
  Future<void> cancel() async => cancelled = true;
}

Future<void> snap(WidgetTester t, Film f, double at, String name) async {
  final dir = Platform.environment['SHOTS'];
  await t.runAsync(() async {
    final img = f.image(at), data = await img.toByteData(format: ui.ImageByteFormat.png);
    if (dir != null) File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    img.dispose();
  });
}

void main() {
  setUp(() => isFrench = true);
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('filiation'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('les années avancent jusqu’à la dernière', () {
    const p = FilmPlan(1700, 1899, 30);
    expect((p.yearAt(0), p.yearAt(30), p.frames), (1700, 1899, 900));
    for (final y in [1700, 1750, 1899]) {
      expect(p.yearAt(p.startOf(y) + .001), y);
    }
    var last = 0;
    for (var n = 0; n < p.frames; n++) {
      expect(p.yearAt(n / FilmPlan.fps), greaterThanOrEqualTo(last));
      last = p.yearAt(n / FilmPlan.fps);
    }
  });

  test('un événement reste au moins 2,5 secondes, sans chevauchement', () {
    for (final s in [15, 30, 60, 120]) {
      final p = FilmPlan(1700, 1950, s);
      final l = p.captions([for (var y = 1690; y < 1960; y += 3) ('e$y', '$y', y, y + y % 7, y % 11)]);
      expect(l, isNotEmpty);
      for (final c in l) {
        expect(c.to - c.from, greaterThanOrEqualTo(2.5 - 1e-9));
        expect(c.from >= 0 && c.to <= s, isTrue);
        expect(l.where((o) => o != c && o.slot == c.slot && o.from < c.to && c.from < o.to), isEmpty);
      }
    }
    final p = const FilmPlan(1900, 1950, 15).captions([('petit', '', 1920, 1920, 1), ('moyen', '', 1920, 1920, 5), ('grand', '', 1920, 1920, 9)]);
    expect({for (final c in p) c.title}, {'grand', 'moyen'}, reason: 'faute de place, le moins important est omis');
  });

  testWidgets('aucune personne peut-être en vie, et une image par format', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    final living = st.tree.persons.values.where((p) => p.maybeLiving).toList();
    expect(living, isNotEmpty);
    final f = Film(st);
    await t.runAsync(f.prepare);
    expect(f.captions, isNotEmpty, reason: 'l’histoire est lue avant le film');
    for (final p in living) {
      expect(f.trip.travels.of.containsKey(p), isFalse);
    }
    // La fiche ouverte à l'écran n'entre pas dans le film.
    st.select(living.first);
    await snap(t, f, 12, 'film-paysage');
    expect(f.trip.now.any((x) => x.$1.maybeLiving), isFalse);
    f.shape = FilmShape.square;
    f.stale();
    await t.runAsync(f.prepare);
    await snap(t, f, 12, 'film-carre');
    // Un filtre qui porte le nom d'une personne en vie ne s'écrit pas.
    st.emphasize('Branche de ${living.first.name}', {...st.tree.persons.values});
    final g = Film(st);
    expect(g.note, isNull);
    g.dispose();
    f.dispose();
    st.clearFilter();
  });

  testWidgets('le parcours d’une personne, la nuit', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    st.setLook(st.lookFor(dark: true));
    final f = Film(st);
    final who = f.trip.travels.of.entries.reduce((a, b) => {for (final x in a.value) x.spot}.length >= {for (final x in b.value) x.spot}.length ? a : b).key;
    f.follow(who);
    expect((f.title, f.first), (who.name, f.trip.travels.of[who]!.first.year));
    await t.runAsync(f.prepare);
    await snap(t, f, 27, 'film-personne');
    expect({for (final (p, _) in f.trip.now) p}.difference({who}), isEmpty);
    f.dispose();
  });

  testWidgets('écriture, annulation et panne', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    final f = Film(st)..seconds = 1..shape = FilmShape.square;
    final out = '${dir.path}/film.mp4';
    await t.runAsync(() async {
      final e = Counter();
      expect(await f.write(out, encoder: e, cancelled: () => false), isTrue);
      expect((e.n, e.bytes, e.width, e.finished), (30, 1080 * 1080 * 4, 1080, true));
      expect(File(out).readAsStringSync(), 'film');
      File(out).writeAsStringSync('ancien');
      final c = Counter();
      expect(await f.write(out, encoder: c, cancelled: () => c.n == 5), isFalse);
      expect((c.n, c.cancelled, c.finished), (5, true, false));
      final b = Counter(3);
      await expectLater(f.write(out, encoder: b, cancelled: () => false), throwsA(isA<VideoFailure>()));
      expect(b.cancelled, isTrue);
      expect(File(out).readAsStringSync(), 'ancien', reason: 'un fichier existant survit');
      expect(File(e.path).parent.existsSync(), isFalse, reason: 'rien ne traîne');
    });
    f.dispose();
  });

  testWidgets('un vrai MP4 avec ffmpeg', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    final f = Film(st)..seconds = 5;
    final out = '${Platform.environment['SHOTS'] ?? dir.path}/film.mp4';
    await t.runAsync(() async {
      final sw = Stopwatch()..start();
      expect(await f.write(out, encoder: FfmpegEncoder(), cancelled: () => false), isTrue);
      // ignore: avoid_print
      print('150 images en ${sw.elapsedMilliseconds} ms');
      expect(File(out).readAsBytesSync().sublist(4, 8), 'ftyp'.codeUnits);
      await expectLater(f.write(out, encoder: FfmpegEncoder('ffmpeg-absent'), cancelled: () => false), throwsA(predicate((e) => '$e'.contains('logithèque'))));
    });
    f.dispose();
  }, skip: !['/usr/local/bin/ffmpeg', '/opt/homebrew/bin/ffmpeg', '/usr/bin/ffmpeg'].any((p) => File(p).existsSync()));

  testWidgets('la fenêtre d’export', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    st.show(ViewKind.trip);
    await screens.settle(t);
    await t.tap(find.text('Vidéo'));
    await screens.settle(t);
    expect(find.text('Créer la vidéo'), findsOneWidget);
    await screens.shoot(t, 'film-fenetre');
    final v = t.state<FilmViewState>(find.byType(FilmView));
    await t.enterText(find.byKey(const Key('film-de')), '1900');
    await t.enterText(find.byKey(const Key('film-a')), '1850');
    await screens.settle(t);
    expect(find.text('Créer la vidéo'), findsNothing);
    await t.enterText(find.byKey(const Key('film-a')), '1910');
    await screens.settle(t);
    expect((v.film.first, v.film.last), (1900, 1910));
    await t.tap(find.text('Carré'));
    await t.tap(find.text('15 s'));
    await screens.settle(t);
    expect((v.film.shape, v.film.seconds), (FilmShape.square, 15));
    await t.tap(find.text('Fermer'));
    await screens.settle(t);
    expect(find.byType(FilmView), findsNothing);
  });
}
