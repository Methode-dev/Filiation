import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: depend_on_referenced_packages
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:filiation/assistant/tools.dart';
import 'package:filiation/model/checks.dart';
import 'package:filiation/model/deed.dart';
import 'package:filiation/model/proof.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/ui/checks_view.dart';
import 'package:filiation/ui/deed_view.dart';
import 'package:filiation/ui/export_dialog.dart';
import 'package:filiation/ui/film_dialog.dart';
import 'package:filiation/ui/look.dart';
import 'package:filiation/ui/person_card.dart';
import 'package:filiation/ui/proof_view.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'film_test.dart' show Counter;
import 'heredis_sample.dart';
import 'proof_flow_test.dart' show press;
import 'screens_test.dart' as screens;

/// Les parcours de la 1.0.0, du premier bouton au fichier relu. Trois autres
/// sont ailleurs : registre (register_flow_test), partage (share_view_test) et
/// retour à une sauvegarde (flows_test).
void main() {
  late Directory dir;
  late _Files files;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('filiation-parcours');
    final old = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = files = _Files();
    addTearDown(() {
      FileSelectorPlatform.instance = old;
      dir.deleteSync(recursive: true);
    });
  });
  FamilyTree read(String path) => FamilyTree(parseGedcom(File(path).readAsStringSync()));
  Future<void> until(WidgetTester t, bool Function() ok) async {
    for (var i = 0; i < 60 && !ok(); i++) {
      await screens.settle(t);
    }
    expect(ok(), isTrue);
  }

  Finder box(String label) => find.widgetWithText(TextField, label).first;
  Future<void> type(WidgetTester t, String label, String text) async {
    await t.ensureVisible(box(label));
    await t.enterText(box(label), text);
    await t.pump(const Duration(milliseconds: 200));
  }

  testWidgets('créer un arbre, ajouter sa famille, fermer, rouvrir', (t) async {
    final st = await screens.start(t, const Size(1280, 900), open: false);
    st.setLook(defaultLook);
    await screens.settle(t);
    files.save = '${dir.path}/Mon arbre';
    await press(t, find.text('Commencer un arbre'));
    await type(t, 'Prénoms', 'Louise');
    await type(t, 'Nom de naissance', 'Aubry');
    await press(t, find.text('Femme'));
    await type(t, 'Date de naissance', '3 mai 1950');
    await press(t, find.text('Créer l’arbre'));
    await until(t, () => st.isOpen);
    final me = st.root.id;
    Future<void> add(String who, String given, String? surname, String born) async {
      st.select(st.tree.persons[me]);
      await screens.settle(t);
      await press(t, find.text('Ajouter'));
      await press(t, find.text(who).last);
      await type(t, 'Prénoms', given);
      if (surname != null) await type(t, 'Nom de naissance', surname);
      await type(t, 'Date de naissance', born);
      await press(t, find.text('Enregistrer'));
      expect(st.selected!.given, given);
    }

    await add('Père', 'Marcel', null, '1920');
    await add('Mère', 'Jeanne', 'Colin', 'vers 1923');
    await add('Conjoint', 'Henri', 'Vasseur', '1948');
    await add('Enfant', 'Claire', null, '12 juin 1975');
    await screens.shoot(t, 'parcours-famille');
    await until(t, () => st.status == SaveStatus.saved);
    final path = '${dir.path}/Mon arbre.ged';
    expect((st.path, st.status), (path, SaveStatus.saved));
    await t.pumpWidget(const SizedBox());

    final again = await screens.start(t, const Size(1280, 900), open: false);
    await t.runAsync(() => again.open(path));
    await screens.settle(t);
    final p = again.tree.persons[me]!;
    expect((p.name, p.birthDate!.gedcom, p.father!.name, p.mother!.name), ('Louise Aubry', '3 MAY 1950', 'Marcel Aubry', 'Jeanne Colin'));
    expect((p.father!.partners.single, p.partners.single.name, p.children.single.name), (p.mother, 'Henri Vasseur', 'Claire Vasseur'));
    expect(p.children.single.parents, hasLength(2));
    expect(again.tree.persons, hasLength(5));
  });

  testWidgets('venir d’Heredis, corriger une anomalie, exporter', (t) async {
    final st = await screens.start(t, const Size(1440, 900), open: false);
    st.setLook(defaultLook);
    await screens.settle(t);
    files.folder = await t.runAsync(() async => writeSample(dir));
    files.save = '${dir.path}/Morel.ged';
    await press(t, find.text('Venir d’un autre logiciel'));
    await press(t, find.text('Choisir le dossier'));
    await until(t, () => find.text('Enregistrer et ouvrir').evaluate().isNotEmpty);
    await press(t, find.text('Enregistrer et ouvrir'));
    await until(t, () => st.isOpen);
    List<Issue> wrong() => [for (final i in checkTree(st.tree)) if (i.rule.serious && i.persons.any((p) => p.id == 'I10')) i];
    st.show(ViewKind.checks);
    await screens.settle(t);
    await screens.shoot(t, 'parcours-anomalies');
    expect(wrong(), isNotEmpty, reason: 'marié avant d’être né');
    await press(t, find.descendant(of: find.byType(ChecksView), matching: find.textContaining('Jean Marie')));
    await press(t, find.descendant(of: find.byType(PersonCard), matching: find.text('Modifier')));
    await type(t, 'Date de naissance', '12 mars 1782');
    await press(t, find.text('Enregistrer'));
    expect(st.tree.persons['I10']!.birthYear, 1782);
    expect(wrong(), isEmpty);
    await until(t, () => st.status == SaveStatus.saved);

    files.save = '${dir.path}/envoi.ged';
    unawaited(openExport(t.element(find.byType(Workspace)), st, null));
    await screens.settle(t);
    await press(t, find.text('L’arbre en GEDCOM'));
    await press(t, find.widgetWithText(FilledButton, 'GEDCOM'));
    await until(t, () => File(files.save!).existsSync() && find.textContaining('Enregistré').evaluate().isNotEmpty);
    final out = read(files.save!);
    expect((out.persons['I10']!.birthYear, out.persons['I10']!.surname), (1782, st.tree.persons['I10']!.surname));
    expect(out.persons.length, st.tree.persons.length);
    expect(out.persons['I20']!.parents.map((p) => p.id), ['I10', 'I11']);
  }, skip: !hasSqlite);

  testWidgets('un acte avec son image prouve les liens et change le chemin', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    final path = '${dir.path}/arbre.ged';
    await t.runAsync(() => st.saveAs(path));
    final who = st.root.father!, f = who.father!, m = who.mother!;
    LinkState now(Person q) => Proofs.of(st.tree).state((st.tree.persons[who.id]!, st.tree.persons[q.id]!));
    final was = now(f);
    expect(was, isNot(LinkState.proven));
    final pic = File('${dir.path}/page.png')..writeAsBytesSync(File('macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png').readAsBytesSync());
    final c = t.element(find.byType(Workspace));
    unawaited(showDialog<void>(context: c, builder: (_) => DeedView(st, Deed(DeedKind.birth), picture: pic.path, bar: ScaffoldMessenger.of(c))));
    await screens.settle(t);
    await t.enterText(find.widgetWithText(TextField, 'Date de l’acte'), '${who.birthYear}');
    for (final (k, q) in [('main', who), ('father', f), ('mother', m)]) {
      for (final (label, text) in [('Prénoms', q.given), ('Nom de naissance', q.surname)]) {
        final x = find.descendant(of: find.byKey(ValueKey('party-$k')), matching: find.widgetWithText(TextField, label)).first;
        await t.ensureVisible(x);
        await t.enterText(x, text);
        await t.pump(const Duration(milliseconds: 200));
      }
    }
    await type(t, 'Registre ou site', 'Naissances de la ville');
    await screens.settle(t);
    await screens.shoot(t, 'parcours-acte');
    final n = st.tree.persons.length;
    await press(t, find.text('Enregistrer l’acte'));
    await until(t, () => find.text('Que prouve cet acte ?').evaluate().isNotEmpty);
    expect(st.tree.persons.length, n, reason: 'personne n’est créé en double');
    await press(t, find.text('Il le prouve'));
    await press(t, find.text('Il le prouve').last);
    expect((now(f), now(m)), (LinkState.proven, LinkState.proven));
    await press(t, find.text('Fermer').last);
    unawaited(showChain(t.element(find.byType(Workspace)), st, st.tree.persons[f.id]!));
    await screens.settle(t);
    expect(find.textContaining('Naissances de la ville'), findsWidgets);
    await screens.shoot(t, 'parcours-chemin');
    await press(t, find.text('Fermer').last);
    await until(t, () => st.status == SaveStatus.saved);
    final again = read(path), p = again.persons[who.id]!;
    expect(Proofs.of(again).state((p, p.father!)), LinkState.proven);
    final shown = [for (final c in p.allCitations) ...again.mediaOf(c)];
    expect(shown, isNotEmpty);
    expect(dir.listSync(recursive: true).whereType<File>().where((x) => x.path.endsWith('.png')).length, greaterThan(1), reason: 'l’image est rangée près de l’arbre');
  });

  testWidgets('assistant : accepter, refuser, retirer', (t) async {
    final st = await screens.start(t, const Size(1280, 900));
    final path = '${dir.path}/arbre.ged';
    await t.runAsync(() => st.saveAs(path));
    final p = st.tree.persons.values.firstWhere((p) => p.isDead && p.birthDate?.exact == false);
    final tools = Tools(st.assistant);
    String propose(String type, String place) => (jsonDecode(jsonEncode(tools.run(
            'propose_fact', {'person_id': p.id, 'type': type, 'place': place, 'source': {'title': 'Registre d’essai'}, 'reason': 'Lu dans le registre.'}, 'Claude'))) as Map)['proposal_id'] as String;
    propose('RESI', 'Ici');
    propose('RESI', 'Là');
    final gone = propose('RESI', 'Ailleurs');
    final before = File(path).readAsStringSync();
    tools.run('withdraw_proposal', {'proposal_ids': [gone]}, 'Claude');
    await screens.settle(t);
    await press(t, find.text('Relire'));
    expect(find.textContaining('Ailleurs'), findsNothing);
    expect(File(path).readAsStringSync(), before, reason: 'proposer ne change pas l’arbre');
    await press(t, find.text('Accepter'));
    await press(t, find.text('Refuser'));
    expect(find.textContaining('Tout est relu'), findsOneWidget);
    await until(t, () => st.status == SaveStatus.saved);
    final text = File(path).readAsStringSync();
    expect([for (final x in ['Ici', 'Là', 'Ailleurs']) RegExp('PLAC $x\\b').hasMatch(text)].where((x) => x), hasLength(1));
    expect(text, isNot(contains('PLAC Ailleurs')));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('exporter une vidéo et un PDF', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    final c = t.element(find.byType(Workspace));
    files.save = '${dir.path}/film';
    final e = Counter();
    unawaited(showDialog<void>(context: c, builder: (_) => Dialog(child: FilmView(st, span: 20, encoder: e))));
    await screens.settle(t);
    t.state<FilmViewState>(find.byType(FilmView)).film.seconds = 1;
    await press(t, find.text('Créer la vidéo'));
    await until(t, () => find.textContaining('Enregistré').evaluate().isNotEmpty);
    expect((e.n, e.finished, File('${dir.path}/film.mp4').existsSync()), (30, true, true));
    await press(t, find.text('Fermer'));

    files.save = '${dir.path}/rapport';
    unawaited(openExport(c, st, null));
    await screens.settle(t);
    await press(t, find.text('Ascendance numérotée (Sosa)'));
    await press(t, find.widgetWithText(FilledButton, 'PDF'));
    await until(t, () => find.textContaining('Enregistré').evaluate().isNotEmpty);
    final pdf = File('${dir.path}/rapport.pdf').readAsBytesSync();
    expect(latin1.decode(pdf.sublist(0, 5)), '%PDF-');
    expect(latin1.decode(pdf.sublist(pdf.length - 8)).trim(), endsWith('%%EOF'));
  });
}

/// L'utilisateur choisit ces fichiers.
class _Files extends FileSelectorPlatform {
  String? save, folder;
  @override
  Future<FileSaveLocation?> getSaveLocation({List<XTypeGroup>? acceptedTypeGroups, SaveDialogOptions options = const SaveDialogOptions()}) async => save == null ? null : FileSaveLocation(save!);
  @override
  Future<String?> getDirectoryPath({String? initialDirectory, String? confirmButtonText}) async => folder;
}
