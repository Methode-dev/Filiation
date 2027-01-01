import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/gazetteer.dart';
import 'package:filiation/model/travels.dart';
import 'package:filiation/model/tree.dart';
import 'package:flutter_test/flutter_test.dart';

final towns = {
  for (final (n, a, c) in [('Cluny', '71', 'FR'), ('Tournus', '71', 'FR'), ('Lille', '59', 'FR'), ('Colmar', '68', 'FR'), ('Tournai', 'BE', 'BE')]) n: Town(n, a, 40.0 + n.length, n.codeUnitAt(3) / 30, 1000, c)
};
Town? locate(String p) => towns[shortPlace(p)];

/// Un événement : étiquette, date, lieu, sourcé ou non.
String ev(String tag, String date, String place, [bool sourced = true]) => '1 $tag\n2 DATE $date\n2 PLAC $place\n${sourced ? '2 SOUR @S1@\n' : ''}';
FamilyTree tree(String body) => FamilyTree(parseGedcom('0 HEAD\n1 GEDC\n2 VERS 5.5.1\n${body}0 @S1@ SOUR\n1 TITL Registre\n0 TRLR\n'));
Travels one(String events) => Travels(tree('0 @I1@ INDI\n1 NAME Jean /Test/\n1 SEX M\n$events'), locate);

