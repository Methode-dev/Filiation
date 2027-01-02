import 'dart:async';
import 'dart:io';
import 'dart:math';

// ignore: depend_on_referenced_packages
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:filiation/import/heredis.dart';
import 'package:filiation/ui/first_steps.dart';
import 'package:filiation/ui/export_dialog.dart';
import 'package:filiation/ui/home.dart';
import 'package:filiation/ui/import_view.dart';
import 'package:filiation/main.dart';
import 'package:filiation/news.dart';
import 'package:filiation/ui/scenes/scene.dart';
import 'package:filiation/ui/scenes/map_scene.dart';
import 'package:filiation/model/search.dart';
import 'package:filiation/ui/frame.dart';
import 'package:filiation/ui/look.dart';
import 'package:filiation/ui/customize.dart';
import 'package:filiation/ui/settings.dart';
import 'package:filiation/ui/theme.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/model/bond.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/model/checks.dart';
import 'package:filiation/update.dart';
import 'package:filiation/ui/assistant_view.dart';
import 'package:filiation/ui/backups_view.dart';
import 'package:filiation/ui/batch.dart';
import 'package:filiation/ui/pair_view.dart';
import 'package:filiation/ui/checks_view.dart';
import 'package:filiation/ui/deed_view.dart';
import 'package:filiation/assistant/proposal.dart';
import 'package:filiation/model/deed.dart';
import 'package:filiation/ui/list_view.dart';
import 'package:filiation/ui/values_view.dart';
import 'package:filiation/ui/compare_view.dart';
import 'package:filiation/ui/event_picker.dart';
import 'package:filiation/report/print_tree.dart';
import 'package:filiation/ui/print_dialog.dart';
import 'package:filiation/ui/update_bar.dart';
import 'package:filiation/ui/forms.dart';
import 'package:filiation/ui/panel.dart';
import 'package:filiation/ui/person_card.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' as screens;
import 'heredis_sample.dart';

