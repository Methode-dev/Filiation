import 'dart:io';
import 'dart:ui' as ui;

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/line.dart';
import 'package:filiation/model/travels.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/ui/context_view.dart';
import 'package:filiation/ui/line_view.dart';
import 'package:filiation/ui/person_card.dart';
import 'package:filiation/ui/scenes/scene.dart';
import 'package:filiation/ui/scenes/trip_scene.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/trip.dart';
import 'package:filiation/ui/trip_view.dart';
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

  testWidgets('fiche de lignée : saisie, image, accès', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    final ged = File('${dir.path}/arbre.ged')..writeAsBytesSync(File('assets/exemple.ged').readAsBytesSync());
    await t.runAsync(() => st.open(ged.path));
    await screens.settle(t);
    final head = st.lines.first.head;
    await t.tap(find.byTooltip('Fiche de la lignée : image et histoire').first);
    await screens.settle(t);
    await screens.shoot(t, 'lignee-vide');
    await t.tap(find.text('Remplir la fiche'));
    await screens.settle(t);
    await t.enterText(find.widgetWithText(TextField, 'Origine'), 'Un moulin près de Cluny');
    await t.enterText(find.widgetWithText(TextField, 'Histoire de la lignée'), 'Meuniers de père en fils jusqu’à la crue de 1856.\nLe moulin existe encore.');
    await screens.shoot(t, 'lignee-saisie');
    await t.tap(find.text('Enregistrer').last);
    await screens.settle(t);
    final s = st.tree.lineSheets.single;
    expect((s.head!.id, s[LineField.origin]), (head.id, 'Un moulin près de Cluny'));
    await t.runAsync(() async {
      await addLineImages(st, s.head, s.id, [await face(dir, 3), await face(dir, 5)]);
    });
    await screens.settle(t);
    await screens.settle(t);
    expect(st.tree.lineSheets.single.media.length, 2);
    await screens.shoot(t, 'lignee');
    // La seconde image devient la principale.
    final second = st.tree.lineSheets.single.media.last.file;
    await t.tap(find.byType(MediaThumb).first);
    await screens.settle(t);
    await t.tap(find.text('Prendre comme image principale'));
    await screens.settle(t);
    expect(st.tree.lineSheets.single.image!.file, second);
    await t.tap(find.text('Fermer').last);
    await screens.settle(t);
    await screens.shoot(t, 'lignees-panneau');
    st.select(st.tree.persons[head.id]);
    await screens.settle(t);
    await screens.shoot(t, 'lignee-carte');
    expect(find.text(st.tree.lineSheets.single.name), findsOneWidget);
    await screens.settle(t);
    await screens.settle(t);
    expect(ged.readAsStringSync(), contains('_LINE'));
  });

  testWidgets('contexte historique : année, vie, liste et import', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    st.show(ViewKind.trip);
    await screens.settle(t);
    final trip = tripOf(t);
    for (var i = 0; i < 20 && !st.book.loaded; i++) {
      await screens.settle(t);
    }
    trip.setYear(1815);
    await screens.settle(t);
    expect(find.text('Waterloo'), findsWidgets);
    await t.dragUntilVisible(find.byTooltip('Modifier le contexte historique'), find.byType(TripPanel), const Offset(0, -200));
    await screens.settle(t);
    await screens.shoot(t, 'contexte-annee');
    final n = st.book.eras.length;
    await t.tap(find.byTooltip('Modifier le contexte historique'));
    await screens.settle(t);
    await screens.shoot(t, 'contexte-liste');
    await t.tap(find.text('Ajouter'));
    await screens.settle(t);
    await t.enterText(find.widgetWithText(TextField, 'Titre'), 'Crue du Grison');
    await t.enterText(find.widgetWithText(TextField, 'Première année'), '1815');
    await t.enterText(find.widgetWithText(TextField, 'Lieux, séparés par des virgules'), '71:Cluny, 999');
    await screens.settle(t);
    expect(find.text('Lieu inconnu : 999'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Lieux, séparés par des virgules'), '71:Cluny');
    await screens.settle(t);
    await screens.shoot(t, 'contexte-saisie');
    await t.tap(find.text('Enregistrer').last);
    await screens.settle(t);
    expect(st.book.eras.length, n + 1);
    expect(trip.events.firstWhere((x) => x.$1.title == 'Crue du Grison').$2, greaterThan(0));
    final editor = t.state<ContextEditorState>(find.byType(ContextEditor));
    final f = File('${dir.path}/c.json')..writeAsStringSync('{"format":"filiation-contexte","version":1,"entrees":[{"titre":"Sans date","lieux":["59"]}]}');
    await t.runAsync(() => editor.read(f));
    await screens.settle(t);
    expect(find.text('Le fichier n’a pas été importé, et votre liste n’a pas changé.'), findsOneWidget);
    await screens.shoot(t, 'contexte-refus');
    f.writeAsStringSync('{"format":"filiation-contexte","version":1,"entrees":[{"id":"z","titre":"Ajout","debut":1815,"lieux":["59"]}]}');
    await t.runAsync(() => editor.read(f));
    await screens.settle(t);
    await t.tap(find.text('Fusionner'));
    await screens.settle(t);
    expect(st.book.eras.length, n + 2);
    await t.tap(find.text('Annuler'));
    await t.pump();
    await t.tap(find.text('Annuler'));
    await screens.settle(t);
    expect((st.book.eras.length, st.book.isOriginal), (n, true));
    await t.tap(find.text('Fermer').last);
    await screens.settle(t);
    final p = trip.travels.of.keys.firstWhere((p) => p.birthYear != null && p.birthYear! < 1790 && (p.deathYear ?? 0) > 1830);
    st.select(p);
    await screens.settle(t);
    await t.dragUntilVisible(find.text('L’histoire de son vivant'), find.byType(PersonCard), const Offset(0, -300));
    await screens.settle(t);
    await screens.shoot(t, 'contexte-vie');
  });

  for (final look in ['lin', 'nuit']) {
    testWidgets('croisements entre branches, $look', (t) async {
      final st = await screens.start(t, const Size(1440, 900));
      st.setLook(st.lookFor(dark: look == 'nuit'));
      st.show(ViewKind.trip);
      await screens.settle(t);
      final trip = tripOf(t);
      await t.tap(find.text('Croisements'));
      await screens.settle(t);
      await screens.shoot(t, 'croisements-$look');
      expect(trip.crossings, isNotEmpty);
      final c = trip.crossings.first;
      await t.tap(find.text('${c.spot.name}, ${c.from == c.to ? 'en ${c.from}' : 'de ${c.from} à ${c.to}'}').first);
      await screens.settle(t);
      expect((trip.cross, trip.year), (c, c.best));
      expect(find.textContaining('ne prouve pas une rencontre').evaluate().length + find.textContaining('ne veut pas dire').evaluate().length, 1);
      await screens.shoot(t, 'croisement-$look');
      // Une modification de l'arbre garde le croisement ouvert.
      st.edit('note', (e) => e.rec(st.root.id).add('NOTE', 'x'));
      await screens.settle(t);
      expect(trip.cross?.spot.name, c.spot.name);
      await t.tap(find.text('Tous les croisements'));
      await screens.settle(t);
      await t.tap(find.byTooltip('Nombre de branches'));
      await screens.settle(t);
      await t.tap(find.text('2 branches : père et mère').last);
      await screens.settle(t);
      expect(trip.depth, 1);
      await t.tap(find.text('Retour à l’année'));
      await screens.settle(t);
      expect(trip.crossMode, isFalse);
    });
  }
}
