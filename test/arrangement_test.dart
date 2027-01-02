import 'dart:io';

import 'package:filiation/i18n.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/ui/arrangement.dart';
import 'package:filiation/ui/guide.dart';
import 'package:filiation/ui/panel.dart';
import 'package:filiation/ui/panes_view.dart';
import 'package:filiation/ui/person_card.dart';
import 'package:filiation/ui/scenes/scene.dart';
import 'package:filiation/ui/customize.dart';
import 'package:filiation/ui/main_menu.dart';
import 'package:filiation/ui/theme.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/tabs_view.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' as screens;

/// Les dispositions : le choix, les onglets, les trois volets.
final cmd = Platform.isMacOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;

Future<void> press(WidgetTester t, LogicalKeyboardKey k, {List<LogicalKeyboardKey> held = const []}) async {
  for (final h in held) {
    await t.sendKeyDownEvent(h);
  }
  await t.sendKeyEvent(k);
  for (final h in held.reversed) {
    await t.sendKeyUpEvent(h);
  }
  await screens.settle(t);
}

Future<AppState> open(WidgetTester t, Arrangement a, [Size size = const Size(1440, 900)]) async {
  final st = await screens.start(t, size);
  st.setArrangement(a);
  await screens.settle(t);
  return st;
}

List<String> names(AppState st) => [for (final x in st.tabs) x.view?.name ?? st.tree.persons[x.person]!.name];

