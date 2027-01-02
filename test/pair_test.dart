import 'package:filiation/gedcom/date.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/pair.dart';
import 'package:filiation/model/tree.dart';
import 'package:flutter_test/flutter_test.dart';

/// Deux couples d'aïeuls : X et Y sont cousins germains des deux côtés.
const _double = '''
0 HEAD
1 GEDC
2 VERS 5.5.1
1 CHAR UTF-8
0 @GA@ INDI
1 NAME Jean /Roche/
1 SEX M
1 FAMS @F1@
0 @GB@ INDI
1 NAME Anne /Roche/
1 SEX F
1 FAMS @F1@
0 @GC@ INDI
1 NAME Paul /Pont/
1 SEX M
1 FAMS @F2@
0 @GD@ INDI
1 NAME Rose /Pont/
1 SEX F
1 FAMS @F2@
0 @A1@ INDI
1 NAME Luc /Roche/
1 SEX M
1 FAMC @F1@
1 FAMS @F3@
0 @A2@ INDI
1 NAME Marc /Roche/
1 SEX M
1 FAMC @F1@
1 FAMS @F4@
0 @B1@ INDI
1 NAME Lise /Pont/
1 SEX F
1 FAMC @F2@
1 FAMS @F3@
0 @B2@ INDI
1 NAME Emma /Pont/
1 SEX F
1 FAMC @F2@
1 FAMS @F4@
0 @X@ INDI
1 NAME Ivan /Roche/
1 SEX M
1 BIRT
2 DATE 10 JUN 1850
2 PLAC Cluny, 71
1 OCCU Tisserand
1 RESI
2 DATE 1880
2 PLAC Tournus, 71
1 DEAT
2 DATE 9 JUN 1900
1 FAMC @F3@
0 @Y@ INDI
1 NAME Zoe /Roche/
1 SEX F
1 BIRT
2 DATE 1855
2 PLAC Cluny, 71250, Saône-et-Loire, France
1 OCCU tisserand
1 RESI
2 DATE 1880
2 PLAC Tournus
1 DEAT
2 DATE 1870
1 FAMC @F4@
0 @Z@ INDI
1 NAME Hugo /Seul/
1 SEX M
1 BIRT
2 DATE 1700
1 DEAT
2 DATE 1750
0 @F1@ FAM
1 HUSB @GA@
1 WIFE @GB@
1 CHIL @A1@
1 CHIL @A2@
0 @F2@ FAM
1 HUSB @GC@
1 WIFE @GD@
1 CHIL @B1@
1 CHIL @B2@
0 @F3@ FAM
1 HUSB @A1@
1 WIFE @B1@
1 CHIL @X@
0 @F4@ FAM
1 HUSB @A2@
1 WIFE @B2@
1 CHIL @Y@
0 TRLR
''';

void main() {
  setUp(() => isFrench = true);
  final t = FamilyTree(parseGedcom(_double));
  Person p(String id) => t.persons[id]!;
  bool agree(String a, String b) => Pair.datesAgree(GedDate.parse(a), GedDate.parse(b));

  test('deux lignes descendent des ancêtres communs', () {
    final q = Pair(p('X'), p('Y'));
    final (heads, left, right) = q.lines!;
    expect({...heads, for (final l in q.otherLines) ...l}.map((x) => x.id).toSet(), {'GA', 'GB', 'GC', 'GD'});
    expect(left.length, 2);
    expect(right.length, 2);
    expect(left.last, p('X'));
    expect(right.last, p('Y'));
    expect(left.first.lineParents, contains(heads.first));
    expect(right.first.lineParents, contains(heads.first));
  });

  test('le second couple d’ancêtres communs compte une fois', () {
    expect(Pair(p('X'), p('Y')).otherLines.map((l) => l.length), [2]);
  });

  test('un ancêtre direct n’a qu’une ligne', () {
    final q = Pair(p('GA'), p('X'));
    final (heads, left, right) = q.lines!;
    expect(heads, [p('GA')]);
    expect(left, isEmpty);
    expect(right, [p('A1'), p('X')]);
    expect(q.otherLines, isEmpty);
  });

  test('sans lien', () {
    final q = Pair(p('X'), p('Z'));
    expect(q.lines, isNull);
    expect(q.otherLines, isEmpty);
    expect(q.together, isNull);
    expect(q.places, isEmpty);
    expect(q.clashes, hasLength(1));
  });

  test('vies, écart et âges', () {
    final q = Pair(p('X'), p('Y'));
    expect(q.gap, 5);
    expect(q.together, (1855, 1870));
    expect(Pair.age(p('X'), p('X').deathDate), (49, true), reason: 'la veille de ses 50 ans');
    expect(Pair.age(p('Y'), p('Y').deathDate), (15, false));
    expect(Pair.age(p('Z'), p('GA').deathDate), isNull);
  });

  test('lieux et métiers communs, malgré l’écriture', () {
    final q = Pair(p('X'), p('Y'));
    expect(q.places.map((s) => s.name), ['Tournus, 71', 'Cluny, 71']);
    expect(q.places.map((s) => s.together), [true, false]);
    expect(q.jobs, ['Tisserand']);
  });

  test('deux dates conciliables', () {
    expect(agree('12 MAR 1850', '1850'), isTrue);
    expect(agree('12 MAR 1850', 'MAR 1850'), isTrue);
    expect(agree('12 MAR 1850', '13 MAR 1850'), isFalse);
    expect(agree('ABT 1850', '1854'), isTrue);
    expect(agree('ABT 1850', '1860'), isFalse);
    expect(agree('BEF 1850', '1840'), isTrue);
    expect(agree('BEF 1850', '1851'), isFalse);
    expect(agree('AFT 1850', '1900'), isTrue);
    expect(agree('BET 1850 AND 1860', '1857'), isTrue);
    expect(agree('BET 1850 AND 1860', '1861'), isFalse);
    expect(agree('@#DFRENCH R@ 1 VEND 1', '22 SEP 1792'), isTrue);
    expect(agree('@#DFRENCH R@ VEND 1', '10 OCT 1792'), isTrue);
    expect(agree('@#DFRENCH R@ 2', 'MAR 1794'), isTrue);
  });

  test('homme et femme ne sont pas un doublon', () {
    expect(Pair(p('X'), p('Y')).clashes.any((s) => s.contains('homme')), isTrue);
    expect(Pair(p('A1'), p('GA')).clashes, hasLength(1), reason: 'un fils et son père');
  });
}
