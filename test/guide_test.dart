import 'dart:io';

import 'package:filiation/i18n.dart';
import 'package:filiation/ui/forms.dart';
import 'package:filiation/ui/guide.dart';
import 'package:filiation/ui/guide_spots.dart';
import 'package:filiation/ui/keyboard_entry.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/theme.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' as screens;

List<GuidePage> pages(bool fr) => [for (final (a, b) in guidePages) GuidePage.read(a, File('${guideFolder(fr)}/${fr ? a : b}.md').readAsStringSync())];

void main() {
  tearDown(() {
    isFrench = true;
    drawingScale = 1;
  });

  test('toutes les pages sont dans le programme, avec les mêmes parties dans les deux langues', () {
    for (final fr in [true, false]) {
      final files = {for (final f in Directory(guideFolder(fr)).listSync().whereType<File>()) f.uri.pathSegments.last.replaceAll('.md', '')};
      expect({for (final (a, b) in guidePages) fr ? a : b}, files);
    }
    final fr = pages(true), en = pages(false);
    for (final (i, p) in fr.indexed) {
      expect(en[i].parts.length, p.parts.length, reason: p.name);
      for (final (k, x) in p.parts.indexed) {
        final y = en[i].parts[k];
        expect(y.spot, x.spot, reason: x.title);
        expect([for (final b in y.blocks) b.kind], [for (final b in x.blocks) b.kind], reason: '${p.name} : ${x.title}');
        if (x.spot != null) expect(guideSpots, contains(x.spot));
      }
    }
    for (final e in guideTopics.entries) {
      final p = fr.firstWhere((p) => p.name == e.value.$1);
      expect(e.value.$2, lessThan(p.parts.length), reason: e.key);
    }
    // Chaque sujet demandé par une fenêtre est connu.
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      for (final m in RegExp(r"(?:HelpTopic\(|topic: )'([\w-]+)'").allMatches(f.readAsStringSync())) {
        expect(guideTopics, contains(m[1]), reason: f.path);
      }
    }
  });

  test('chercher : accents, plusieurs mots, titre d’abord', () {
    final all = pages(true);
    String first(String q) => searchGuide(all, q).first.$1.parts[searchGuide(all, q).first.$2].title;
    expect(first('filtrer'), 'Filtrer');
    expect(first('croisement'), 'Les croisements');
    expect(first('sauvegarde copies'), '5. Savoir où sont les copies');
    expect(first('sécurité'), first('securite'));
    expect(first('taille texte'), 'Agrandir le texte');
    expect(first('onedrive'), isNotEmpty);
    expect(searchGuide(all, 'zzz'), isEmpty);
    expect(searchGuide(all, '  '), isEmpty);
  });

  testWidgets('F1 : la page de l’endroit, puis recherche, lien et retour', (t) async {
    final st = await screens.start(t, const Size(1280, 800));
    Future<void> f1() async {
      await t.sendKeyEvent(LogicalKeyboardKey.f1);
      await screens.settle(t);
    }

    Future<void> close() async {
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await screens.settle(t);
      expect(find.byType(GuideView), findsNothing);
    }

    (String, int) at() => t.widget<GuideView>(find.byType(GuideView)).at;
    for (final (v, topic) in [(ViewKind.thread, 'dessin'), (ViewKind.list, 'liste'), (ViewKind.checks, 'anomalies'), (ViewKind.trip, 'epoques'), (ViewKind.frame, 'cadre'), (ViewKind.journal, 'recherche')]) {
      st.show(v);
      await screens.settle(t);
      await f1();
      expect(at(), guideTopics[topic], reason: v.name);
      await f1();
      expect(find.byType(GuideView), findsOneWidget, reason: 'une seule fois');
      await close();
    }
    st.show(ViewKind.thread);
    await screens.settle(t);
    await f1();
    await screens.shoot(t, 'guide');
    await t.enterText(find.byType(TextField).last, 'sauvegarde');
    await screens.settle(t);
    await screens.shoot(t, 'guide-recherche');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await screens.settle(t);
    await screens.shoot(t, 'guide-trouve');
    await t.tap(find.byIcon(Icons.arrow_back));
    await screens.settle(t);
    expect(find.text('Explorer l\'arbre'), findsWidgets);
    await close();

    // Depuis un formulaire : la saisie reste, et rien ne propose de la fermer.
    editPerson(t.element(find.byType(Workspace)), st, st.root);
    await screens.settle(t);
    await t.enterText(find.byType(TextField).at(1), 'Saisie en cours');
    await f1();
    expect(at(), guideTopics['fiche']);
    expect(find.text('Montrer dans Filiation'), findsNothing);
    await close();
    expect(find.text('Saisie en cours'), findsOneWidget);
  });

  testWidgets('la goutte trouve chaque endroit, et revient au guide', (t) async {
    final st = await screens.start(t, const Size(1280, 800));
    final c = t.element(find.byType(Workspace));
    var back = 0;
    for (final id in guideSpots.keys) {
      st.select(null);
      st.show(id == 'epoques' ? ViewKind.list : ViewKind.thread);
      await screens.settle(t);
      showSpot(c, st, id, back: () => back++);
      await screens.settle(t);
      expect(find.text('Revenir au guide'), findsOneWidget, reason: id);
      final r = GuideSpot.find(guideSpots[id]!.at)!;
      expect((Offset.zero & const Size(1280, 800)).contains(r.center), isTrue, reason: id);
      await screens.shoot(t, 'goutte-$id');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await screens.settle(t);
      expect(find.text('Revenir au guide'), findsNothing);
    }
    // Panneau caché : il revient.
    await t.tap(find.byIcon(Icons.keyboard_double_arrow_left));
    await screens.settle(t);
    showSpot(c, st, 'recherche', back: () => back++);
    await screens.settle(t);
    await t.tap(find.text('Revenir au guide'));
    await screens.settle(t);
    expect(back, 1);
    // Par le guide lui-même, et un clic au bon endroit efface la goutte.
    await t.sendKeyEvent(LogicalKeyboardKey.f1);
    await screens.settle(t);
    await t.tap(find.text('Montrer dans Filiation').first);
    await screens.settle(t);
    expect(find.text('Revenir au guide'), findsOneWidget);
    await t.tapAt(GuideSpot.find('vues')!.center);
    await screens.settle(t);
    expect(find.text('Revenir au guide'), findsNothing);
  });

  testWidgets('guide dans une petite fenêtre et en anglais', (t) async {
    final st = await screens.start(t, const Size(720, 560), open: false);
    st.setLanguage(false);
    await screens.settle(t);
    await t.sendKeyEvent(LogicalKeyboardKey.f1);
    await screens.settle(t);
    await screens.shoot(t, 'guide-petit');
    expect(find.text('Show me in Filiation'), findsNothing, reason: 'aucun arbre ouvert');
    await t.tap(find.byIcon(Icons.toc));
    await screens.settle(t);
    await t.tap(find.text('Evidence'));
    await screens.settle(t);
    await screens.shoot(t, 'guide-petit-page');
    expect(t.takeException(), isNull);
  });

  testWidgets('au clavier : trois générations sans la souris', (t) async {
    final st = await screens.start(t, const Size(1280, 800));
    final start = st.tree.persons.values.firstWhere((p) => p.father == null && p.mother == null && p.surname.isNotEmpty && p.children.isNotEmpty);
    st.select(start);
    await screens.settle(t);
    Future<void> key(LogicalKeyboardKey k, {String? char}) async {
      await t.sendKeyEvent(k, character: char);
      await screens.settle(t);
    }

    final cmd = Platform.isMacOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
    Future<void> save() async {
      await t.sendKeyDownEvent(cmd);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(cmd);
      await screens.settle(t);
    }

    Future<void> type(String s) async {
      t.testTextInput.enterText(s);
      await screens.settle(t);
    }

    await key(LogicalKeyboardKey.keyA);
    expect(find.byType(KeyCap), findsNWidgets(8));
    await screens.shoot(t, 'famille');
    await key(LogicalKeyboardKey.keyP);
    await type('Anselme');
    await screens.shoot(t, 'famille-pere');
    await save();
    final father = st.tree.persons[start.id]!.father!;
    expect((father.given, father.surname, father.sex), ('Anselme', start.surname, 'M'));
    expect(st.selected, father);
    // La fenêtre est revenue, autour du père : on continue avec sa mère.
    await key(LogicalKeyboardKey.keyM);
    await type('Odile');
    await save();
    expect(st.tree.persons[father.id]!.mother!.given, 'Odile');
    await key(LogicalKeyboardKey.keyR);
    expect(st.selected!.id, father.id, reason: 'retour à la fiche d’avant');
    await key(LogicalKeyboardKey.escape);
    expect(find.byType(KeyCap), findsNothing);
    // Le dessin reprend les touches.
    await key(LogicalKeyboardKey.f2);
    expect(find.text('Modifier la fiche'), findsOneWidget);
    await key(LogicalKeyboardKey.escape);
    // Renoncer au formulaire ramène au choix, sans rien ajouter.
    final n = st.tree.persons.length;
    await key(LogicalKeyboardKey.keyA);
    await key(LogicalKeyboardKey.keyE);
    await key(LogicalKeyboardKey.escape);
    expect((find.byType(KeyCap).evaluate().isNotEmpty, st.tree.persons.length), (true, n));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
