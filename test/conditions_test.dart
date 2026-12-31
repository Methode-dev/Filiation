import 'dart:convert';
import 'dart:io';

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/conditions.dart';
import 'package:filiation/model/kinship.dart';
import 'package:filiation/model/search.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/ui/backups_view.dart';
import 'package:filiation/ui/state.dart';
import 'package:flutter_test/flutter_test.dart';

final tree = FamilyTree(parseGedcom('''
0 HEAD
1 GEDC
2 VERS 5.5.1
1 CHAR UTF-8
0 @S@ SOUR
1 TITL Registre de Cluny
0 @GP@ INDI
1 NAME Paul /Tessier/
1 SEX M
1 BIRT
2 DATE 1750
2 PLAC Cluny, 71
1 OCCU Vigneron
1 FAMS @F0@
0 @GM@ INDI
1 NAME Rose /Aubry/
1 SEX F
1 FAMS @F0@
0 @A@ INDI
1 NAME Jean /Tessier/
1 SEX M
1 BIRT
2 DATE 1780
2 PLAC Cluny, 71
2 SOUR @S@
1 FAMC @F0@
1 FAMS @F1@
0 @B@ INDI
1 NAME Luc /Tessier/
1 SEX M
1 BIRT
2 DATE 1805
2 PLAC Tournus, 71
1 DEAT
2 DATE 1870
2 PLAC Cluny, 71
1 FAMC @F0@
0 @C@ INDI
1 NAME Anne /Tessier/
1 SEX F
1 BIRT
2 DATE 1810
1 FAMC @F1@
0 @F0@ FAM
1 HUSB @GP@
1 WIFE @GM@
1 CHIL @A@
1 CHIL @B@
0 @F1@ FAM
1 HUSB @A@
1 CHIL @C@
0 TRLR'''));

Set<String> ids(PeopleFilter f) => SearchIndex(tree).filter(f, lineOf: const {}, direct: (p) => p.id == 'A', lineHead: (p) => p.id == 'B' ? 'GP' : null).map((p) => p.id).toSet();
Set<String> where({List<Condition>? all, List<Condition>? any, List<Condition>? none}) => ids(PeopleFilter()..more = Conditions(all: all, any: any, none: none));

void main() {
  setUp(() => isFrench = true);

  test('et, ou, sauf', () {
    final cluny = Condition(Field.bornAt, 'cluny');
    expect(where(all: [cluny]), {'GP', 'A'});
    expect(where(all: [cluny, Condition(Field.lacks, 'source')]), {'GP'});
    expect(where(any: [cluny, Condition(Field.born, '1800-1806')]), {'GP', 'A', 'B'});
    expect(where(all: [Condition(Field.surname, 'Tessier')], none: [Condition(Field.line, 'GP'), Condition(Field.sex, 'F')]), {'GP', 'A'});
    expect(where(all: [Condition(Field.born, '-1780')]), {'GP', 'A'}, reason: 'borne comprise, date inconnue écartée');
    expect(where(all: [Condition(Field.diedAt, 'cluny')]), {'B'});
    expect(where(all: [Condition(Field.source, 'registre')]), {'A'});
    expect(where(all: [Condition(Field.being, 'direct')]), {'A'});
    expect(where(all: [Condition(Field.being, 'childless')]), {'B', 'C'});
  });

  test('les conditions s’ajoutent aux critères, les lignes vides ne comptent pas', () {
    expect(ids(PeopleFilter()..sex = 'M'..more = Conditions(all: [Condition(Field.born, '1800-')])), {'B'});
    expect(PeopleFilter().isEmpty, isTrue);
    expect((PeopleFilter()..more = Conditions(all: [Condition(Field.bornAt), Condition(Field.born, '-')])).isEmpty, isTrue);
    expect(where(all: [Condition(Field.bornAt, 'cluny')], any: [Condition(Field.job)]), {'GP', 'A'});
  });

  test('un filtre enregistré se relit à l’identique, même abîmé', () {
    final f = PeopleFilter()
      ..surname = 'Tessier'
      ..to = 1800
      ..living = false
      ..gaps.add(Gap.source)
      ..more = Conditions(none: [Condition(Field.line, 'GP', 'Paul Tessier')]);
    final back = PeopleFilter.fromJson(jsonDecode(jsonEncode(f.toJson(null))) as Map<String, dynamic>, null);
    expect(jsonEncode(back.toJson(null)), jsonEncode(f.toJson(null)));
    expect(back.more.text, 'sauf lignée Paul Tessier');
    expect(PeopleFilter.fromJson({'surname': 3, 'gaps': 'x', 'more': {'all': [1, {'field': 'inconnu', 'value': 'x'}]}}, null).isEmpty, isTrue);
  });

  test('ancêtres communs', () {
    final p = tree.persons;
    final c = Kinship(p['C']!).common(p['B']!)!;
    expect(c.$1.map((q) => q.id).toSet(), {'GP', 'GM'});
    expect((c.$2, c.$3), (1, 2));
    expect(Kinship(p['GM']!).common(p['GP']!), isNull);
  });

  test('retour à une sauvegarde', () async {
    final dir = Directory.systemTemp.createTempSync('filiation');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/arbre.ged')..writeAsStringSync(writeGedcom(tree.roots));
    final before = f.readAsStringSync();
    final st = AppState(Prefs(null));
    await st.open(f.path);
    expect(st.backups, isEmpty);
    st.edit('ajout', (e) => e.person(given: 'Zoé', surname: 'Neuve'));
    st.edit('retrait', (e) => e.delete('C'));
    await st.flush();
    final now = f.readAsStringSync();
    expect(st.backups.length, 1);
    final old = await st.readBackup(st.backups.single.$2);
    expect(backupGap(st.tree, old), (lost: 1, back: 1, changed: 1));
    await st.restore(old);
    expect(f.readAsStringSync(), before);
    expect(st.backups.length, 2, reason: 'l’état remplacé est gardé, même dans la même minute');
    expect(st.backups.map((b) => b.$2.readAsStringSync()).toSet(), {before, now});
    st.undo();
    await st.flush();
    expect(f.readAsStringSync(), now);
  });

  test('historique et favoris', () async {
    final dir = Directory.systemTemp.createTempSync('filiation');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/arbre.ged')..writeAsStringSync(writeGedcom(tree.roots));
    final prefs = Prefs(File('${dir.path}/reglages.json'));
    final st = AppState(prefs);
    await st.open(f.path);
    final p = st.tree.persons;
    st..select(p['A'])..select(p['B'])..select(null)..select(p['A']);
    expect(st.seen.map((x) => x.id), ['A', 'B']);
    st.toggleFavorite(p['C']!);
    st.edit('retrait', (e) => e.delete('B'));
    expect(st.seen.map((x) => x.id), ['A']);
    await st.flush();
    final again = AppState(Prefs(File('${dir.path}/reglages.json')));
    await again.open(f.path);
    expect(again.favorites.map((x) => x.id), ['C']);
    expect(again.seen, isEmpty);
  });
}