/// Saisie et enregistrement, avec de vrais fichiers dans un dossier temporaire.
void main() {
  setUp(() => isFrench = true);

  test('enregistrement, copie de secours, conflit', () async {
    final dir = Directory.systemTemp.createTempSync('filiation');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/arbre.ged')..writeAsBytesSync(File('assets/exemple.ged').readAsBytesSync());
    final before = f.readAsStringSync();
    final st = AppState(Prefs(File('${dir.path}/reglages.json')));
    await st.open(f.path);
    final n = st.tree.persons.length;
    st.edit('ajout', (e) => e.addChild(st.root.id, e.person(given: 'Zoé', surname: 'Lavergne')));
    await st.flush();
    expect(st.status, SaveStatus.saved);
    final saves = Directory('${dir.path}/arbre - sauvegardes').listSync().whereType<File>().toList();
    expect(saves.single.readAsStringSync(), before);
    expect(f.readAsStringSync(), isNot(before));
    st.undo();
    await st.flush();
    expect(st.tree.persons.length, n);

    // Un autre logiciel a touché au fichier : on ne l'écrase pas.
    f.writeAsStringSync('0 HEAD\n0 TRLR\n');
    f.setLastModifiedSync(DateTime.now().add(const Duration(minutes: 5)));
    st.redo();
    await st.flush();
    expect(st.status, SaveStatus.failed);
    expect(f.readAsStringSync(), '0 HEAD\n0 TRLR\n');
    await st.saveAs('${dir.path}/copie.ged');
    expect(st.status, SaveStatus.saved);
    final again = AppState(Prefs(null));
    await again.open('${dir.path}/copie.ged');
    expect(again.tree.persons.length, n + 1);
  });

  testWidgets('formulaires', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    final c = t.element(find.byType(Workspace));
    final p = st.root.father!;
    final forms = <String, void Function()>{
      'form-personne': () => editPerson(c, st, p),
      'form-fait': () => editEvent(c, st, p, p.birth),
      'form-etapes': () => addEvent(c, st, p),
      'form-etapes-couple': () => addEvent(c, st, p.families.first),
      'form-nouveau-fait': () => editEvent(c, st, p, null, tag: 'OCCU'),
      'form-deces': () => editEvent(c, st, p, null, tag: 'DEAT'),
      'form-source': () => editSource(c, st, st.tree.sources.values.first),
      'form-premier': () => firstPerson(c, st),
      'form-centre': () => CenterPicker(st).choose(c),
      'form-lieu': () => locatePlace(c, st, 'Cluny, 71'),
      for (final k in Relative.values) 'form-${k.name}': () => addRelative(c, st, p, k),
    };
    for (final e in forms.entries) {
      e.value();
      await screens.settle(t);
      await screens.shoot(t, e.key);
      Navigator.of(c, rootNavigator: true).pop();
      await screens.settle(t);
    }
    // Saisie réelle : une nouvelle date de naissance, puis annulation.
    editEvent(c, st, p, p.birth);
    await screens.settle(t);
    final date = find.descendant(of: find.byType(DateField), matching: find.byType(TextField)).first;
    await t.enterText(date, 'vers 1951');
    await t.pump();
    await t.tap(find.text('Enregistrer'));
    await screens.settle(t);
    expect(st.tree.persons[p.id]!.birthDate!.gedcom, 'ABT 1951');
    st.undo();
    expect(st.tree.persons[p.id]!.birthDate!.gedcom, p.birthDate!.gedcom);
  });

  testWidgets('saisir un acte', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    final father = st.root.father!, mother = st.root.mother!, n = st.tree.persons.length;
    final cmd = Platform.isMacOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
    await t.sendKeyDownEvent(cmd);
    await t.sendKeyEvent(LogicalKeyboardKey.keyN);
    await t.sendKeyUpEvent(cmd);
    await screens.settle(t);
    expect(find.byType(DeedView), findsOneWidget);
    Future<void> type(String party, String label, String text) async {
      final f = find.descendant(of: find.byKey(ValueKey('party-$party')), matching: find.widgetWithText(TextField, label)).first;
      await t.ensureVisible(f);
      await t.enterText(f, text);
      await t.pump(const Duration(milliseconds: 200));
    }

    FilledButton save() => t.widget(find.widgetWithText(FilledButton, 'Enregistrer l’acte'));
    expect(save().onPressed, isNull);
    await t.enterText(find.widgetWithText(TextField, 'Date de l’acte'), '9 mai 1984');
    await type('main', 'Prénoms', 'Zoé');
    await type('main', 'Nom de naissance', father.surname);
    await type('father', 'Prénoms', father.given);
    await type('mother', 'Prénoms', mother.given);
    await type('mother', 'Nom de naissance', mother.surname);
    await screens.settle(t);
    expect(find.textContaining('Déjà dans l’arbre : ${father.name}'), findsOneWidget);
    expect(save().onPressed, isNotNull);
    await screens.shoot(t, 'acte-naissance');

    // Fermer par erreur ne perd rien.
    await t.tap(find.descendant(of: find.byType(DeedView), matching: find.text('Fermer')));
    await screens.settle(t);
    await t.tap(find.text('Continuer la saisie'));
    await screens.settle(t);
    await t.ensureVisible(find.widgetWithText(TextField, 'Registre ou site'));
    await t.enterText(find.widgetWithText(TextField, 'Registre ou site'), 'Naissances 1984');
    await screens.settle(t);
    await t.tap(find.text('Enregistrer et saisir le suivant'));
    await screens.settle(t);
    expect(st.tree.persons.length, n + 1);
    // L'acte nomme ses parents : la question est posée pour chacun.
    expect(find.text('Que prouve cet acte ?'), findsOneWidget);
    await t.tap(find.text('Fermer').last);
    await screens.settle(t);
    final zoe = st.tree.persons.values.singleWhere((p) => p.given == 'Zoé');
    expect(zoe.parents.map((p) => p.id), unorderedEquals([father.id, mother.id]));
    expect(st.selected, zoe);
    // Le registre reste, l'enfant change.
    expect(find.widgetWithText(TextField, 'Naissances 1984'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Zoé'), findsNothing);
    await t.tap(find.descendant(of: find.byType(DeedView), matching: find.text('Fermer')));
    await screens.settle(t);
    expect(find.byType(DeedView), findsNothing);
    st.undo();
    expect(st.tree.persons.length, n);
  });

  for (final size in const [Size(1440, 900), Size(820, 760)]) {
    testWidgets('relire l’acte d’un assistant ${size.width.toInt()}', (t) async {
      final st = await screens.start(t, size);
      final n = st.tree.persons.length;
      final x = st.assistant.propose('record', '', {
        'type': 'marriage', 'date': '12 février 1874', 'place': 'Cluny, 71',
        'people': {
          'person': {'given': 'Louis', 'surname': 'Garnier', 'born': '26 ans', 'occupation': 'maçon'},
          'father': {'given': 'Pierre', 'deceased': true},
          'mother': {'given': 'Marie', 'surname': 'Blanc'},
          'spouse': {'given': 'Rose', 'surname': 'Chevalier', 'born': '3 mai 1852'},
        },
        'present': [{'name': 'Luc Roy', 'role': 'witness'}],
        'source': {'title': 'Mariages Cluny 1873-1877', 'page': 'acte 9', 'transcription': 'L’an mil huit cent soixante-quatorze, le douze février…'}
      }, 'Acte lu.', 'Claude');
      final c = t.element(find.byType(Workspace));
      showProposals(c, st);
      await screens.settle(t);
      await screens.shoot(t, 'acte-proposition-${size.width.toInt()}');
      await t.tap(find.text('Relire et enregistrer'));
      await screens.settle(t);
      await screens.shoot(t, 'acte-mariage-${size.width.toInt()}');
      await t.drag(find.descendant(of: find.byType(DeedView), matching: find.byType(SingleChildScrollView)).last, const Offset(0, -4000));
      await screens.settle(t);
      await screens.shoot(t, 'acte-mariage-bas-${size.width.toInt()}');
      await t.tap(find.text('Enregistrer l’acte'));
      await screens.settle(t);
      expect(x.verdict, Verdict.accepted);
      expect(st.tree.persons.length, n + 4);
      expect(st.selected!.name, 'Louis Garnier');
      expect(st.selected!.families.single.marriage!.citations.single.quote, startsWith('L’an'));
    });
  }

  testWidgets('acte d’un assistant : son image, ou de quoi la choisir', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    final dir = Directory.systemTemp.createTempSync('filiation-acte');
    addTearDown(() => dir.deleteSync(recursive: true));
    await t.runAsync(() => st.saveAs('${dir.path}/arbre.ged'));
    final pic = File('${dir.path}/page.png')..writeAsBytesSync(File('macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png').readAsBytesSync());
    Map<String, dynamic> deed(String name) => {'type': 'birth', 'date': '2 mai 1851', 'people': {'person': {'given': name, 'surname': 'Garnier'}}, 'source': {'title': 'Naissances', 'page': 'https://example.org/9'}};
    final c = t.element(find.byType(Workspace));

    showDeed(c, st, from: st.assistant.propose('record', '', deed('Anselme'), 'Lu.', 'Claude'));
    await screens.settle(t);
    expect(find.textContaining('n’a pas transmis l’image'), findsOneWidget);
    expect(find.text('Ouvrir la page de l’acte'), findsOneWidget);
    await screens.shoot(t, 'acte-sans-image');
    Navigator.pop(t.element(find.byType(DeedView)));
    await screens.settle(t);

    final x = st.assistant.propose('record', '', deed('Lucie'), 'Lu.', 'Claude', image: pic.path);
    showDeed(c, st, from: x);
    await screens.settle(t);
    await t.runAsync(() => precacheImage(FileImage(pic), c));
    await screens.settle(t);
    expect(find.bySemanticsLabel('Image de l’acte'), findsOneWidget);
    await screens.shoot(t, 'acte-avec-image');
    await t.tap(find.text('Enregistrer l’acte'));
    await screens.settle(t);
    await screens.settle(t);
    expect(x.verdict, Verdict.accepted);
    expect(st.selected!.allCitations.single.hasImage, isTrue);
    for (var i = 0; i < 12 && st.status != SaveStatus.saved; i++) {
      await screens.settle(t);
    }
    expect(st.status, SaveStatus.saved);
  });

  testWidgets('image de l’acte : affichée, montrée à l’assistant, rangée une fois', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    final dir = Directory.systemTemp.createTempSync('filiation-acte');
    addTearDown(() => dir.deleteSync(recursive: true));
    await t.runAsync(() => st.saveAs('${dir.path}/arbre.ged'));
    final page = File('${dir.path}/page.png')..writeAsBytesSync(File('macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png').readAsBytesSync());
    final pic = File(Platform.environment['ACTE'] ?? page.path);
    final small = await t.runAsync(() async => shrink(pic.path));
    expect(small!.sublist(0, 2), [0xFF, 0xD8]);
    expect(small.length, lessThan(700000));
    final d = Deed(DeedKind.birth)..date = '2 mai 1851';
    d[Who.main]
      ..given = 'Lucie'
      ..surname = 'Garnier';
    final c = t.element(find.byType(Workspace));
    showDialog<void>(context: c, builder: (_) => DeedView(st, d, picture: pic.path, bar: ScaffoldMessenger.of(c)));
    await screens.settle(t);
    await t.runAsync(() => precacheImage(FileImage(File(pic.path)), c));
    await screens.settle(t);
    await screens.shoot(t, 'acte-image');
    for (final (label, count) in [('Enregistrer et saisir le suivant', 1), ('Enregistrer l’acte', 2)]) {
      if (count == 2) {
        await t.enterText(find.descendant(of: find.byKey(const ValueKey('party-main')), matching: find.widgetWithText(TextField, 'Prénoms')), 'Anatole');
        await t.enterText(find.descendant(of: find.byKey(const ValueKey('party-main')), matching: find.widgetWithText(TextField, 'Nom de naissance')), 'Vauquelin');
        await screens.settle(t);
      }
      await t.tap(find.text(label));
      await screens.settle(t);
      await screens.settle(t);
      expect(st.selected!.allCitations.single.hasImage, isTrue);
      expect(st.tree.mediaOf(st.selected!.allCitations.single).map((m) => st.mediaPath(m)).single, isNotNull);
    }
    final kept = Directory(dir.path).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.png') || f.path.endsWith('.jpg')).length;
    expect(kept, Platform.environment['ACTE'] == null ? 2 : 1 + 1, reason: 'la page et une seule copie');
    await t.runAsync(st.flush);
  });

  testWidgets('clavier', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    final Person me = st.root;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(st.selected, me.father);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(st.selected, me);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(st.root, me.father);
    final cmd = Platform.isMacOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
    await t.sendKeyDownEvent(cmd);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.sendKeyUpEvent(cmd);
    await screens.settle(t);
    final box = find.byWidgetPredicate((w) => w is EditableText && w.focusNode.hasFocus);
    expect(box, findsOneWidget);
    await t.enterText(box, 'tessier cluny');
    await screens.settle(t);
    await screens.shoot(t, 'recherche');
    final view = st.view;
    await t.sendKeyEvent(LogicalKeyboardKey.keyC);
    await screens.settle(t);
    expect(find.byType(Dialog), findsNothing, reason: 'une lettre tapée dans la recherche n’est pas un raccourci');
    expect(st.view, view);
  });

  testWidgets('comparaison et mises à jour', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    final c = t.element(find.byType(Workspace));
    final other = st.tree.edit((e) {
      final kid = e.person(given: 'Zoé', surname: 'Lavergne', sex: 'F');
      e.addChild(st.root.father!.id, kid);
      e.rec(kid).add('BIRT').add('DATE', '3 MAY 1993');
      e.rec(st.root.father!.id).child('BIRT')!.setText('DATE', '14 JUL 1953');
      e.rec(st.root.mother!.id).add('OCCU', 'Institutrice');
    });
    // Un homonyme né la même année, sans rien d'autre pour trancher.
    final twin = other.edit((e) => e.rec(e.person(given: 'Paul', surname: 'Testard', sex: 'M')).add('BIRT').add('DATE', '1851'));
    st.edit('essai', (e) => e.rec(e.person(given: 'Paul', surname: 'Testard', sex: 'M')).add('BIRT').add('DATE', '1850'));
    final before = st.tree.persons.length;
    final renamed = FamilyTree(parseGedcom(writeGedcom(twin.roots).replaceAllMapped(RegExp('@I([0-9]+)@'), (m) => '@P${m[1]}@')));
    showCompare(c, st, renamed, '/tmp/Export Heredis.ged');
    await screens.settle(t);
    await screens.shoot(t, 'fusion-rapprocher');
    await t.tap(find.text('Même personne').first);
    await screens.settle(t);
    await screens.shoot(t, 'fusion-departager');
    await t.tap(find.textContaining('Compléments'));
    await screens.settle(t);
    await screens.shoot(t, 'fusion-complements');
    await t.tap(find.textContaining('Nouvelles personnes'));
    await screens.settle(t);
    await screens.shoot(t, 'fusion-personnes');
    await t.tap(find.textContaining('Fusionner ('));
    await screens.settle(t);
    expect(find.byType(CompareView), findsNothing);
    expect(st.tree.persons.length, before + 1);
    expect(st.root.father!.children.map((p) => p.firstName), contains('Zoé'));
    expect(st.root.mother!.occupations, contains('Institutrice'));
    st.undo();
    expect(st.tree.persons.length, before);

    st.changedOutside = true;
    st.updater
      ..release = Release('0.2.0', Uri.parse('https://github.com'), null, null, null)
      ..step = UpdateStep.failed;
    st.touch();
    await screens.settle(t);
    await screens.shoot(t, 'bandeaux');
    expect(find.text('Recharger'), findsOneWidget);
    st.status = SaveStatus.failed;
    st.touch();
    await screens.settle(t);
    expect(find.text('Recharger'), findsNothing, reason: 'recharger effacerait les modifications');
    expect(find.text('Comparer et fusionner'), findsOneWidget);
    await screens.shoot(t, 'bandeau-echec');
    st.status = SaveStatus.saved;
    showUpdates(c, st);
    await screens.settle(t);
    await screens.shoot(t, 'mises-a-jour');
  });

  testWidgets('impression', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    final c = t.element(find.byType(Workspace));
    late PrintFonts fonts;
    await t.runAsync(() async => fonts = await PrintFonts.load());
    showDialog<void>(context: c, builder: (_) => Dialog(insetPadding: const EdgeInsets.all(20), child: PrintView(st, fonts)));
    await screens.settle(t);
    final v = t.state<PrintViewState>(find.byType(PrintView));
    await screens.shoot(t, 'imprimer-decoupe');
    // Un clic sur le père, dans l'aperçu, retire sa branche.
    final p = v.plan, before = p.known, m = (p.pageW - p.usableW) / 2;
    final (_, x, y, w, h) = p.spots.firstWhere((s) => s.$1.person == st.root.father);
    final box = t.getRect(find.byKey(const Key('feuilles'))), k = box.width / (p.gridW + 2 * m);
    await t.tapAt(box.topLeft + Offset(m + p.left + (x + w / 2) * p.scale, m + p.top + (y + h / 2) * p.scale) * k);
    await screens.settle(t);
    expect(v.r.cut, {st.root.father!.id});
    expect(v.plan.known, lessThan(before));
    await screens.shoot(t, 'imprimer-branche');
    v.change(() => v.r
      ..cut.clear()
      ..kind = PrintKind.wheel
      ..up = 0
      ..single = true);
    await screens.settle(t);
    expect(v.plan.printed, 1);
    await screens.shoot(t, 'imprimer-roue');
    v.change(() => v.r
      ..kind = PrintKind.hourglass
      ..single = false
      ..size = 0);
    await screens.settle(t);
    expect(v.plan.legible, isFalse);
    await screens.shoot(t, 'imprimer-petit');
    t.view.physicalSize = const Size(700, 760);
    await screens.settle(t);
    await screens.shoot(t, 'imprimer-etroit');
  });

  testWidgets('étape de vie : recherche, fait existant, titre libre', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    final c = t.element(find.byType(Workspace));
    final p = st.root.father!;
    Person now() => st.tree.persons[p.id]!;
    Finder search() => find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)).first;

    // Un synonyme et Entrée suffisent.
    addEvent(c, st, p);
    await screens.settle(t);
    await t.enterText(search(), 'enterrement');
    await t.pump();
    await screens.shoot(t, 'etape-recherche');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await screens.settle(t);
    expect(find.text('Inhumation'), findsOneWidget);
    await t.tap(find.text('Enregistrer'));
    await screens.settle(t);
    expect(now().burial, isNotNull);
    st.undo();

    // Une naissance déjà saisie s'ouvre au lieu de se dédoubler.
    addEvent(c, st, now());
    await screens.settle(t);
    await t.tap(find.textContaining('Naissance  ('));
    await screens.settle(t);
    await t.tap(find.text('Enregistrer'));
    await screens.settle(t);
    expect(now().events.where((e) => e.tag == 'BIRT').length, 1);

    // Un nom inconnu devient un événement libre.
    addEvent(c, st, now());
    await screens.settle(t);
    await t.enterText(search(), 'Tour de France');
    await t.pump();
    await t.tap(find.textContaining('Créer l’événement'));
    await screens.settle(t);
    await t.tap(find.text('Enregistrer'));
    await screens.settle(t);
    expect(now().events.any((e) => e.type == 'Tour de France'), isTrue);
  });

  testWidgets('preuve : fiabilité, transcription, dépôt, image déjà rangée', (t) async {
    final st = await screens.start(t, const Size(1280, 1000));
    final id = st.root.father!.father!.id;
    Person now() => st.tree.persons[id]!;
    void open() => editEvent(t.element(find.byType(Workspace)), st, now(), now().death);
    st.edit('image', (e) => e.rec(id).add('OBJE', '@${st.newMedia(e, 'arbre - médias/acte de décès.jpg')}@'));
    final before = writeGedcom(st.tree.roots), n = now().death!.citations.length;

    open();
    await screens.settle(t);
    await t.ensureVisible(find.text('Citer une source'));
    await t.tap(find.text('Citer une source'));
    await screens.settle(t);
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f.last);
      await screens.settle(t);
      await t.tap(f.last);
      await screens.settle(t);
    }

    Finder box(String l) => find.widgetWithText(TextField, l).last;
    await t.enterText(box('Source (registre, livre, site…)'), 'Décès de Cluny 1992');
    await screens.settle(t);
    await t.enterText(box('Dépôt (archives, mairie…)'), 'Mairie de Cluny');
    await t.enterText(box('Cote'), 'reg. 12');
    await tap(find.text('Transcrire l’acte'));
    await t.enterText(box('Transcription de l’acte'), 'Le dix mars est décédé…');
    await tap(find.text('Fiabilité'));
    await tap(find.text('Acte original'));
    await tap(find.text('Image de l’acte'));
    await tap(find.text('acte de décès'));
    await screens.shoot(t, 'preuve-saisie');
    await tap(find.text('Enregistrer'));

    final c = now().death!.citations.last;
    expect(now().death!.citations.length, n + 1);
    expect((c.quality, c.quote), (3, 'Le dix mars est décédé…'));
    expect(st.tree.sources[c.sourceId]!.where, 'Mairie de Cluny, reg. 12');
    expect(st.tree.mediaOf(c).single.label, 'acte de décès');

    // Rouvrir et enregistrer sans rien changer ne touche pas au fichier.
    final same = writeGedcom(st.tree.roots);
    open();
    await screens.settle(t);
    await tap(find.text('Enregistrer'));
    expect(writeGedcom(st.tree.roots), same);

    st.select(now());
    await screens.settle(t);
    await tap(find.descendant(of: find.byType(PersonCard), matching: find.text('Décès')));
    await t.ensureVisible(find.textContaining('Le dix mars'));
    await screens.settle(t);
    await screens.shoot(t, 'preuve-fiche');
    await t.tap(find.descendant(of: find.byType(CitationView), matching: find.byType(MediaThumb)).last);
    await screens.settle(t);
    expect(find.descendant(of: find.byType(Dialog), matching: find.textContaining('Le dix mars')), findsOneWidget);
    expect(find.text('Retirer de la fiche'), findsNothing, reason: 'l’image d’un acte se retire en modifiant le fait');
    await t.tap(find.text('Fermer'));
    await screens.settle(t);

    open();
    await screens.settle(t);
    await tap(find.byTooltip('Retirer cette image'));
    await tap(find.text('Enregistrer'));
    expect(st.tree.mediaOf(now().death!.citations.last), isEmpty);
    expect(now().media, hasLength(1), reason: 'l’image reste sur la fiche');
    for (var i = 0; i < 3; i++) {
      st.undo();
    }
    expect(writeGedcom(st.tree.roots), before);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('filtres : conditions avancées, enregistrer, reprendre', (t) async {
    final st = await screens.start(t, const Size(1280, 900));
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await screens.settle(t);
      await t.tap(f);
      await screens.settle(t);
    }

    await tap(find.text('Filtrer'));
    await screens.shoot(t, 'filtre-simple');
    expect(find.text('Filtres enregistrés'), findsNothing);
    await tap(find.text('Conditions avancées (ou, sauf…)'));
    await t.enterText(find.widgetWithText(TextFormField, 'Contient…'), 'Cluny');
    await screens.settle(t);
    await tap(find.text('Condition').at(2));
    await tap(find.text('Lieu de naissance').last);
    await tap(find.text('Sexe'));
    await tap(find.text('Choisir'));
    await tap(find.text('homme'));
    await screens.shoot(t, 'filtre-avance');
    await tap(find.text('Appliquer'));
    final got = st.matching!;
    expect(got, isNotEmpty);
    expect(got.every((p) => p.sex != 'M' && p.birthPlace!.contains('Cluny')), isTrue);
    await tap(find.text('Enregistrer'));
    await t.enterText(find.widgetWithText(TextField, 'Nom du filtre'), 'Femmes de Cluny');
    await screens.settle(t);
    await tap(find.text('Enregistrer').last);
    await screens.shoot(t, 'filtre-garde');
    await tap(find.text('Effacer les critères'));
    expect(st.matching, isNull);
    await tap(find.text('Femmes de Cluny'));
    expect(st.matching, got);
  });

  testWidgets('fiche : favoris, historique et comparaison', (t) async {
    final st = await screens.start(t, const Size(1280, 900));
    Future<void> tap(Finder f) async {
      await t.tap(f);
      await screens.settle(t);
    }

    final a = st.root.father!, b = st.root.mother!.father!;
    st.select(a);
    await screens.settle(t);
    await tap(find.byIcon(Icons.star_border));
    st.select(b);
    await screens.settle(t);
    await tap(find.text('Fermer la fiche'));
    expect(st.selected, isNull);
    await t.sendKeyEvent(LogicalKeyboardKey.keyH);
    await screens.settle(t);
    expect(find.text('Favoris'), findsOneWidget);
    expect(find.text('Fiches vues récemment'), findsOneWidget);
    await screens.shoot(t, 'historique');
    await tap(find.text(b.name).last);
    expect(st.selected, b);
    final root = st.root;
    await tap(find.byIcon(Icons.more_horiz));
    await tap(find.text('Comparer avec…'));
    await screens.shoot(t, 'comparer-qui');
    await tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(root.name)));
    expect(find.textContaining('Grand-père'), findsWidgets);
    await screens.shoot(t, 'comparer');
    await tap(find.text('Fermer'));
    st.center(a);
    await screens.settle(t);
    expect(find.byTooltip('Remettre ${root.name} au centre'), findsOneWidget);
    await screens.shoot(t, 'retours');
  });

  testWidgets('comparer deux cousins depuis la Liste', (t) async {
    final st = await screens.start(t, const Size(1280, 900));
    final x = st.root, y = st.root.father!.siblings.isNotEmpty ? st.root.father!.siblings.first : st.root.mother!;
    st.show(ViewKind.list);
    await screens.settle(t);
    final ctx = t.element(find.byType(PeopleList));
    showPair(ctx, st, x, y);
    await screens.settle(t);
    await screens.shoot(t, 'comparer-oncle');
    expect(find.text('Comparer deux personnes'), findsOneWidget);
  });

  testWidgets('juger un doublon : verdict et différences', (t) async {
    final st = await screens.start(t, const Size(1280, 900));
    final x = st.root, y = st.root.mother!;
    final answer = showPair(t.element(find.byType(Workspace)), st, x, y, true);
    await screens.settle(t);
    await screens.shoot(t, 'doublon');
    expect(find.textContaining('Ce ne peut pas être la même personne'), findsOneWidget);
    expect(find.text('L’un est le parent de l’autre.'), findsOneWidget);
    await t.tap(find.text('Seulement les différences'));
    await screens.settle(t);
    await t.tap(find.text('Fusionner'));
    await screens.settle(t);
    expect(await answer, isTrue);
  });

  testWidgets('revenir à une sauvegarde depuis le menu', (t) async {
    final dir = Directory.systemTemp.createTempSync('filiation');
    addTearDown(() => dir.deleteSync(recursive: true));
    final st = await screens.start(t, const Size(1280, 900));
    final f = File('${dir.path}/arbre.ged')..writeAsBytesSync(File('assets/exemple.ged').readAsBytesSync());
    await t.runAsync(() async {
      await st.open(f.path);
      st.edit('ajout', (e) => e.person(given: 'Zoé', surname: 'Neuve'));
      await st.flush();
    });
    final n = st.tree.persons.length;
    await screens.settle(t);
    await t.runAsync(() async {
      showBackups(t.element(find.byType(SidePanel)), st);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await screens.settle(t);
    await t.tap(find.textContaining('Aujourd’hui'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 900)));
    await screens.settle(t);
    expect(find.textContaining('1 personne ajoutée depuis disparaîtrait'), findsOneWidget);
    await screens.shoot(t, 'sauvegardes');
    await t.runAsync(() async {
      await t.tap(find.text('Revenir à cette version'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await screens.settle(t);
    expect(st.tree.persons.length, n - 1);
    await t.runAsync(st.flush);
    expect(f.readAsStringSync(), isNot(contains('Neuve')), reason: 'le fichier aussi est revenu en arrière');
    st.undo();
    expect(st.tree.persons.length, n);
    await t.runAsync(st.flush);
    expect(f.readAsStringSync(), contains('Neuve'));
  });

  testWidgets('liste : cocher et ajouter en masse', (t) async {
    final st = await screens.start(t, const Size(1380, 900));
    Future<void> tap(Finder f) async {
      await t.tap(f);
      await screens.settle(t);
    }

    st.show(ViewKind.list);
    await screens.settle(t);
    final boxes = find.descendant(of: find.byType(PeopleList), matching: find.byIcon(Icons.check_box_outline_blank));
    await tap(boxes.at(1));
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tap(boxes.at(5));
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    final n = t.widget<BatchBar>(find.byType(BatchBar)).chosen.length;
    expect(n, greaterThan(3));
    await screens.shoot(t, 'lot-liste');
    final before = st.tree, ids = [for (final p in t.widget<BatchBar>(find.byType(BatchBar)).chosen) p.id];

    await tap(find.text('Ajouter'));
    await tap(find.text('Une source'));
    await t.enterText(find.widgetWithText(TextField, 'Source (registre, livre, site…)'), 'Recensement de Cluny');
    await screens.settle(t);
    expect(find.text('Citer une source'), findsNothing, reason: 'une seule source à la fois');
    await screens.shoot(t, 'lot-source');
    await tap(find.text('Enregistrer'));
    expect(st.tree.sources.length, before.sources.length + 1, reason: 'une seule source créée');
    final s = st.tree.sources.values.firstWhere((s) => s.title == 'Recensement de Cluny');
    expect(ids.every((id) => st.tree.persons[id]!.citations.any((c) => c.sourceId == s.id)), isTrue);
    await screens.shoot(t, 'lot-fait');

    await tap(find.text('Ajouter'));
    await tap(find.text('Une profession'));
    await t.enterText(find.widgetWithText(TextField, 'Profession'), 'Vigneron');
    await screens.settle(t);
    await tap(find.text('Enregistrer'));
    expect(ids.every((id) => st.tree.persons[id]!.occupations.where((o) => o == 'Vigneron').length == 1), isTrue);

    await tap(find.text('Ajouter'));
    await tap(find.text('Une recherche à mener'));
    await t.enterText(find.widgetWithText(TextField, 'Que cherchez-vous ?'), 'Fiche au recensement');
    await screens.settle(t);
    await tap(find.text('Enregistrer'));
    expect(st.tree.research.where((r) => r.question == 'Fiche au recensement').length, n);
    st..undo()..undo()..undo();
    expect(identical(st.tree.roots, before.roots), isTrue, reason: 'chaque ajout s’annule d’un coup');
    await screens.settle(t);
    await tap(find.widgetWithText(Btn, 'Exporter'));
    await screens.shoot(t, 'lot-export');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('lieux : réunir deux écritures', (t) async {
    final st = await screens.start(t, const Size(1280, 900));
    final p = st.tree.persons.values.firstWhere((p) => p.birth?.place == 'Cluny, 71');
    st.edit('x', (e) => e.rec(p.id).child('BIRT')!.setText('PLAC', 'CLUNY'));
    await screens.settle(t);
    showValues(t.element(find.byType(Workspace)), st);
    await screens.settle(t);
    await screens.shoot(t, 'lieux');
    await t.tap(find.textContaining('Écritures proches'));
    await screens.settle(t);
    await t.tap(find.text('Tout cocher').first);
    await screens.settle(t);
    await screens.shoot(t, 'lieux-proches');
    await t.tap(find.text('Corriger 1 endroit'));
    await screens.settle(t);
    expect(st.tree.persons[p.id]!.birthPlace, 'Cluny, 71');
    await screens.shoot(t, 'lieux-fait');
    await t.tap(find.widgetWithText(Btn, 'Annuler'));
    await screens.settle(t);
    expect(st.tree.persons[p.id]!.birthPlace, 'CLUNY');
    await t.tap(find.text('Professions'));
    await screens.settle(t);
    await t.tap(find.byTooltip('Montrer ces personnes dans la Liste').first);
    await screens.settle(t);
    expect((st.view, st.highlight.isNotEmpty), (ViewKind.list, true));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('barre : choisir un dessin et y revenir', (t) async {
    final st = await screens.start(t, const Size(1280, 900));
    await screens.settle(t);
    await t.tap(find.byTooltip('Changer de dessin'));
    await screens.settle(t);
    await screens.shoot(t, 'barre-menu');
    await t.tap(find.text('Roue'));
    await screens.settle(t);
    expect(st.view, ViewKind.wheel);
    await t.tap(find.text('Carte'));
    await screens.settle(t);
    expect(st.view, ViewKind.map);
    await screens.shoot(t, 'barre-carte');
    await t.tap(find.text('Arbre'));
    await screens.settle(t);
    expect(st.view, ViewKind.wheel, reason: 'le dernier dessin revient');
    await t.tap(find.text('Cadre'));
    await screens.settle(t);
    expect(st.view, ViewKind.frame);
    await screens.shoot(t, 'barre-cadre');
    // Le journal n'est pas un dessin : l'export ne propose que les rapports.
    st.show(ViewKind.journal);
    await screens.settle(t);
    await t.tap(find.byTooltip('Exporter et imprimer'));
    await screens.settle(t);
    await screens.shoot(t, 'barre-export');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('journal : noter, faire avancer, citer', (t) async {
    final st = await screens.start(t, const Size(1380, 900));
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await screens.settle(t);
      await t.tap(f);
      await screens.settle(t);
    }

    st.show(ViewKind.journal);
    await screens.settle(t);
    await screens.shoot(t, 'journal');
    final n = st.tree.research.length;
    final p = st.tree.persons.values.firstWhere((p) => p.research.isEmpty && p.families.isEmpty && p.isDead && p.birth != null);
    st.select(p);
    await screens.settle(t);
    await tap(find.descendant(of: find.byType(PersonCard), matching: find.widgetWithText(Btn, 'Ajouter')));
    await tap(find.text('Recherche à noter'));
    await t.enterText(find.widgetWithText(TextField, 'Que cherchez-vous ?'), 'Acte de baptême');
    await t.enterText(find.widgetWithText(TextField, 'Registre, livre ou site'), 'Baptêmes de Cluny');
    await tap(find.widgetWithText(Btn, 'Trouvé').last);
    await screens.shoot(t, 'journal-saisie');
    await tap(find.text('Enregistrer'));
    expect(st.tree.research.length, n + 1);
    await screens.shoot(t, 'journal-fiche');
    await tap(find.descendant(of: find.byType(PersonCard), matching: find.byTooltip('En faire la source d’un fait')));
    await tap(find.textContaining('Naissance').last);
    await tap(find.text('Enregistrer'));
    final b = st.tree.persons[p.id]!.birth!;
    expect(b.citations.map((c) => st.tree.sources[c.sourceId]?.title), contains('Baptêmes de Cluny'));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('journal : « En vie après » garde une recherche sur un décès incertain', (t) async {
    final dir = Directory.systemTemp.createTempSync('filiation-journal');
    addTearDown(() => dir.deleteSync(recursive: true));
    const people = [('1905', 'Mort en 1905'), ('BET 1895 AND 1905', 'Mort dans l’intervalle'), ('', 'Décès à trouver'), ('1890', 'Mort trop tôt')];
    final file = File('${dir.path}/a.ged')
      ..writeAsStringSync(['0 HEAD', '1 CHAR UTF-8', for (final (i, (d, q)) in people.indexed) ...['0 @I$i@ INDI', '1 NAME A$i /B/', '1 BIRT', '2 DATE 1850', if (d.isNotEmpty) ...['1 DEAT', '2 DATE $d'], '1 _TODO $q', '2 STAT OPEN'], '0 TRLR'].join('\n'));
    final st = await screens.start(t, const Size(1280, 860), open: false);
    await t.runAsync(() => st.open(file.path));
    st.show(ViewKind.journal);
    await screens.settle(t);
    await t.tap(find.text('Filtrer'));
    await screens.settle(t);
    await t.enterText(find.widgetWithText(TextField, 'En vie après'), '1900');
    await screens.settle(t);
    for (final (i, (_, q)) in people.indexed) {
      expect(find.text(q), i < 3 ? findsOneWidget : findsNothing, reason: q);
    }
    await screens.shoot(t, 'journal-filtre');
    await t.enterText(find.widgetWithText(TextField, 'En vie après'), '');
    await t.enterText(find.widgetWithText(TextField, 'Nom ou référence'), 'ID_BXX_004');
    await screens.settle(t);
    for (final (i, (_, q)) in people.indexed) {
      expect(find.text(q), i == 3 ? findsOneWidget : findsNothing, reason: q);
    }
    await screens.shoot(t, 'journal-reference');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('fiche riche : famille en haut, faits repliés, recensements groupés', (t) async {
    final dir = Directory.systemTemp.createTempSync('filiation-fiche');
    addTearDown(() => dir.deleteSync(recursive: true));
    List<String> ev(String tag, String d, String pl) => ['1 $tag', '2 DATE $d', '2 PLAC $pl, 71', '2 SOUR Registre de $pl', '3 PAGE vue 112', '3 DATA', '4 TEXT Par devant nous, le $d.'];
    final file = File('${dir.path}/a.ged')
      ..writeAsStringSync([
        '0 HEAD', '1 CHAR UTF-8', //
        '0 @A@ INDI', '1 NAME Jean Baptiste Marie /Lavergne/', '1 SEX M', '1 FAMC @F0@', '1 FAMS @F1@', '1 FAMS @F2@', ...ev('BIRT', '12 MAR 1844', 'Cluny'), '2 ASSO @P@', '3 RELA witness',
        for (final y in [1851, 1856, 1861, 1866, 1872, 1876, 1881, 1886, 1891]) ...ev('CENS', '$y', y < 1870 ? 'Cluny' : 'Tournus'),
        '1 OCCU Tonnelier', '2 DATE 1866', '1 OCCU Négociant en vins', '2 DATE 1881', ...ev('DEAT', '4 NOV 1899', 'Tournus'), '1 NOTE ${'Un carnet de comptes est resté dans la famille. ' * 8}', '1 _TODO Contrat de mariage', '2 STAT OPEN',
        '0 @P@ INDI', '1 NAME Pierre /Lavergne/', '1 SEX M', '1 FAMS @F0@', '0 @M@ INDI', '1 NAME Anne /Sabatier/', '1 SEX F', '1 FAMS @F0@',
        '0 @W1@ INDI', '1 NAME Louise /Mercadier/', '1 SEX F', '1 FAMS @F1@', '0 @W2@ INDI', '1 NAME Rose /Thibault/', '1 SEX F', '1 FAMS @F2@',
        for (var i = 1; i <= 7; i++) ...['0 @K$i@ INDI', '1 NAME Enfant$i /Lavergne/', '1 BIRT', '2 DATE ${1867 + i * 2}', '1 FAMC @F${i < 4 ? 1 : 2}@'],
        '0 @F0@ FAM', '1 HUSB @P@', '1 WIFE @M@', '1 CHIL @A@', '0 @F1@ FAM', '1 HUSB @A@', '1 WIFE @W1@', ...ev('MARR', '8 MAY 1868', 'Cluny'), for (var i = 1; i < 4; i++) '1 CHIL @K$i@',
        '0 @F2@ FAM', '1 HUSB @A@', '1 WIFE @W2@', ...ev('MARR', '3 FEB 1875', 'Tournus'), for (var i = 4; i < 8; i++) '1 CHIL @K$i@', '0 TRLR'
      ].join('\n'));
    final st = await screens.start(t, const Size(1280, 1500), open: false);
    await t.runAsync(() => st.open(file.path));
    st.select(st.tree.persons['A']);
    await screens.settle(t);
    await screens.shoot(t, 'fiche-riche');
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await screens.settle(t);
      await t.tap(f);
      await screens.settle(t);
    }

    Finder card(String s) => find.descendant(of: find.byType(PersonCard), matching: find.text(s));
    double y(Finder f) => t.getTopLeft(f.first).dy;
    expect(y(card('Pierre Lavergne')), lessThan(y(card('Vie'))), reason: 'les parents avant la vie');
    expect(y(card('Décès')), lessThan(1500), reason: 'toute la vie tient à l’écran');
    expect(find.textContaining('Par devant nous'), findsNothing);
    expect(card('1851 à 1891, Cluny puis Tournus'), findsOneWidget);
    expect(card('Recensement'), findsNothing);
    // Un fait s'ouvre, montre sa preuve, puis mène à sa modification.
    await tap(card('Naissance'));
    expect(find.textContaining('Par devant nous'), findsOneWidget);
    expect(find.descendant(of: find.byType(PersonCard), matching: find.textContaining('Cluny, 71')), findsOneWidget);
    await screens.shoot(t, 'fiche-riche-ouverte');
    await tap(card('Modifier ce fait'));
    expect(find.byType(AlertDialog), findsOneWidget);
    await tap(find.text('Annuler'));
    await tap(card('Naissance'));
    await tap(card('9 recensements'));
    expect(card('1856'), findsOneWidget);
    await tap(card('1856'));
    expect(find.textContaining('Par devant nous'), findsOneWidget);
    await screens.shoot(t, 'fiche-riche-groupe');
    // Une rubrique ouverte le reste sur les autres fiches.
    await tap(card('Chercher en ligne'));
    expect(find.text('Geneanet'), findsOneWidget);
    await screens.shoot(t, 'fiche-riche-bas');
    st.select(st.tree.persons['P']);
    await screens.settle(t);
    expect(find.text('Geneanet'), findsOneWidget);
    await tap(card('Chercher en ligne'));
    expect(find.text('Geneanet'), findsNothing);
    await screens.shoot(t, 'fiche-courte');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('assistant : réglage et relecture', (t) async {
    final st = await screens.start(t, const Size(1280, 900));
    final p = st.tree.persons.values.firstWhere((p) => p.isDead && p.birthDate?.exact == false && p.birthPlace != null);
    st.assistant.propose('fact', p.id, {
      'tag': 'BIRT', 'date': '12 March 1874', 'place': 'Cluny, 71', //
      'source': {'title': 'État civil de Cluny', 'page': 'vue 12', 'url': 'https://archives.exemple.fr/ark:/123/acte-12', 'reliability': 3, 'transcription': 'L’an mil huit cent soixante-quatorze, le douze mars…'}
    }, 'L’acte porte le jour exact et les deux parents déjà saisis.', 'Claude');
    st.assistant.propose('research', p.id, {'question': 'Contrat de mariage', 'state': 'todo', 'repository': 'Archives départementales'}, 'Le mariage est daté sans source.', 'Claude');
    await screens.settle(t);
    await screens.shoot(t, 'assistant-bandeau');
    await t.tap(find.text('Relire'));
    await screens.settle(t);
    await screens.shoot(t, 'assistant-relecture');
    await t.tap(find.text('Accepter').first);
    await screens.settle(t);
    expect(st.tree.persons[p.id]!.birthDate!.gedcom, '12 MAR 1874');
    await t.tap(find.text('Refuser').first);
    await screens.settle(t);
    expect(find.textContaining('Tout est relu'), findsOneWidget);
    await t.tap(find.text('Fermer'));
    await screens.settle(t);
    showAssistant(t.element(find.byType(Workspace)), st);
    await screens.settle(t);
    await screens.shoot(t, 'assistant-reglage');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('assistant : une famille proposée se relit et s’accepte ensemble', (t) async {
    final st = await screens.start(t, const Size(1280, 900));
    final p = st.tree.persons.values.firstWhere((p) => p.isDead && p.parents.isEmpty && p.birthYear != null);
    const src = {'title': 'Mariages de Cluny', 'page': 'vue 48', 'reliability': 3};
    final f = st.assistant.propose('person', p.id, {'given': 'Anselme', 'surname': p.surname, 'sex': 'M', 'birth_date': 'about ${p.birthYear! - 28}', 'birth_place': 'Cluny, 71', 'occupation': 'Meunier', 'relation': 'parent', 'relative': p.id, 'source': src}, 'L’acte de mariage nomme le père.', 'Claude');
    st.assistant.propose('person', f.id, {'given': 'Ursule', 'surname': 'Pommerol', 'sex': 'F', 'relation': 'partner', 'relative': f.id, 'marriage_date': 'before ${p.birthYear}', 'source': src}, 'Citée comme épouse.', 'Claude');
    await screens.settle(t);
    await t.tap(find.text('Relire'));
    await screens.settle(t);
    await screens.shoot(t, 'assistant-famille');
    await t.ensureVisible(find.text('Accepter les 2 ensemble'));
    await screens.settle(t);
    await screens.shoot(t, 'assistant-famille-bas');
    await t.tap(find.text('Accepter les 2 ensemble'));
    await screens.settle(t);
    final father = st.tree.persons[p.id]!.parents.single;
    expect((father.firstName, father.partners.single.name), ('Anselme', 'Ursule Pommerol'));
    expect(find.textContaining('Tout est relu'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('filiation : adopter, choisir la lignée, annuler', (t) async {
    final st = await screens.start(t, const Size(1280, 1000));
    final before = writeGedcom(st.tree.roots), id = st.root.id, father = st.root.father!.id;
    Person me() => st.tree.persons[id]!;
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await screens.settle(t);
      await t.tap(f);
      await screens.settle(t);
    }

    st.edit('adoption', (e) => adoptBy(e, id, e.person(given: 'Rose', surname: 'Adoptante', sex: 'F')));
    st.select(me());
    await screens.settle(t);
    expect(me().mother!.name, isNot(contains('Adoptante')), reason: 'la lignée de naissance reste suivie');
    expect(find.text('mère adoptive'), findsOneWidget);
    expect(find.text('père de naissance'), findsOneWidget);
    await t.ensureVisible(find.text('Suivre cette lignée'));
    await screens.settle(t);
    await screens.shoot(t, 'filiation-fiche');
    await tap(find.text('Suivre cette lignée'));
    expect(me().mother!.name, 'Rose Adoptante');
    expect(st.sosa[me().mother], BigInt.from(3));
    expect(st.sosa[st.tree.persons[father]], isNull);
    await tap(find.text('Suivre cette lignée'));
    expect(me().father!.id, father);

    editBonds(t.element(find.byType(Workspace)), st, me());
    await screens.settle(t);
    await tap(find.text('Par remariage').first);
    await tap(find.text('Enfant naturel'));
    await screens.shoot(t, 'filiation-saisie');
    await tap(find.text('Enregistrer'));
    expect(me().bondWith(st.tree.persons[father]!), Bond.step);
    expect(me().father, isNull, reason: 'un beau-père n’est pas un ancêtre');
    expect(me().status(BirthStatus.natural), isTrue);
    st.undo();
    st.select(null);
    await screens.settle(t);
    await screens.shoot(t, 'filiation-fil');
    st.show(ViewKind.relations);
    await screens.settle(t);
    await screens.shoot(t, 'filiation-relations');
    for (var i = 0; i < 3; i++) {
      st.undo();
    }
    expect(writeGedcom(st.tree.roots), before);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('témoins : saisir, relier une fiche, retirer, annuler', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    final f = st.root.parentFamilies.first, other = st.root.father!.father!;
    int count() => st.tree.families[f.id]!.witnesses(st.tree.families[f.id]!.marriage).length;
    void open() => editEvent(t.element(find.byType(Workspace)), st, st.tree.families[f.id]!, st.tree.families[f.id]!.marriage);
    final n = count(), undone = writeGedcom(st.tree.roots);
    Finder names() => find.widgetWithText(TextField, 'Nom');

    open();
    await screens.settle(t);
    await t.ensureVisible(find.text('Ajouter un témoin'));
    await t.tap(find.text('Ajouter un témoin'));
    await screens.settle(t);
    await t.enterText(names().last, 'Paul Costes');
    await t.ensureVisible(find.text('Ajouter un témoin'));
    await t.tap(find.text('Ajouter un témoin'));
    await screens.settle(t);
    await t.enterText(names().last, other.name);
    await screens.settle(t);
    await t.tap(find.descendant(of: find.byType(OptionList), matching: find.textContaining(other.name)).first);
    await screens.settle(t);
    expect(find.textContaining('Relié à sa fiche'), findsWidgets);
    await screens.shoot(t, 'temoins-saisie');
    await t.tap(find.text('Enregistrer'));
    await screens.settle(t);
    expect(count(), n + 2);
    expect(st.tree.persons[other.id]!.appearances.map((a) => a.$1.id), contains(f.id));
    st.select(st.tree.persons[other.id]);
    await screens.settle(t);
    await t.scrollUntilVisible(find.textContaining('Présent dans les actes'), 200, scrollable: find.byType(Scrollable).last);
    await t.ensureVisible(find.textContaining('Présent dans les actes'));
    await screens.settle(t);
    await screens.shoot(t, 'temoins-fiche');

    // Rouvrir et enregistrer sans rien changer ne touche pas au fichier.
    final same = writeGedcom(st.tree.roots);
    open();
    await screens.settle(t);
    await t.tap(find.text('Enregistrer'));
    await screens.settle(t);
    expect(writeGedcom(st.tree.roots), same);

    open();
    await screens.settle(t);
    await t.ensureVisible(find.byTooltip('Retirer de l’acte').last);
    await t.tap(find.byTooltip('Retirer de l’acte').last);
    await screens.settle(t);
    await t.tap(find.text('Enregistrer'));
    await screens.settle(t);
    expect(count(), n + 1);
    for (var i = 0; i < 3; i++) {
      st.undo();
    }
    expect(writeGedcom(st.tree.roots), undone);

    final p = st.tree.persons.values.firstWhere((p) => p.company.length > 2);
    st.center(p);
    st.show(ViewKind.relations);
    await screens.settle(t);
    await screens.shoot(t, 'temoins-relations');
    st.select(p);
    await screens.settle(t);
    await screens.shoot(t, 'temoins-acte');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('anomalies : sélection et décès sans date', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    st.edit('essai', (e) {
      for (var i = 0; i < 6; i++) {
        e.rec(e.person(given: 'Essai$i', surname: 'Ancien', sex: 'F')).add('BIRT').add('DATE', '${1800 + 7 * i}');
      }
    });
    st.show(ViewKind.checks);
    await screens.settle(t);
    int old() => st.issues.where((i) => i.rule == Rule.noDeath).length;
    final start = old();
    expect(start, greaterThanOrEqualTo(6));
    expect(find.byType(ChecksView), findsOneWidget);
    await t.tap(find.textContaining('Encore en vie à plus de 110 ans  '));
    await screens.settle(t);

    // Un clic sur la ligne.
    final alive = {for (final p in st.tree.persons.values) if (!p.isDead) p.id};
    await t.tap(find.textContaining(RegExp(r'^\+  Décédée? sans date$')).first);
    await screens.settle(t);
    expect(old(), start - 1);
    final done = st.tree.persons.values.where((p) => alive.contains(p.id) && p.isDead).single;
    expect(done.death!.node.value, 'Y');

    // Une plage avec Maj, puis l'action groupée et son annulation.
    final boxes = find.descendant(of: find.byType(ListView), matching: find.byIcon(Icons.check_box_outline_blank));
    await t.tap(boxes.first);
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.tap(boxes.at(1));
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await screens.settle(t);
    await screens.shoot(t, 'anomalies-selection');
    await t.tap(find.textContaining('+  Décédés sans date (3)'));
    await screens.settle(t);
    expect(old(), start - 4);
    st.undo();
    expect(old(), start - 1);
    await screens.settle(t);

    // Toutes catégories : l'action de décès ne vise que les plus de 110 ans.
    await t.tap(find.textContaining('Tout  '));
    await screens.settle(t);
    await t.tap(find.text('Tout sélectionner'));
    await screens.settle(t);
    await screens.shoot(t, 'anomalies-tout');
    expect(find.text('+  Décédés sans date (${start - 1})'), findsOneWidget);
    final open = st.issues.length;
    await t.tap(find.text('Marquer vérifiées'));
    await screens.settle(t);
    expect(st.issues.where((i) => st.accepted.contains(i.key)).length, open);
  });

  testWidgets('recherche en ligne : toujours visible, sauf personne peut-être en vie', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    final all = st.tree.persons.values.where((p) => p.surname.isNotEmpty);
    final dead = all.firstWhere((p) => !p.maybeLiving && p.isDead), alive = all.firstWhere((p) => p.maybeLiving);
    st.select(dead);
    await screens.settle(t);
    expect(find.text('Chercher en ligne'), findsOneWidget);
    if (find.text('Geneanet').evaluate().isEmpty) {
      await t.ensureVisible(find.text('Chercher en ligne'));
      await screens.settle(t);
      await t.tap(find.text('Chercher en ligne'));
      await screens.settle(t);
    }
    await screens.shoot(t, 'fiche-liens');
    expect(find.text('Geneanet'), findsOneWidget);
    st.select(alive);
    await screens.settle(t);
    await screens.shoot(t, 'fiche-liens-vivant');
    expect(find.text('Chercher en ligne'), findsOneWidget);
    expect(find.text('Geneanet'), findsNothing);
    st.edit('décès', (e) => e.dead(alive.id));
    await screens.settle(t);
    expect(find.text('Geneanet'), findsOneWidget);
  });

  testWidgets('chiffres filtrés', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    final total = st.tree.persons.length;
    await t.tap(find.text('Chiffres'));
    await screens.settle(t);
    await t.tap(find.text('Filtrer les chiffres'));
    await screens.settle(t);
    await t.tap(find.text('Femmes'));
    await screens.settle(t);
    await screens.shoot(t, 'chiffres-filtres');
    final women = st.tree.persons.values.where((p) => p.sex == 'F').toSet();
    expect(st.matching, women);
    expect(find.text('${women.length}'), findsWidgets);
    expect(find.text('sur $total personnes'), findsOneWidget);
    expect(find.text('L’arbre est-il complet ?'), findsNothing);
    await t.tap(find.text('Replier les filtres'));
    await screens.settle(t);
    await screens.shoot(t, 'chiffres-replies');

    // Une barre se combine au filtre, puis le rend intact.
    final row = find.textContaining(RegExp(r'^\d{4}-\d{4}$')).first;
    await t.ensureVisible(row);
    await screens.settle(t);
    await t.tap(row);
    await screens.settle(t);
    expect(st.highlight.length, lessThan(women.length));
    expect(st.highlight.every((p) => p.sex == 'F'), isTrue);
    expect(st.matching, women);
    await t.tap(row);
    await screens.settle(t);
    expect(st.highlight, women);

    // Le filtre suit l'arbre modifié, et une recherche sans résultat le dit.
    st.edit('essai', (e) => e.person(given: 'Nouvelle', surname: 'Venue', sex: 'F'));
    await screens.settle(t);
    expect(st.matching!.length, women.length + 1);
    st.filter.surname = 'zzzz';
    st.applyFilter();
    await screens.settle(t);
    expect(find.text('Personne ne correspond à ces critères.'), findsOneWidget);
    await t.tap(find.text('Effacer les critères'));
    await screens.settle(t);
    expect(st.matching, isNull);
    expect(find.text('L’arbre est-il complet ?'), findsOneWidget);
  });

  testWidgets('mise à jour : un message, puis le bandeau en arrière-plan', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    final u = st.updater;
    Future<void> at(UpdateStep step, {bool? asking}) async {
      u.step = step;
      u.asking = asking ?? u.asking;
      st.touch();
      u.notifyListeners(); // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      // La barre de progression tourne sans fin : pas d'attente du repos.
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    u.release = Release('9.9.9', Uri.parse('https://github.com/Methode-dev/Filiation/releases'), null, null, 'abc', summary: 'Un nouveau dessin de l’arbre, et des recherches plus rapides.');

    // Une autre fenêtre est ouverte : le message attend sa fermeture.
    showUpdates(t.element(find.byType(Workspace)), st);
    await at(UpdateStep.available, asking: true);
    expect(find.text('Filiation 9.9.9 est disponible'), findsNothing);
    await t.tap(find.text('Fermer'));
    await at(UpdateStep.available);
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Filiation 9.9.9 est disponible'), findsOneWidget);
    await screens.shoot(t, 'maj-available');
    // Un clic à côté ne le ferme pas.
    await t.tapAt(const Offset(5, 5));
    await at(UpdateStep.available);
    expect(find.byType(AlertDialog), findsOneWidget);

    u.progress = .4;
    for (final (step, text) in [(UpdateStep.downloading, 'Mise à jour en cours'), (UpdateStep.ready, 'Filiation 9.9.9 est prête'), (UpdateStep.failed, 'La mise à jour a échoué')]) {
      await at(step);
      expect(find.text(text), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      await screens.shoot(t, 'maj-${step.name}');
    }

    // En arrière-plan, le bandeau prend la suite.
    await at(UpdateStep.downloading);
    await t.tap(find.text('Continuer en arrière-plan'));
    await at(UpdateStep.downloading);
    expect(find.byType(AlertDialog), findsNothing);
    expect(u.asking, isFalse);
    expect(find.textContaining('40 %'), findsOneWidget);
    await at(UpdateStep.ready);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Redémarrer maintenant'), findsOneWidget);
    await screens.shoot(t, 'maj-bandeau');

    // « Plus tard » referme tout jusqu'au prochain lancement.
    await at(UpdateStep.available, asking: true);
    await t.tap(find.text('Plus tard'));
    await at(UpdateStep.none);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('9.9.9'), findsNothing);
  });

  testWidgets('assistant : corriger et retirer se relisent, rien ne part sans accord', (t) async {
    final st = await screens.start(t, const Size(1280, 900));
    final p = st.tree.persons.values.firstWhere((p) => !p.maybeLiving && p.birth?.place != null && p.children.isNotEmpty && p.parents.isNotEmpty && p != st.root);
    final b = p.birth!, n = st.tree.persons.length;
    st.assistant
      ..propose('change', p.id, {'op': 'fact', 'fact': factKey(p, b), 'was': flatNode(b.node), 'date': '3 March 1801', 'clear': ['place']}, 'L’acte donne le 3 mars.', 'Claude')
      ..propose('change', p.id, {'op': 'remove', 'what': 'person', 'was': stamp(p)}, 'Fiche saisie deux fois.', 'Claude');
    showProposals(t.element(find.byType(Workspace)), st);
    await screens.settle(t);
    await screens.shoot(t, 'relecture-modifier-retirer');
    expect(find.textContaining('Actuellement'), findsWidgets);
    await t.scrollUntilVisible(find.text('Garder'), 200, scrollable: find.descendant(of: find.byType(AlertDialog), matching: find.byType(Scrollable)).first);
    await screens.settle(t);
    await screens.shoot(t, 'relecture-retirer');
    await t.tap(find.text('Garder'));
    await screens.settle(t);
    expect(st.tree.persons.length, n);
    await t.tap(find.text('Accepter'));
    await screens.settle(t);
    expect((st.tree.persons[p.id]!.birth!.node.text('DATE'), st.tree.persons[p.id]!.birth!.place), ('3 MAR 1801', null));
    expect(find.textContaining('Tout est relu'), findsOneWidget);
  });

  testWidgets('relecture : la suivante prend la place, celles ignorées restent au-dessus', (t) async {
    final st = await screens.start(t, const Size(1280, 900)), a = st.assistant;
    final who = st.tree.persons.values.where((p) => !p.maybeLiving && p.event('RESI') == null).take(9).toList();
    for (final (i, p) in who.indexed) {
      a.propose('fact', p.id, {'tag': 'RESI', 'date': '${1850 + i}', 'place': 'Cluny, 71', 'note': 'Ligne. ' * (i.isEven ? 90 : 5), 'source': {'title': 'Recensement'}}, 'Lu.', 'Claude');
    }
    final l = [...a.waiting];
    showProposals(t.element(find.byType(Workspace)), st);
    await screens.settle(t);
    final list = find.descendant(of: find.descendant(of: find.byType(AlertDialog), matching: find.byType(ListView)), matching: find.byType(Scrollable)).first;
    double top(Proposal x) => t.getTopLeft(find.text(x.id)).dy - t.getTopLeft(list).dy;
    Future<void> press(Proposal x, String label) async {
      await t.scrollUntilVisible(find.text(x.id), 120, scrollable: list);
      final card = find.ancestor(of: find.text(x.id), matching: find.byType(Container)).first, b = find.descendant(of: card, matching: find.text(label));
      await t.ensureVisible(b);
      await screens.settle(t);
      await t.tap(b);
      await screens.settle(t);
    }

    // La première est laissée de côté : on revient toujours à la suivante.
    await press(l[1], 'Refuser');
    expect(top(l[2]), inInclusiveRange(0, 40));
    await screens.shoot(t, 'relecture-suivante');
    await press(l[2], 'Accepter');
    expect(top(l[3]), inInclusiveRange(0, 40));
    await press(l[4], 'Accepter');
    expect(top(l[5]), inInclusiveRange(0, 40));
    expect(a.waiting, [l[0], l[3], l[5], l[6], l[7], l[8]]);
    // Après la dernière, on reste en bas.
    await press(l[8], 'Refuser');
    expect(find.text(l[7].id), findsOneWidget);
    expect(find.text(l[0].id), findsNothing);
    // Retrouver une proposition déjà relue.
    await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)).first, l[2].id.toLowerCase());
    await screens.settle(t);
    expect(find.text('Déjà acceptée.'), findsOneWidget);
    expect(find.text('Accepter'), findsNothing);
    await screens.shoot(t, 'relecture-reference');
  });

  testWidgets('références : la recherche mène à la fiche et à la proposition', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    final p = st.tree.persons.values.firstWhere((p) => !p.maybeLiving && p != st.root), x = st.assistant.propose('fact', p.id, {'tag': 'BIRT', 'date': '1801'}, 'Lu.', 'Claude');
    await screens.settle(t);
    final box = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Nom, lieu ou référence');
    await t.enterText(box, 'p_n_1');
    await screens.settle(t);
    await screens.shoot(t, 'recherche-proposition');
    await t.tap(find.textContaining(x.id).last);
    await screens.settle(t);
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.tap(find.text('Voir la fiche'));
    await screens.settle(t);
    expect(st.selected, p);
    expect(find.text(p.ref), findsOneWidget);
    await screens.shoot(t, 'fiche-reference');
    st.select(null);
    await screens.settle(t);
    await t.enterText(box, p.ref);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await screens.settle(t);
    expect(st.selected, p);
    st.show(ViewKind.list);
    await screens.settle(t);
    await screens.shoot(t, 'liste-reference');
  });

  testWidgets('venir d’Heredis : choisir, contrôler, enregistrer', (t) async {
    final dir = Directory.systemTemp.createTempSync('filiation-reprise');
    addTearDown(() => dir.deleteSync(recursive: true));
    final st = await screens.start(t, const Size(1280, 860), open: false);
    st.setLook(defaultLook);
    await screens.settle(t);
    await t.tap(find.text('Venir d’un autre logiciel'));
    await screens.settle(t);
    await screens.shoot(t, 'reprise-choix');
    await t.tap(find.text('Fermer'));
    await screens.settle(t);

    final c = t.element(find.byType(Home));
    showImport(c, st, from: '${dir.path}/Famille.gwa');
    await screens.settle(t);
    expect(find.textContaining('Exportez votre généalogie en GEDCOM'), findsOneWidget);
    await t.tap(find.text('Fermer'));
    await screens.settle(t);

    final path = await t.runAsync(() async => writeSample(dir));
    showImport(c, st, from: path);
    for (var i = 0; i < 60 && find.text('Votre arbre Heredis est lu').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump();
    }
    expect(find.text('Votre arbre Heredis est lu'), findsOneWidget);
    await screens.settle(t);
    await screens.shoot(t, 'reprise-bilan');
    Navigator.of(c, rootNavigator: true).pop();
    await screens.settle(t);

    final got = readHeredis(path!), file = '${dir.path}/Morel.ged';
    unawaited(st.adopt(file, got));
    for (var i = 0; i < 60 && !st.isOpen; i++) {
      await screens.settle(t);
    }
    expect((st.path, st.root.name), (file, 'Cadet MOREL'));
    expect(st.mediaPath(st.tree.persons['I10']!.media.first), endsWith('portrait.jpg'));
    await screens.settle(t);
    await screens.shoot(t, 'reprise-ouvert');
  }, skip: !hasSqlite);

  testWidgets('premier lancement : le thème se choisit avant d’entrer', (t) async {
    final dir = Directory.systemTemp.createTempSync('filiation-theme');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/reglages.json');
    await screens.start(t, const Size(1000, 760), open: false);
    // Quitter sans choisir repose la question.
    expect(AppState(Prefs(file)).mustChooseLook, isTrue);
    final st = AppState(Prefs(file));
    isFrench = true;
    expect(st.mustChooseLook, isTrue);
    expect(C.look.id, 'lin');
    await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: FiliationApp(st, key: UniqueKey())));
    await screens.settle(t);
    expect(find.text('Ouvrir un fichier GEDCOM'), findsNothing);
    await screens.shoot(t, 'premier-lin');
    await t.tap(find.text('Nuit'));
    await screens.settle(t);
    await screens.shoot(t, 'premier-nuit');
    expect(st.mustChooseLook, isTrue, reason: 'essayer n’est pas choisir');
    await t.tap(find.text('Continuer avec « Nuit »'));
    await screens.settle(t);
    expect(find.text('Ouvrir un fichier GEDCOM'), findsOneWidget);
    final again = AppState(Prefs(file));
    expect(again.mustChooseLook, isFalse);
    expect(C.look.id, 'nuit');

    // Déjà installé avant ce choix : rien ne change.
    file.writeAsStringSync('{"recents":[]}');
    expect(AppState(Prefs(file)).mustChooseLook, isFalse);
    expect(C.look.id, 'fil');
    st.setLook(defaultLook);
  });

  testWidgets('premier arbre d’un débutant : les premiers gestes, une seule fois', (t) async {
    final dir = Directory.systemTemp.createTempSync('filiation debutant ');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/reglages.json');
    expect(mustGreet(Prefs(file), null, known: false), isTrue);
    expect(mustGreet(Prefs(file), appVersion, known: true), isTrue, reason: 'pas encore montrés');
    final st = await screens.start(t, const Size(1280, 860), open: false);
    await screens.shoot(t, 'accueil-debutant');
    expect(find.textContaining('Vous découvrez Filiation'), findsOneWidget);
    st.greet = true;
    await t.runAsync(st.openExample);
    await screens.settle(t);
    await screens.shoot(t, 'premiers-pas');
    expect(find.text('Cliquez sur une personne'), findsOneWidget);
    expect(st.prefs.data['premiers-pas'], isTrue);
    await t.tap(find.text('Commencer'));
    await screens.settle(t);
    expect(find.byType(AlertDialog), findsNothing);
    // Ensuite, seulement à la demande.
    await t.runAsync(st.openExample);
    await screens.settle(t);
    expect(find.byType(AlertDialog), findsNothing);
    await t.tap(find.byIcon(Icons.menu));
    await screens.settle(t);
    await t.tap(find.text('Premiers pas'));
    await screens.settle(t);
    expect(find.text('Ajoutez un parent'), findsOneWidget);
    await t.tap(find.text('Commencer'));
    await screens.settle(t);
    // À l'accueil aussi, même quand des arbres ont déjà été ouverts.
    st.prefs.opened('${dir.path}/arbre.ged');
    st.close();
    await screens.settle(t);
    await screens.shoot(t, 'accueil-habitue');
    expect(find.textContaining('Vous découvrez Filiation'), findsNothing);
    await t.tap(find.text('Premiers pas'));
    await screens.settle(t);
    await screens.shoot(t, 'premiers-pas-accueil');
    expect(find.text('Rien à enregistrer'), findsOneWidget);
    expect(find.textContaining('inventée'), findsNothing);
    await t.tap(find.text('Fermer'));
    await screens.settle(t);
    // Une personne qui se servait déjà de Filiation ne les voit pas.
    for (final seen in ['0.11.0', null]) {
      final p = Prefs(null);
      expect(mustGreet(p, seen, known: true), isFalse);
      expect(p.data['premiers-pas'], isTrue);
    }
  });

  testWidgets('premier lancement, petite fenêtre', (t) async {
    final dir = Directory.systemTemp.createTempSync('filiation-theme');
    addTearDown(() => dir.deleteSync(recursive: true));
    await screens.start(t, const Size(560, 480), open: false);
    final st = AppState(Prefs(File('${dir.path}/reglages.json')));
    isFrench = false;
    await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: FiliationApp(st, key: UniqueKey())));
    await screens.settle(t);
    await screens.shoot(t, 'premier-petit');
    st.setLook(defaultLook);
    await screens.settle(t);
  });

  testWidgets('thèmes : choix, application immédiate', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    final c = t.element(find.byType(Workspace));
    showCustomize(c, st, Custom.theme);
    await screens.settle(t);
    for (final l in builtInLooks) {
      await t.tap(find.text(lookName(l)));
      await screens.settle(t);
      expect(C.look, l);
      await screens.shoot(t, 'theme-${l.id}');
    }
    Navigator.of(c, rootNavigator: true).pop();
    for (final l in builtInLooks) {
      st.setLook(l);
      for (final v in [ViewKind.thread, ViewKind.up, ViewKind.wheel, ViewKind.time, ViewKind.map, ViewKind.checks]) {
        st.show(v);
        st.select(v == ViewKind.thread || v == ViewKind.up ? st.root.father!.father : null);
        await screens.settle(t);
        await screens.shoot(t, 'theme-${l.id}-${v.name}');
      }
    }
    st.setLook(defaultLook);
  });

  testWidgets('thème automatique : suit l’ordinateur, avec un thème pour chaque mode', (t) async {
    final dir = Directory.systemTemp.createTempSync('filiation-theme');
    addTearDown(() => dir.deleteSync(recursive: true));
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final file = File('${dir.path}/reglages.json')..writeAsStringSync('{"theme":"sepia"}');
    Future<void> system(Brightness b) async {
      t.platformDispatcher.platformBrightnessTestValue = b;
      await screens.settle(t);
    }

    await screens.start(t, const Size(1280, 860), open: false);
    await system(Brightness.light);
    final st = AppState(Prefs(file));
    isFrench = true;
    await t.runAsync(st.openExample);
    await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: FiliationApp(st, key: UniqueKey())));
    await screens.settle(t);
    // Éteint au départ : l'ordinateur ne change rien.
    await system(Brightness.dark);
    expect(C.look.id, 'sepia');
    await system(Brightness.light);

    showCustomize(t.element(find.byType(Workspace)), st, Custom.theme);
    await screens.settle(t);
    await t.tap(find.text('Suivre l’ordinateur'));
    await screens.settle(t);
    expect([C.look.id, st.lookFor(dark: false).id, st.lookFor(dark: true).id], ['sepia', 'sepia', 'nuit'], reason: 'l’affichage ne saute pas');
    await screens.shoot(t, 'theme-auto-clair');
    await t.tap(find.byKey(const ValueKey('bordeaux-sombre')));
    await screens.settle(t);
    expect(C.look.id, 'sepia', reason: 'le mode sombre n’est pas affiché');
    await system(Brightness.dark);
    expect(C.look.id, 'bordeaux');
    await screens.shoot(t, 'theme-auto-sombre');
    await t.tap(find.byKey(const ValueKey('lin-clair')));
    await system(Brightness.light);
    expect(C.look.id, 'lin');

    // Un thème importé prend la place qui lui va ; retiré, il la rend.
    final mine = st.importLook(builtInLooks.first.toJson(as: 'Mes soirées'));
    expect([C.look.id, st.lookFor(dark: true).id], ['lin', mine.id]);
    st.removeLook(mine);
    expect(st.lookFor(dark: true).id, 'nuit');
    st.setLookFor(builtInLooks.firstWhere((l) => l.id == 'bordeaux'), dark: true);

    // Retenu d'un démarrage à l'autre, dans le mode du moment.
    await system(Brightness.dark);
    final again = AppState(Prefs(file));
    isFrench = true;
    await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: FiliationApp(again, key: UniqueKey())));
    await screens.settle(t);
    expect([again.autoLook, C.look.id], [true, 'bordeaux']);
    // Éteint, le thème affiché reste.
    again.setAutoLook(false);
    await system(Brightness.light);
    expect([C.look.id, AppState(Prefs(file)).autoLook], ['bordeaux', false]);
    again.setLook(defaultLook);
    await screens.settle(t);
  });

  testWidgets('premier lancement : suivre l’ordinateur', (t) async {
    final dir = Directory.systemTemp.createTempSync('filiation-theme');
    addTearDown(() => dir.deleteSync(recursive: true));
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await screens.start(t, const Size(1000, 760), open: false);
    final st = AppState(Prefs(File('${dir.path}/reglages.json')));
    isFrench = true;
    await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: FiliationApp(st, key: UniqueKey())));
    await screens.settle(t);
    final b = find.text('Ou suivre le mode clair ou sombre de l’ordinateur');
    await t.ensureVisible(b);
    await screens.settle(t);
    await screens.shoot(t, 'premier-auto');
    await t.tap(b);
    await screens.settle(t);
    expect(find.text('Ouvrir un fichier GEDCOM'), findsOneWidget);
    expect([C.look.id, st.lookFor(dark: false).id, st.mustChooseLook], ['nuit', 'lin', false]);
    st.setLook(defaultLook);
    await screens.settle(t);
  });

  testWidgets('cadre : le bouton ouvre l’export de l’image encadrée', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    st.show(ViewKind.frame);
    await screens.settle(t);
    await screens.shoot(t, 'cadre-panneau');
    await t.tap(find.text('Exporter l’image'));
    await screens.settle(t);
    await screens.shoot(t, 'cadre-export');
    expect(find.text('La vue Cadre, en grand'), findsOneWidget);
    expect(find.text('Avec le cadre dessiné'), findsOneWidget);
    expect(find.text('PNG'), findsOneWidget);
    final image = await t.runAsync(() => t.state<FrameViewState>(find.byType(FrameView, skipOffstage: false)).render(1200, framed: true));
    expect(max(image!.width, image.height), 1200);
    image.dispose();
  });

  testWidgets('un document se retire de la fiche, et revient', (t) async {
    final dir = Directory.systemTemp.createTempSync('filiation doc ');
    addTearDown(() => dir.deleteSync(recursive: true));
    final st = await screens.start(t, const Size(1280, 860));
    await t.runAsync(() async {
      final pdf = File('${dir.path}/acte.pdf')..writeAsStringSync('%PDF');
      await st.saveAs('${dir.path}/arbre.ged');
      await st.addMedia(st.root.id, [pdf.path]);
    });
    st.select(st.root);
    await screens.settle(t);
    await t.ensureVisible(find.byIcon(Icons.description_outlined));
    await screens.settle(t);
    await t.tap(find.byIcon(Icons.description_outlined));
    await screens.settle(t);
    await screens.shoot(t, 'document');
    await t.tap(find.text('Retirer de la fiche'));
    await screens.settle(t);
    expect(st.root.media, isEmpty);
    expect(File('${dir.path}/arbre - médias/acte.pdf').existsSync(), isTrue);
    await t.tap(find.text('Annuler'));
    await screens.settle(t);
    expect(st.root.media.length, 1);
    final c = t.element(find.byType(Workspace));
    showMediaPlaces(c, st);
    await screens.settle(t);
    await screens.shoot(t, 'medias');
    expect(find.textContaining('1 fichier retrouvé, 0 introuvable'), findsOneWidget);
    Navigator.of(c, rootNavigator: true).pop();
    showNews(c, news.take(1).toList());
    await screens.settle(t);
    await screens.shoot(t, 'nouveautes');
    await t.runAsync(st.flush);
  });

  testWidgets('carte : les boutons comptent les personnes du filtre', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    st.show(ViewKind.map);
    await screens.settle(t);
    final scene = t.state<SceneViewState>(find.byType(SceneView)).scene as MapScene;
    final all = {for (final (x, who) in scene.counted) x: who.length};
    expect(all.values.every((n) => n > 0), isTrue);
    st.filter = PeopleFilter()..job = 'pêcheur';
    st.applyFilter();
    await screens.settle(t);
    await screens.shoot(t, 'carte-filtre');
    final fishers = st.tree.persons.values.where((p) => p.occupations.contains('Pêcheur')).toSet();
    expect(st.matching, fishers);
    for (final (x, who) in scene.counted) {
      expect(who.toSet(), x.people.keys.toSet().intersection(fishers), reason: x.name);
    }
    expect(scene.counted.where((x) => x.$2.isEmpty), isNotEmpty);
    expect(scene.counted.first.$2.length, lessThan(all[scene.counted.first.$1]!));

    // Un clic garde le filtre et la taille des autres ; un clic à côté y revient.
    final view = t.state<SceneViewState>(find.byType(SceneView));
    final box = t.getRect(find.byType(SceneView)), before = [for (final x in scene.counted) x.$2.length];
    final (site, who) = scene.counted.first;
    await t.tapAt(box.topLeft + view.cam.toScreen(site.at, box.size));
    await screens.settle(t);
    await screens.shoot(t, 'carte-filtre-lieu');
    expect(st.highlight, isNotEmpty);
    expect(fishers.containsAll(st.highlight), isTrue);
    expect(st.highlight.length, lessThanOrEqualTo(who.length));
    expect([for (final x in scene.counted) x.$2.length], before);
    await t.tapAt(box.bottomLeft + const Offset(60, -120));
    await screens.settle(t);
    expect(st.highlight, fishers);
    st.clearFilter();
    await screens.settle(t);
    expect({for (final (x, who) in scene.counted) x: who.length}, all);
  });

  testWidgets('menu : groupes, annulation grisée puis active', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    Future<void> open() async {
      await t.tap(find.byIcon(Icons.menu));
      await screens.settle(t);
    }

    await open();
    await screens.shoot(t, 'menu');
    // Un écran 1080p agrandi à 150 % : environ 640 points de haut, sans défiler.
    for (final l in ['Retour à l’accueil', 'Exporter un rapport ou une image', 'Mises à jour']) {
      expect(t.getBottomLeft(find.text(l)).dy, lessThan(620), reason: l);
    }
    for (final g in ['Arbre', 'Imprimer et partager', 'Réglages', 'Aide']) {
      expect(find.text(g), findsOneWidget);
    }
    await t.tap(find.text('Annuler'));
    await screens.settle(t);
    expect(find.text('Aide'), findsOneWidget, reason: 'une ligne grisée ne fait rien');
    // Au clavier : Tab parcourt les deux colonnes, Entrée choisit.
    final reached = <String>{};
    for (var i = 0; i < 24; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      final c = FocusManager.instance.primaryFocus?.context;
      if (c == null) continue;
      void read(Element e) => e.widget is Text ? reached.add((e.widget as Text).data ?? '') : e.visitChildren(read);
      (c as Element).visitChildren(read);
      if (reached.contains('Mises à jour')) break;
    }
    expect(reached, containsAll(['Ouvrir un GEDCOM', 'Imprimer un arbre', 'Personnalisation', 'Premiers pas', 'Mises à jour']));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await screens.settle(t);
    expect(find.text('Filiation $appVersion'), findsOneWidget);
    await t.tap(find.text('Fermer'));
    await screens.settle(t);
    await open();
    await t.tap(find.text('Signes et raccourcis'));
    await screens.settle(t);
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.tap(find.text('Fermer'));
    await screens.settle(t);

    final had = st.root.events.length;
    st.edit('Essai avec un nom de modification vraiment très long pour le menu', (e) => e.rec(st.root.id).children.removeWhere((n) => n.tag == 'BIRT'));
    st.setLook(defaultLook);
    await screens.settle(t);
    await open();
    await screens.shoot(t, 'menu-lin');
    await t.tap(find.textContaining('Annuler : Essai'));
    await screens.settle(t);
    expect(st.root.events.length, had);
    st.setLook(defaultLook);

    // Petite fenêtre : le menu défile jusqu'à la dernière ligne.
    t.view.physicalSize = const Size(1000, 480);
    await screens.settle(t);
    await open();
    await t.ensureVisible(find.text('Mises à jour'));
    await screens.settle(t);
    await screens.shoot(t, 'menu-petit');
    await t.tap(find.text('Mises à jour'));
    await screens.settle(t);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('vingt-cinq modifications s’annulent au clavier, même enregistrées', (t) async {
    final dir = Directory.systemTemp.createTempSync('filiation annuler ');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(AppState.undoSteps, greaterThanOrEqualTo(20));
    final st = await screens.start(t, const Size(1280, 860));
    await t.runAsync(() => st.saveAs('${dir.path}/arbre.ged'));
    final start = st.root.events.length;
    for (var i = 1; i <= 25; i++) {
      st.edit('Étape $i', (e) => e.rec(st.root.id).children.add(GedNode('OCCU', value: 'Métier $i')));
      if (i % 5 == 0) await t.runAsync(st.flush);
    }
    await screens.settle(t);
    expect(st.root.occupations, contains('Métier 25'));
    Future<void> press({bool redo = false}) async {
      final cmd = Platform.isMacOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
      await t.sendKeyDownEvent(cmd);
      if (redo) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
      if (redo) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyUpEvent(cmd);
      await t.pump();
    }

    for (var i = 25; i >= 1; i--) {
      expect(st.undoLabel, 'Étape $i');
      await press();
    }
    expect(st.root.events.length, start);
    expect(st.undoLabel, isNull);
    for (var i = 0; i < 25; i++) {
      await press(redo: true);
    }
    expect(st.root.occupations, contains('Métier 25'));
    await t.runAsync(st.flush);
    expect(File('${dir.path}/arbre.ged').readAsStringSync(), contains('Métier 25'));
  });

  testWidgets('accueil : un fichier récent se retire de la liste', (t) async {
    final st = await screens.start(t, const Size(1280, 860), open: false);
    st.setRecents(['/arbres/Famille Roux.ged', '/arbres/Essai.ged']);
    await screens.settle(t);
    await screens.shoot(t, 'accueil');
    expect(find.text('Commencer un arbre'), findsOneWidget);
    await t.tap(find.byIcon(Icons.close).last);
    await screens.settle(t);
    expect(find.text('Essai'), findsNothing);
    expect(st.prefs.recents, ['/arbres/Famille Roux.ged']);
    expect(st.isOpen, isFalse, reason: 'la croix n’ouvre pas le fichier');
    await screens.shoot(t, 'accueil-retire');
    await t.tap(find.text('Annuler'));
    await screens.settle(t);
    expect(st.prefs.recents.length, 2);
  });

  testWidgets('format plus récent : lisible, expliqué, sans saisie possible', (t) async {
    final st = await screens.start(t, const Size(1280, 860), open: false);
    final dir = Directory.systemTemp.createTempSync('recent'), f = File('${dir.path}/arbre.ged');
    addTearDown(() => dir.deleteSync(recursive: true));
    f.writeAsStringSync(File('assets/exemple.ged').readAsStringSync().replaceFirst('0 HEAD\n', '0 HEAD\n1 _FILI 2\n'));
    await t.runAsync(() => st.open(f.path));
    await screens.settle(t);
    expect(st.locked, isTrue);
    expect(find.textContaining('version plus récente de Filiation'), findsOneWidget);
    expect(find.text('Chercher une mise à jour'), findsOneWidget);
    await screens.shoot(t, 'format-recent');
    final before = st.tree;
    unawaited(editPerson(t.element(find.byType(Workspace)), st, st.root));
    await screens.settle(t);
    expect(find.text('Modifier la fiche'), findsNothing, reason: 'on ne remplit pas un formulaire pour rien');
    expect(find.textContaining('version plus récente de Filiation'), findsNWidgets(2), reason: 'le refus est dit');
    expect(st.tree, same(before));
  });

  testWidgets('export : le fichier de l’arbre ouvert est refusé', (t) async {
    final st = await screens.start(t, const Size(1280, 860), open: false);
    final dir = Directory.systemTemp.createTempSync('export'), f = File('${dir.path}/arbre.ged');
    addTearDown(() => dir.deleteSync(recursive: true));
    f.writeAsBytesSync(File('assets/exemple.ged').readAsBytesSync());
    final before = f.readAsBytesSync(), old = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = _Chosen(f.path);
    addTearDown(() => FileSelectorPlatform.instance = old);
    await t.runAsync(() => st.open(f.path));
    await screens.settle(t);
    unawaited(openExport(t.element(find.byType(Workspace)), st, null));
    await screens.settle(t);
    await t.tap(find.text('L’arbre en GEDCOM').first);
    await screens.settle(t);
    await t.runAsync(() async {
      await t.tap(find.widgetWithText(FilledButton, 'GEDCOM'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await screens.settle(t);
    expect(find.textContaining('Choisissez un autre nom'), findsOneWidget);
    expect(f.readAsBytesSync(), before);
  });
}

/// L'utilisateur choisit toujours ce fichier.
class _Chosen extends FileSelectorPlatform {
  final String path;
  _Chosen(this.path);
  @override
  Future<FileSaveLocation?> getSaveLocation({List<XTypeGroup>? acceptedTypeGroups, SaveDialogOptions options = const SaveDialogOptions()}) async => FileSaveLocation(path);
}
