import 'dart:convert';
import 'dart:io';

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/bulk.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/report/writers.dart';
import 'package:flutter_test/flutter_test.dart';

FamilyTree read(String s) => FamilyTree(parseGedcom('0 HEAD\n1 GEDC\n2 VERS 5.5.1\n${s.trim()}\n0 TRLR'));
FamilyTree again(FamilyTree t) => FamilyTree(parseGedcom(writeGedcom(t.roots)));
final tree = read('''
0 @A@ INDI
1 NAME Jean /LE ROUX/ fils
2 SURN ROUX
2 SPFX LE
1 BIRT
2 DATE 1850
2 PLAC St Malo
3 MAP
4 LATI N48.65
4 LONG W2.0
1 OCCU Marin
1 DEAT Y
1 FAMS @F@
0 @B@ INDI
1 NAME Anne /Leroux/
1 BIRT
2 PLAC Saint-Malo, 35
1 OCCU
2 TYPE marin
1 FAMS @F@
0 @C@ INDI
1 NAME Zoé /Denis/
1 BIRT
2 DATE 2010
2 PLAC Saint-Denis, 93
1 DEAT
2 PLAC Saint-Denis, 974
0 @D@ INDI
1 NAME Léa /=Petit/
1 BIRT
2 DATE 2015
2 PLAC Paris
0 @F@ FAM
1 HUSB @A@
1 WIFE @B@
1 MARR
2 PLAC St Malo
''');

void main() {
  setUp(() => isFrench = true);

  test('compter et rapprocher', () {
    final v = valuesOf(tree, ValueKind.place);
    expect((v.first.text, v.first.uses), ('St Malo', 2));
    expect(v.first.people.map((p) => p.id).toSet(), {'A', 'B'});
    expect(lookalikes(ValueKind.place, v).map((g) => g.map((x) => x.text).toSet()), [{'St Malo', 'Saint-Malo, 35'}]);
    expect(lookalikes(ValueKind.surname, valuesOf(tree, ValueKind.surname)).single.length, 2);
    expect(lookalikes(ValueKind.job, valuesOf(tree, ValueKind.job)).single.length, 2);
  });

  test('un lieu partout, avec ou sans sa position', () {
    late int n;
    var t = again(tree.edit((e) => n = replaceValue(e, tree, ValueKind.place, {'St Malo'}, 'Saint-Malo, 35')));
    expect((n, t.persons['A']!.birthPlace, t.families['F']!.marriage!.place), (2, 'Saint-Malo, 35', 'Saint-Malo, 35'));
    expect(writeGedcom(t.roots), contains('LATI N48.65'));
    t = tree.edit((e) => replaceValue(e, tree, ValueKind.place, {'St Malo'}, 'Lyon', sameSpot: (_) => false));
    expect(writeGedcom(t.roots), isNot(contains('LATI')));
    // La position du lieu gardé l'emporte et profite aux autres.
    t = tree.edit((e) => replaceValue(e, tree, ValueKind.place, {'Saint-Malo, 35'}, 'St Malo'));
    expect('LATI N48.65'.allMatches(writeGedcom(t.roots)).length, 2);
    expect(tree.persons['A']!.birthPlace, 'St Malo', reason: 'l’arbre d’avant ne bouge pas');
  });

  test('un nom garde ce qui l’entoure', () {
    final t = again(tree.edit((e) => replaceValue(e, tree, ValueKind.surname, {'LE ROUX', 'Leroux'}, r'Le Roux/$1')));
    final n = t.persons['A']!.node.child('NAME')!;
    expect((n.value, n.text('SURN'), n.child('SPFX')), (r'Jean /Le Roux$1/ fils', r'Le Roux$1', null));
    expect(t.persons['B']!.name, r'Anne Le Roux$1');
  });

  test('une profession, notée d’une façon ou d’une autre', () {
    final t = again(tree.edit((e) => expect(replaceValue(e, tree, ValueKind.job, {'Marin', 'marin'}, 'Marin'), 1)));
    expect([for (final p in t.persons.values) ...p.occupations], ['Marin', 'Marin']);
    expect(tree.edit((e) => expect(replaceValue(e, tree, ValueKind.job, {'Marin'}, '  '), 0)).persons.length, 4);
  });

  test('cibles d’une source : un mariage par couple', () {
    final all = tree.persons.values;
    expect({for (final c in CiteOn.values) c: c.targets(all).length}, {CiteOn.person: 4, CiteOn.birth: 4, CiteOn.marriage: 1, CiteOn.death: 2});
  });

  test('tableur : vivants masqués, formules neutralisées', () async {
    final csv = utf8.decode(await writeReport(peopleTable(tree.persons.values, const {}, hideLiving: true), ReportFormat.csv));
    expect(csv, allOf(contains('LE ROUX;Jean;'), contains("'=Petit;En vie"), isNot(contains('Léa')), isNot(contains('2015'))));
    expect(csv.trim().split('\r\n').length, 5);
    final open = utf8.decode(await writeReport(peopleTable(tree.persons.values, const {}, hideLiving: false), ReportFormat.csv));
    expect(open, contains('Léa'));
  });

  test('un vrai fichier reste lisible après correction', () {
    final ged = Platform.environment['GED'];
    if (ged == null) return;
    final t = FamilyTree(parseGedcom(decodeGedcom(File(ged).readAsBytesSync())));
    for (final k in ValueKind.values) {
      final all = valuesOf(t, k);
      final g = lookalikes(k, all);
      // Des nombres seulement : le fichier est privé.
      // ignore: avoid_print
      print('${k.name} : ${all.length} écritures, ${g.length} groupes proches');
      if (g.isEmpty) continue;
      final to = g.first.first.text;
      final u = again(t.edit((e) => replaceValue(e, t, k, {for (final v in g.first) v.text}, to)));
      expect(valuesOf(u, k).length == all.length - g.first.length + 1, isTrue);
      expect(u.persons.length == t.persons.length, isTrue);
    }
  });
}