void main() {
  setUp(() => isFrench = true);
  Presence? at(Travels t, int y, [int span = 10, String id = 'I1']) => t.at(t.tree.persons[id]!, y, span);

  test('prouvé, probable, inconnu', () {
    final t = one(ev('BIRT', '3 MAR 1800', 'Cluny') + ev('RESI', '1820', 'Tournus', false) + ev('RESI', 'ABT 1850', 'Lille') + ev('DEAT', '1880', 'Lille'));
    expect(at(t, 1799), isNull);
    expect((at(t, 1800)!.sure, at(t, 1800)!.spot.name), (Sure.proven, 'Cluny'));
    expect((at(t, 1810)!.sure, at(t, 1810)!.spot.name), (Sure.probable, 'Cluny'), reason: 'dix ans après la trace');
    expect((at(t, 1811)!.sure, at(t, 1811)!.spot.name), (Sure.probable, 'Tournus'), reason: 'sinon la prochaine trace');
    expect(at(t, 1820)!.sure, Sure.probable, reason: 'daté sans source');
    expect((at(t, 1835)!.sure, at(t, 1835)!.spot.name), (Sure.unknown, 'Tournus'));
    expect(at(t, 1850)!.sure, Sure.probable, reason: 'date approximative');
    expect((at(t, 1865)!.sure, at(t, 1865)!.spot.name), (Sure.probable, 'Lille'), reason: 'deux traces au même lieu encadrent, quel que soit l’écart');
    expect(at(t, 1865)!.next!.year, 1880);
    expect(at(t, 1880)!.sure, Sure.proven);
    expect(at(t, 1881), isNull);
    expect(at(t, 1811, 5)!.sure, Sure.unknown, reason: 'le réglage de durée compte');
  });

  test('l’année même, un acte sourcé l’emporte sur un autre', () {
    final t = one(ev('BIRT', '1800', 'Cluny') + ev('RESI', '3 JAN 1820', 'Lille') + ev('RESI', '9 DEC 1820', 'Tournus', false));
    expect((at(t, 1820)!.sure, at(t, 1820)!.spot.name), (Sure.proven, 'Lille'));
  });

  test('sans décès, ou sans naissance', () {
    final born = one(ev('BIRT', '1800', 'Cluny') + ev('RESI', '1875', 'Lille'));
    expect(at(born, 1885)!.sure, Sure.probable, reason: 'dernière trace plus dix ans, au-delà de 80 ans');
    expect(at(born, 1886), isNull);
    final young = one(ev('BIRT', '1800', 'Cluny'));
    expect(at(young, 1880)!.sure, Sure.unknown);
    expect(at(young, 1881), isNull);
    final found = one(ev('RESI', '1830', 'Cluny'));
    expect(at(found, 1829), isNull);
    expect(at(found, 1860)!.sure, Sure.unknown);
    expect(at(found, 1861), isNull);
  });

  test('événement hors de la vie, lieu ou date absents', () {
    final t = one(ev('BIRT', '1800', 'Cluny') + ev('RESI', '1790', 'Lille') + ev('DEAT', '1850', 'Cluny') + ev('RESI', '1860', 'Lille') + ev('OCCU', '1830', 'Atlantide') + '1 RESI\n2 PLAC Lille\n');
    expect([for (final x in t.of.values.single) x.year], [1800, 1850]);
    // Une naissance « vers 1800 » n'écarte pas un acte de 1798.
    expect(one(ev('BIRT', 'ABT 1800', 'Cluny') + ev('BAPM', '1798', 'Cluny')).of.values.single.length, 2);
  });

  test('périodes et calendrier républicain', () {
    final t = one(ev('BIRT', '1760', 'Cluny') + ev('RESI', 'FROM 1790 TO 1820', 'Lille') + ev('OCCU', '@#DFRENCH R@ 3 BRUM 12', 'Tournus') + ev('DEAT', 'BET 1830 AND 1834', 'Cluny'));
    expect(at(t, 1800)!.sure, Sure.probable, reason: 'entre les deux bornes');
    expect((at(t, 1803)!.sure, at(t, 1803)!.spot.name), (Sure.proven, 'Tournus'));
    expect(at(t, 1832)!.sure, Sure.probable);
    expect(one(ev('OCCU', '@#DFRENCH R@ 12', 'Cluny')).of.values.single.single.exact, isFalse, reason: 'l’an XII court sur deux années');
  });

  final family = '0 @I1@ INDI\n1 NAME Jean /Test/\n1 SEX M\n${ev('BIRT', '1800', 'Cluny')}1 FAMS @F1@\n'
      '0 @I2@ INDI\n1 NAME Anne /Test/\n1 SEX F\n${ev('BIRT', '1802', 'Cluny')}1 FAMS @F1@\n'
      '0 @I3@ INDI\n1 NAME Zoé /Test/\n1 SEX F\n${ev('BIRT', '1830', 'Lille')}1 FAMC @F1@\n'
      '0 @F1@ FAM\n1 HUSB @I1@\n1 WIFE @I2@\n1 CHIL @I3@\n${ev('MARR', '1825', 'Tournus')}';

  test('mariage pour les deux, naissance d’un enfant', () {
    final t = Travels(tree(family), locate);
    for (final id in ['I1', 'I2']) {
      expect((at(t, 1825, 10, id)!.sure, at(t, 1825, 10, id)!.spot.name), (Sure.proven, 'Tournus'));
    }
    expect(at(t, 1830, 10, 'I2')!.sure, Sure.proven, reason: 'la mère était là');
    expect(at(t, 1830, 10, 'I1')!.sure, Sure.probable, reason: 'le père, peut-être');
    expect(at(t, 1830, 10, 'I1')!.from.deduced, isTrue);
    expect(at(t, 1830, 10, 'I1')!.from.label, 'Naissance de Zoé Test');
  });

  test('sans les vivants : ni eux, ni ce qu’ils ont partagé', () {
    final y = DateTime.now().year;
    final t = tree(family.replaceAll('1800', '${y - 130}').replaceAll('1802', '${y - 60}').replaceAll('1825', '${y - 40}').replaceAll('1830', '${y - 30}'));
    expect(Travels(t, locate).of.length, 3);
    final hidden = Travels(t, locate, hideLiving: true);
    expect(hidden.of.keys.single.id, 'I1');
    expect(hidden.of.values.single.single.event.tag, 'BIRT');
  });

  test('comptes par année', () {
    final t = Travels(tree(family), locate);
    final c = t.counts(10);
    expect(t.years, (1800, 1830));
    expect(c.length, 31);
    expect(c[25], [0, 0, 2]);
    expect(c[30], [0, 1, 2]);
    expect(t.counts(10, only: {t.tree.persons['I1']!})[30], [0, 1, 0]);
  });
}
