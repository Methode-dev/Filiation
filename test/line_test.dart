import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/compare.dart';
import 'package:filiation/model/line.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/report/writers.dart';
import 'package:flutter_test/flutter_test.dart';

/// Trois Roux de père en fils, et la femme du dernier.
const people = '0 @A@ INDI\n1 NAME Jean /Roux/\n1 SEX M\n1 BIRT\n2 DATE 1780\n1 DEAT Y\n1 FAMS @F1@\n'
    '0 @B@ INDI\n1 NAME Paul /Roux/\n1 SEX M\n1 BIRT\n2 DATE 1810\n1 DEAT Y\n1 FAMC @F1@\n1 FAMS @F2@\n'
    '0 @C@ INDI\n1 NAME Luc /ROUX/\n1 SEX M\n1 BIRT\n2 DATE 1840\n1 DEAT Y\n1 FAMC @F2@\n1 FAMS @F3@\n'
    '0 @D@ INDI\n1 NAME Anne /Morel/\n1 SEX F\n1 DEAT Y\n1 FAMS @F3@\n'
    '0 @F1@ FAM\n1 HUSB @A@\n1 CHIL @B@\n0 @F2@ FAM\n1 HUSB @B@\n1 CHIL @C@\n0 @F3@ FAM\n1 HUSB @C@\n1 WIFE @D@\n';
const sheet = '0 @X1@ _LINE\n1 _HEAD @B@\n1 TITL Les Roux du moulin\n1 _ORIG Cluny\n1 _JOBS meuniers\n1 _ARMS d’azur à la meule d’or\n'
    '1 NOTE Première ligne\n2 CONT deuxième ligne\n1 OBJE @M1@\n1 OBJE @M2@\n1 SOUR @S1@\n2 PAGE 12\n'
    '0 @M1@ OBJE\n1 FILE moulin.jpg\n0 @M2@ OBJE\n1 FILE blason.png\n0 @S1@ SOUR\n1 TITL Armorial\n';
FamilyTree tree(String body, [String v = '5.5.1']) => FamilyTree(parseGedcom('0 HEAD\n1 GEDC\n2 VERS $v\n${body}0 TRLR\n'));

void main() {
  setUp(() => isFrench = true);

  for (final v in ['5.5.1', '7.0']) {
    test('aller-retour GEDCOM $v', () {
      final text = writeGedcom(tree(people + sheet, v).roots), t = FamilyTree(parseGedcom(text)), s = t.lineSheets.single;
      expect((s.head!.id, s.title, s[LineField.origin], s[LineField.trades], s[LineField.arms]), ('B', 'Les Roux du moulin', 'Cluny', 'meuniers', 'd’azur à la meule d’or'));
      expect(s.note, 'Première ligne\ndeuxième ligne');
      expect([for (final m in s.media) m.file], ['moulin.jpg', 'blason.png']);
      expect(s.citations.single.page, '12');
      expect(writeGedcom(t.roots), text);
      // Le blason ne devient le portrait de personne.
      expect(t.portraits(t.persons['B']!), isEmpty);
    });
  }

  test('la fiche suit le nom, pas le nombre de branches', () {
    final t = tree(people + sheet);
    for (final id in ['A', 'B', 'C']) {
      expect(sheetOf(t, t.persons[id]!)?.id, 'X1', reason: id);
    }
    expect(sheetOf(t, t.persons['D']!), isNull);
    // Une fiche plus proche l'emporte.
    final two = t.edit((e) => openSheet(e, null, t.persons['C']!).setText('TITL', 'Luc'));
    expect(sheetOf(two, two.persons['C']!)!.title, 'Luc');
    expect(sheetOf(two, two.persons['A']!)!.id, 'X1');
  });

  test('ancêtre supprimé ou fusionné', () {
    final t = tree(people + sheet);
    expect(t.edit((e) => e.delete('B')).lineSheets.single.head!.id, 'A');
    expect(t.edit((e) => e.merge('C', 'B')).lineSheets.single.head!.id, 'C');
    final alone = tree('0 @A@ INDI\n1 NAME Jean /Roux/\n0 @B@ INDI\n1 NAME Zoé /Vidal/\n$sheet').edit((e) => e.delete('B'));
    expect((alone.lineSheets.single.head, alone.lineSheets.single.title), (null, 'Les Roux du moulin'));
  });

  test('un export partiel ne garde la fiche qu’avec son ancêtre', () {
    final t = tree(people + sheet), all = t.persons.values.toSet();
    expect(partialTree(t, all).lineSheets.single.media.length, 2);
    final cut = partialTree(t, all.difference({t.persons['B']!}));
    expect(cut.lineSheets, isEmpty);
    expect(writeGedcom(cut.roots), isNot(contains('moulin')));
    final now = tree(people.replaceAll('1 DEAT Y\n', '').replaceAll('1810', '${DateTime.now().year - 30}') + sheet);
    expect(now.persons['B']!.maybeLiving, isTrue);
    final hidden = partialTree(now, now.persons.values.toSet(), hideLiving: true);
    expect(writeGedcom(hidden.roots), isNot(anyOf(contains('moulin'), contains('Armorial'))));
  });

  group('comparaison de deux fichiers', () {
    FamilyTree merged(Comparison c) => c.mine.edit(c.applyTo);
    test('fiche absente ici', () {
      final c = Comparison(tree(people), tree(people + sheet));
      expect(c.changes.single.conflict, isFalse);
      final s = merged(c).lineSheets.single;
      expect((s.head!.id, s.title, s.media.length), ('B', 'Les Roux du moulin', 2));
      expect(s.tree.sources[s.citations.single.sourceId]!.title, 'Armorial');
      expect(Comparison(s.tree, tree(people + sheet)).isEmpty, isTrue);
    });
    test('fiches différentes : à l’utilisateur de choisir', () {
      final c = Comparison(tree(people + sheet.replaceFirst('moulin', 'bourg')), tree(people + sheet));
      expect((c.changes.single.conflict, c.changes.single.take), (true, false));
      c.changes.single.take = true;
      expect(merged(c).lineSheets.single.title, 'Les Roux du moulin');
    });
  });
}