void main() {
  setUp(() => isFrench = true);

  Directory folder() {
    final d = Directory.systemTemp.createTempSync('filiation');
    addTearDown(() => d.deleteSync(recursive: true));
    return d;
  }

  File tree(Directory d, String name) => File('${d.path}/$name.ged')..writeAsBytesSync(File('assets/exemple.ged').readAsBytesSync());

  test('classique au départ ; le choix est gardé ; un réglage inconnu ne gêne pas', () async {
    final d = folder(), prefs = File('${d.path}/reglages.json');
    expect(AppState(Prefs(prefs)).arrangement, Arrangement.fil);
    AppState(Prefs(prefs)).setArrangement(Arrangement.volets);
    expect(AppState(Prefs(prefs)).arrangement, Arrangement.volets);
    final st = AppState(Prefs(prefs))..prefs.set('disposition', 'autre');
    expect(st.arrangement, Arrangement.fil);
  });

  test('onglets : gardés par arbre, sans onglet cassé', () async {
    final d = folder(), prefs = File('${d.path}/reglages.json'), a = tree(d, 'a').path, b = tree(d, 'b').path;
    final st = AppState(Prefs(prefs))..setArrangement(Arrangement.onglets);
    await st.open(a);
    expect(names(st), ['thread']);
    final father = st.root.father!, mother = st.root.mother!;
    st.show(ViewKind.map);
    st.openPerson(father);
    st.openPerson(mother);
    st.show(ViewKind.map);
    st.openPerson(father);
    expect(names(st), ['thread', 'map', father.name, mother.name], reason: 'ni vue ni fiche en double');
    expect((st.covered, st.selected), (true, father));

    await st.open(b);
    expect(names(st), ['thread'], reason: 'l’autre arbre a ses propres onglets');
    expect((st.covered, st.selected, st.view), (false, null, ViewKind.thread));
    await st.close();

    final again = AppState(Prefs(prefs));
    await again.open(a);
    expect(names(again), ['thread', 'map', father.name, mother.name]);
    expect(again.selected!.id, father.id, reason: 'l’onglet de devant revient aussi');

    // La fiche de devant est supprimée, puis une autre ; l'annulation rend la personne.
    again.edit('suppression', (e) => e.delete(father.id));
    expect(names(again), ['thread', 'map', mother.name]);
    expect((again.front, again.selected), (ViewKind.map, null));
    again.edit('suppression', (e) => e.delete(mother.id));
    expect(names(again), ['thread', 'map']);
    again.undo();
    again.openPerson(again.tree.persons[mother.id]!);
    again.setLanguage(false);
    expect(again.selected, same(again.tree.persons[mother.id]));
    await again.flush();

    // Supprimée par un autre programme, et un réglage abîmé.
    final c = AppState(Prefs(prefs));
    (c.prefs.data['onglets'] as Map)[a] = {'tous': [{'vue': 'thread'}, {'fiche': 'I99999'}, {'vue': 'rien'}, 4, {'vue': 'wheel'}, {'vue': 'wheel'}], 'devant': 1};
    await c.open(a);
    expect(names(c), ['thread', 'wheel']);
    expect(c.tab, c.tabs.first);
    (c.prefs.data['onglets'] as Map)[a] = 'abîmé';
    await c.open(a);
    expect(names(c), ['thread']);
  });

  test('onglets : la vue retrouve la personne choisie avant la fiche', () async {
    final st = AppState(Prefs(null))..setArrangement(Arrangement.onglets);
    final d = folder();
    await st.open(tree(d, 'a').path);
    final father = st.root.father!, mother = st.root.mother!;
    st.select(father);
    expect(names(st), ['thread'], reason: 'un clic simple n’ouvre pas d’onglet');
    st.openPerson(mother);
    st.select(st.root); // un proche, dans la fiche : la même page change
    expect(names(st), ['thread', st.root.name]);
    st.select(null);
    expect((st.front, st.selected), (ViewKind.thread, father));
    expect(st.threadPath, isNotEmpty);
    expect(names(st), ['thread', st.root.name], reason: 'quitter une fiche ne la ferme pas');
    st.closeTab(st.tabs.first);
    expect(st.tabs, hasLength(2), reason: '« Fil » ne se ferme pas');
    st.openPerson(mother);
    st.setArrangement(Arrangement.fil);
    expect((st.covered, st.selected, st.view), (false, mother, ViewKind.thread));
  });

  testWidgets('la fenêtre « Disposition » applique aussitôt', (t) async {
    final st = await screens.start(t, const Size(1280, 800));
    expect(find.byType(SidePanel), findsOneWidget);
    expect(find.byType(TabStrip), findsNothing);
    showCustomize(t.element(find.byType(Workspace)), st);
    await screens.settle(t);
    await screens.shoot(t, 'disposition');
    await t.tap(find.text('Onglets'));
    await screens.settle(t);
    expect(find.byType(TabStrip), findsOneWidget);
    await t.tap(find.text('Trois volets'));
    await screens.settle(t);
    expect(find.byType(TabStrip), findsNothing);
    expect(find.byType(NearView), findsOneWidget);
    await t.tap(find.text('Classique'));
    await screens.settle(t);
    expect(find.byType(NearView), findsNothing);
    expect(st.arrangement, Arrangement.fil);
  });

  testWidgets('« Personnalisation » réunit disposition, thème et texte', (t) async {
    final st = await screens.start(t, const Size(1280, 800)), before = C.look;
    addTearDown(() => C.look = before);
    await t.tap(find.byType(MainMenu));
    await screens.settle(t);
    for (final gone in ['Thème', 'Disposition', 'Taille du texte']) {
      expect(find.text(gone), findsNothing, reason: 'une seule ligne dans le menu');
    }
    await t.tap(find.text('Personnalisation'));
    await screens.settle(t);
    final size = t.getSize(find.byType(AlertDialog));
    // D'un onglet à l'autre, au clavier et à la souris, et F1 suit.
    Finder tab(String s) => find.descendant(of: find.byType(AlertDialog), matching: find.text(s)).first;
    await t.tap(find.text('Onglets'));
    await screens.settle(t);
    await t.tap(tab('Thème'));
    await screens.settle(t);
    await screens.shoot(t, 'personnalisation-theme');
    await t.tap(find.text('Nuit'));
    await screens.settle(t);
    await t.tap(tab('Texte'));
    await screens.settle(t);
    await screens.shoot(t, 'personnalisation-texte');
    await t.tap(find.text('115 %').first);
    await screens.settle(t);
    expect((st.arrangement, C.look.id, st.textSize), (Arrangement.onglets, 'nuit', 1.15));
    st.setTextSize(1);
    await screens.settle(t);
    expect(t.getSize(find.byType(AlertDialog)), size, reason: 'la fenêtre ne saute pas');
    await press(t, LogicalKeyboardKey.f1);
    expect(t.widget<GuideView>(find.byType(GuideView)).at, guideTopics['confort']);
    await press(t, LogicalKeyboardKey.escape);
    expect(tab('Texte'), findsOneWidget, reason: 'le guide rend la fenêtre');
  });

  testWidgets('onglets à la souris', (t) async {
    final st = await open(t, Arrangement.onglets);
    final father = st.root.father!, mother = st.root.mother!;
    st.select(father);
    await screens.settle(t);
    await screens.shoot(t, 'onglets-fil');
    await t.tap(find.text('Ouvrir dans un onglet'));
    await screens.settle(t);
    expect(find.byType(RecordPage), findsOneWidget);
    expect(find.byType(SceneView), findsNothing);
    await screens.shoot(t, 'onglets-fiche');

    // Cmd ou Ctrl + clic, puis clic du milieu, sur un proche.
    Finder row(Person p) => find.descendant(of: find.byType(RecordPage), matching: find.widgetWithText(PersonRow, p.name)).first;
    final grandfather = father.father!, grandmother = father.mother!;
    await t.ensureVisible(row(grandfather));
    await t.sendKeyDownEvent(cmd);
    await t.tap(row(grandfather));
    await t.sendKeyUpEvent(cmd);
    await screens.settle(t);
    expect(names(st), ['thread', father.name, grandfather.name]);
    st.openPerson(father);
    await screens.settle(t);
    await t.ensureVisible(row(grandmother));
    await t.tap(row(grandmother), buttons: kMiddleMouseButton);
    await screens.settle(t);
    expect(names(st), ['thread', father.name, grandmother.name, grandfather.name]);

    // Clic sur un onglet, sa croix, puis le clic du milieu.
    Finder tab(String s) => find.descendant(of: find.byType(TabStrip), matching: find.text(s));
    await t.tap(tab(father.shortName));
    await screens.settle(t);
    expect(st.selected, father);
    await t.tap(find.byTooltip('Fermer l’onglet ${father.name}'));
    await screens.settle(t);
    expect(names(st), ['thread', grandmother.name, grandfather.name]);
    expect(st.front, ViewKind.thread);
    await t.tap(tab(grandfather.shortName), buttons: kMiddleMouseButton);
    await screens.settle(t);
    expect(names(st), ['thread', grandmother.name]);

    // Le bouton +, pour une vue puis pour une personne.
    await t.tap(find.byTooltip('Ouvrir un onglet'));
    await screens.settle(t);
    await screens.shoot(t, 'onglets-ouvrir');
    await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Roue')));
    await screens.settle(t);
    expect((names(st)[1], st.front), ('wheel', ViewKind.wheel));
    await t.tap(find.byTooltip('Ouvrir un onglet'));
    await screens.settle(t);
    await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), mother.name);
    await screens.settle(t);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await screens.settle(t);
    expect(st.selected, mother);
    expect(st.covered, isTrue);

    // Supprimer la fiche de devant ramène à l'onglet d'avant.
    st.edit('suppression', (e) => e.delete(mother.id));
    await screens.settle(t);
    expect(t.takeException(), isNull);
    expect(st.front, ViewKind.wheel);
    expect(tab(mother.shortName), findsNothing);
  });

  testWidgets('onglets : chaque vue garde sa place', (t) async {
    final st = await open(t, Arrangement.onglets);
    st.show(ViewKind.wheel);
    await screens.settle(t);
    SceneViewState scene() => t.state<SceneViewState>(find.byType(SceneView));
    scene().zoomBy(2);
    await screens.settle(t);
    final zoom = scene().cam.sx;
    st.show(ViewKind.thread);
    await screens.settle(t);
    expect(scene().cam.sx, isNot(closeTo(zoom, .001)));
    st.openPerson(st.root.father!);
    await screens.settle(t);
    st.show(ViewKind.wheel);
    await screens.settle(t);
    expect(scene().cam.sx, closeTo(zoom, .001));
  });

  testWidgets('onglets au clavier', (t) async {
    final st = await open(t, Arrangement.onglets);
    final father = st.root.father!;
    const ctrl = LogicalKeyboardKey.controlLeft, shift = LogicalKeyboardKey.shiftLeft, tab = LogicalKeyboardKey.tab;
    await press(t, LogicalKeyboardKey.arrowLeft);
    await press(t, LogicalKeyboardKey.keyT);
    expect(names(st), ['thread', father.name]);
    await t.sendKeyEvent(LogicalKeyboardKey.digit6, physicalKey: PhysicalKeyboardKey.digit6);
    await screens.settle(t);
    expect(names(st), ['thread', father.name, 'wheel']);
    await press(t, tab, held: [ctrl]);
    expect(st.tab, st.tabs[0]);
    await press(t, tab, held: [ctrl, shift]);
    expect(st.tab, st.tabs[2]);
    await press(t, tab, held: [ctrl, shift]);
    expect(st.selected, father);
    await press(t, LogicalKeyboardKey.keyW, held: [cmd]);
    expect(names(st), ['thread', 'wheel']);
    await press(t, LogicalKeyboardKey.keyW, held: [cmd]);
    expect(names(st), ['thread', 'wheel'], reason: 'Fil est devant et ne se ferme pas');
    await press(t, LogicalKeyboardKey.keyT, held: [cmd]);
    expect(find.text('Ou une vue'), findsOneWidget);
    await press(t, LogicalKeyboardKey.escape);
    await press(t, tab, held: [ctrl]);
    expect(st.front, ViewKind.wheel, reason: 'le clavier répond encore après la fenêtre');
  });

  testWidgets('trois volets : la famille, la liste, précédent et suivant', (t) async {
    final st = await open(t, Arrangement.volets);
    final root = st.root, father = root.father!, grandfather = father.father!;
    expect(find.byType(PeopleColumn), findsOneWidget);
    expect(find.byType(ToolPane), findsOneWidget);
    await screens.shoot(t, 'volets-proches');
    Finder near(String s) => find.descendant(of: find.byType(NearView), matching: find.text(s));
    await t.tap(near(father.name).first);
    await screens.settle(t);
    expect((st.shown, st.root), (father, root), reason: 'la personne centrale ne change pas');
    await t.tap(near(grandfather.name).first);
    await screens.settle(t);
    await screens.shoot(t, 'volets-grand-pere');
    await t.tap(find.byTooltip('Revenir à la personne précédente'));
    await screens.settle(t);
    expect(st.shown, father);
    await press(t, LogicalKeyboardKey.arrowLeft, held: [LogicalKeyboardKey.altLeft]);
    expect(st.shown, root);
    expect(st.canStep(-1), isFalse);
    await press(t, LogicalKeyboardKey.arrowRight, held: [LogicalKeyboardKey.altLeft]);
    expect(st.shown, father);
    await t.tap(find.text('Racine'));
    await screens.settle(t);
    expect(st.shown, root);

    final brother = root.siblings.first;
    // La liste de gauche, déjà placée sur la personne affichée.
    final row = find.descendant(of: find.byType(PeopleColumn), matching: find.text('${brother.surname} ${brother.given}'));
    await t.tap(row);
    await screens.settle(t);
    expect(st.shown, brother);

    // Une personne supprimée ne bloque ni l'affichage ni l'historique.
    st.select(father);
    st.select(grandfather);
    st.edit('suppression', (e) => e.delete(grandfather.id));
    await screens.settle(t);
    expect(t.takeException(), isNull);
    expect(st.shown, st.root);
    st.step(-1);
    await screens.settle(t);
    expect(st.shown.id, father.id);
  });

  testWidgets('trois volets : chaque onglet du centre et ses vues', (t) async {
    final st = await open(t, Arrangement.volets);
    Finder at(String s) => find.descendant(of: find.byType(DeskBar), matching: find.text(s));
    for (final d in Desk.values) {
      await t.tap(at(d.label));
      await screens.settle(t);
      expect(deskOf(st), d);
      if (d == Desk.data) expect(find.byType(RecordPage), findsOneWidget);
      await screens.shoot(t, 'volets-${d.name}');
    }
    await t.tap(at('Roue'));
    await screens.settle(t);
    await t.tap(at('Histoire'));
    await screens.settle(t);
    await t.tap(at('Graphiques'));
    await screens.settle(t);
    expect(st.front, ViewKind.wheel, reason: 'chaque onglet retrouve sa vue');
    // Chaque vue a un onglet.
    for (final v in ViewKind.values) {
      st.show(v);
      await screens.settle(t);
      expect(deskOf(st).views, contains(v));
      expect(t.takeException(), isNull, reason: v.name);
    }
    // Chercher et filtrer gardent la personne affichée.
    st.select(st.root.father);
    t.state<WorkspaceState>(find.byType(Workspace)).panel.currentState!.openFilter();
    await screens.settle(t);
    expect(st.shown, st.root.father);
    expect(find.byType(FilterPanel), findsOneWidget);
  });

  testWidgets('trois volets : une case vide ajoute le parent', (t) async {
    final st = await open(t, Arrangement.volets);
    st.select(st.tree.persons.values.firstWhere((p) => p.father == null));
    await screens.settle(t);
    final add = find.text('Ajouter le père de ${st.shown.firstName}');
    await t.ensureVisible(add);
    await t.tap(add);
    await screens.settle(t);
    expect(find.byType(Dialog), findsOneWidget);
  });

  test('les volets se replient, le gauche en dernier', () {
    (bool, bool) at(double w, {double k = 1, bool? l, bool? r}) {
      final p = Panes(w, k, wantsLeft: l, wantsRight: r);
      return (p.showsLeft, p.showsRight);
    }

    expect(at(1440), (true, true));
    expect(at(1000), (true, false));
    expect(at(620), (false, false));
    expect(at(1440, k: 2), (true, true));
    expect(at(1000, k: 2), (true, false));
    expect(at(1000, r: true), (false, true), reason: 'ouvrir l’un replie l’autre');
    expect(at(620, l: true), (true, false));
  });

  testWidgets('F1 : la page de la disposition', (t) async {
    final st = await open(t, Arrangement.volets);
    await press(t, LogicalKeyboardKey.f1);
    expect(t.widget<GuideView>(find.byType(GuideView)).at, guideTopics['volets']);
    await press(t, LogicalKeyboardKey.escape);
    st.showCover(Cover.data);
    await screens.settle(t);
    await press(t, LogicalKeyboardKey.f1);
    expect(t.widget<GuideView>(find.byType(GuideView)).at, guideTopics['fiche']);
  });
}
