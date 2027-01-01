import 'dart:io';
import 'dart:ui' as ui;

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/travels.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/ui/person_card.dart';
import 'package:filiation/ui/scenes/scene.dart';
import 'package:filiation/ui/scenes/trip_scene.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/trip.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' as screens;

/// Un visage dessiné, pour ne montrer personne de réel.
Future<String> face(Directory d, int n) async {
  final rec = ui.PictureRecorder(), c = Canvas(rec);
  final hue = HSLColor.fromAHSL(1, n * 47 % 360, .3, .6).toColor();
  c.drawRect(const Rect.fromLTWH(0, 0, 240, 300), Paint()..color = hue);
  c.drawOval(const Rect.fromLTWH(20, 210, 200, 180), Paint()..color = HSLColor.fromAHSL(1, n * 91 % 360, .25, .25).toColor());
  c.drawOval(const Rect.fromLTWH(70, 50, 100, 140), Paint()..color = const Color(0xFFE3BFA0));
  c.drawArc(const Rect.fromLTWH(62, 36, 116, 110), 3.1, 3.2, true, Paint()..color = HSLColor.fromAHSL(1, 25, .4, .15 + n % 4 * .1).toColor());
  for (final x in [100.0, 140.0]) {
    c.drawCircle(Offset(x, 118), 5, Paint()..color = const Color(0xFF222222));
  }
  final img = await rec.endRecording().toImage(240, 300);
  final f = File('${d.path}/visage $n.png')..writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
  return f.path;
}

Trip tripOf(WidgetTester t) => t.state<WorkspaceState>(find.byType(Workspace)).trip;
TripScene sceneOf(WidgetTester t) => t.state<SceneViewState>(find.byType(SceneView)).scene as TripScene;

void main() {
  setUp(() => isFrench = true);
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('filiation'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('un acte n’est jamais pris pour un portrait', () {
    FamilyTree tree(String who, [String more = '']) => FamilyTree(parseGedcom('0 HEAD\n1 GEDC\n2 VERS 5.5.1\n0 @I@ INDI\n1 NAME Anne /Roux/\n$who$more\n0 TRLR\n'));
    List<String> of(FamilyTree t) => [for (final m in t.portraits(t.persons['I']!)) m.file];
    expect(of(tree('1 OBJE\n2 FILE anne.jpg')), ['anne.jpg']);
    expect(of(tree('1 OBJE\n2 FILE 1850/Acte de naissance.jpg\n1 OBJE\n2 FILE anne.jpg')), ['anne.jpg']);
    expect(of(tree('1 OBJE\n2 FILE x1.jpg\n2 TITL Recensement 1851')), isEmpty);
    expect(of(tree('1 OBJE\n2 FILE pacte.jpg')), ['pacte.jpg']);
    expect(of(tree('1 OBJE @M@\n1 BIRT\n2 SOUR @S@\n3 OBJE @M@', '\n0 @M@ OBJE\n1 FILE p12.jpg\n0 @S@ SOUR\n1 TITL R')), isEmpty, reason: 'cité comme preuve');
    expect(of(tree('1 OBJE @M@\n2 _PORTRAIT Y\n1 BIRT\n2 SOUR @S@\n3 OBJE @M@', '\n0 @M@ OBJE\n1 FILE p12.jpg\n0 @S@ SOUR\n1 TITL R')), ['p12.jpg'], reason: 'le choix de l’utilisateur l’emporte');
    expect(of(tree('1 OBJE\n2 FILE anne.jpg\n2 _PORTRAIT N')), isEmpty);
  });

  testWidgets('lecture, curseur et fiche', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    await t.tap(find.text('Époques'));
    await screens.settle(t);
    final trip = tripOf(t), from = trip.year;
    await t.tap(find.text('Lecture'));
    await t.pump();
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 420));
    }
    expect(trip.year, from + 5);
    expect(find.text('${from + 5}'), findsOneWidget);
    await t.tap(find.text('Pause'));
    await t.pump(const Duration(seconds: 2));
    expect(trip.year, from + 5);

    // Un clic sur un point ouvre la fiche.
    final v = t.state<SceneViewState>(find.byType(SceneView)), scene = sceneOf(t);
    final d = scene.dots.first;
    await t.tapAt(t.getTopLeft(find.byType(SceneView)) + v.cam.toScreen(Offset.zero, v.size) + d.at);
    await screens.settle(t);
    expect(st.selected, d.p);
    expect(find.text('Son parcours'), findsOneWidget);

    // Une fiche ouverte hors de sa vie mène à sa première trace.
    final late = trip.travels.of.keys.firstWhere((p) => (p.birthYear ?? 0) > trip.year + 30);
    st.select(late);
    await screens.settle(t);
    expect(trip.year, trip.travels.of[late]!.first.year);

    // Quitter la vue arrête la lecture.
    trip.play();
    st.show(ViewKind.map);
    await screens.settle(t);
    expect(trip.playing, isFalse);
  });

  testWidgets('filtre commun et ancêtres directs', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    st.show(ViewKind.trip);
    await screens.settle(t);
    final trip = tripOf(t);
    trip.setYear(1950);
    final all = trip.now.length;
    await t.tap(find.text('Ancêtres directs'));
    await screens.settle(t);
    expect(trip.now.length, inExclusiveRange(0, all));
    expect(trip.now.every((x) => st.kinship.rootAncestors.containsKey(x.$1)), isTrue);
    await t.tap(find.text('Tout l’arbre'));
    await screens.settle(t);
    expect(trip.now.length, all);
  });

  for (final look in ['lin', 'nuit']) {
    testWidgets('portraits sur la carte, $look', (t) async {
      final st = await screens.start(t, const Size(1440, 900));
      st.setLook(st.lookFor(dark: look == 'nuit'));
      st.show(ViewKind.trip);
      await screens.settle(t);
      final trip = tripOf(t);
      final place = (<Spot, List<Person>>{
        for (final (_, w) in trip.now) w.spot: [for (final (q, x) in trip.now) if (x.spot == w.spot) q]
      }.entries.toList()
            ..sort((a, b) => a.value.length - b.value.length))
          .lastWhere((e) => e.value.length <= 16);
      late final List<String> files;
      await t.runAsync(() async {
        files = [for (var i = 0; i < 9; i++) await face(dir, i)];
        st.edit('portraits', (e) {
          for (final (i, f) in files.indexed) {
            e.rec(place.value[i].id).add('OBJE').add('FILE', f);
          }
        });
      });
      await screens.settle(t);
      t.state<SceneViewState>(find.byType(SceneView)).goTo(Rect.fromCenter(center: TripScene.world(place.key), width: 5, height: 4));
      await t.runAsync(() => Future.wait(files.map(trip.loadFace)));
      await screens.settle(t);
      expect(sceneOf(t).dots.where((d) => d.face != null).length, 9);
      st.select(st.tree.persons[place.value.first.id]);
      await screens.settle(t);
      await screens.shoot(t, 'epoques-portraits-$look');
      // L'image écartée laisse un simple point.
      final p = st.selected!;
      await t.tap(find.descendant(of: find.byType(PersonCard), matching: find.byType(Image)).first);
      await screens.settle(t);
      await t.tap(find.text('Ce n’est pas un portrait'));
      await screens.settle(t);
      expect(st.portrait(st.tree.persons[p.id]!), isNull);
    });
  }
}
