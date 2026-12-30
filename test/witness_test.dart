import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/checks.dart';
import 'package:filiation/model/compare.dart';
import 'package:filiation/model/kinship.dart';
import 'package:filiation/model/search.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/model/witness.dart';
import 'package:filiation/report/report.dart';
import 'package:filiation/report/writers.dart';
import 'package:flutter_test/flutter_test.dart';

FamilyTree tree(String body, {String version = '5.5.1'}) => FamilyTree(parseGedcom('0 HEAD\n1 GEDC\n2 VERS $version\n$body\n0 TRLR'));
String brief(Rec r, [Event? e]) => r.witnesses(e).map((w) => '${w.label}=${w.name}${w.person == null ? '' : '*'}').join(', ');
FamilyTree again(FamilyTree t) => FamilyTree(parseGedcom(writeGedcom(t.roots)));

const village = '''
0 @A@ INDI
1 NAME Jean /Roux/
1 SEX M
1 BIRT
2 DATE 1850
1 DEAT Y
1 FAMS @F@
0 @B@ INDI
1 NAME Anne /Petit/
1 SEX F
1 DEAT Y
1 FAMS @F@
0 @T@ INDI
1 NAME Luc /Morel/
1 SEX M
1 BIRT
2 DATE 1845
1 DEAT Y
0 @V@ INDI
1 NAME Zoé /Vivante/
1 SEX F
1 BIRT
2 DATE 1990
0 @F@ FAM
1 HUSB @A@
1 WIFE @B@
1 MARR
2 DATE 1878
2 ASSO @T@
3 RELA Témoin
3 NOTE signe au registre
2 _ASSO Paul Costes
3 RELA Témoin''';

void main() {
  setUp(() => isFrench = true);
  final t = tree(village);
  Family fam(FamilyTree t) => t.families['F']!;

  test('écritures des différents logiciels', () {
    String one(String lines, {String version = '5.5.1'}) {
      final x = tree('0 @A@ INDI\n1 NAME A /A/\n1 BAPM\n$lines\n0 @M@ INDI\n1 NAME Luc /M/\n1 SEX M\n0 @W@ INDI\n1 NAME Eve /W/\n1 SEX F', version: version);
      return brief(x.persons['A']!, x.persons['A']!.baptism);
    }

    expect(one('2 ASSO @M@\n3 TYPE INDI\n3 RELA Parrain'), 'Parrain=Luc M*');
    expect(one('2 ASSO @W@\n3 RELA GODP'), 'Marraine=Eve W*');
    expect(one('2 ASSO @M@\n3 RELA witness'), 'Témoin=Luc M*');
    expect(one('2 ASSO @M@\n3 RELA Témoin@INDI:BAPM'), 'Témoin=Luc M*');
    expect(one('2 ASSO @M@\n3 RELA sage-femme'), 'Sage-femme=Luc M*');
    expect(one('2 _WITN Paul Costes'), 'Témoin=Paul Costes');
    expect(one('2 ASSO @VOID@\n3 PHRASE Paul Costes\n3 ROLE CLERGY', version: '7.0'), 'Officiant=Paul Costes');
    expect(one('2 ASSO @VOID@\n3 PHRASE Rose\n3 ROLE GODP\n4 PHRASE Marraine', version: '7.0'), 'Marraine=Rose');
    expect(one('2 ASSO @W@\n3 ROLE OTHER\n4 PHRASE nourrice', version: '7.0'), 'Nourrice=Eve W*');
    expect(one('2 ASSO @ABSENT@\n3 RELA Témoin'), '');
  });

  test('écrire puis relire, en 5.5.1 et en 7.0', () {
    for (final version in ['5.5.1', '7.0']) {
      final v7 = version == '7.0';
      for (final role in Role.values) {
        for (final id in ['T', null]) {
          final x = again(tree(village, version: version).edit((e) {
            final n = e.rec('A').add('BAPM').add('ASSO');
            writeWho(n, id: id, name: 'Paul Costes', v7: v7);
            writeRole(n, role, role == Role.other ? 'nourrice' : '', v7: v7);
          }));
          final w = x.persons['A']!.witnesses(x.persons['A']!.baptism).single;
          expect((w.role, w.person?.id, w.name, w.roleText), (role, id, id == null ? 'Paul Costes' : 'Luc Morel', role == Role.other ? 'nourrice' : ''), reason: '$version $role $id');
        }
      }
    }
  });

  test('la fiche du témoin mène à l’acte', () {
    final p = t.persons['T']!;
    final (r, e, w) = p.appearances.single;
    expect('${w.label}, ${recordTitle(r, e)}', 'Témoin, Mariage de Jean Roux et Anne Petit');
    expect(p.company.map((q) => q.id), ['A', 'B']);
    expect(Kinship(t.persons['A']!).relation(p), 'Témoin : Mariage de Jean Roux et Anne Petit');
    expect(checkTree(t).where((i) => i.rule == Rule.alone).map((i) => i.persons.single.id), ['V']);
  });

  test('un baptême connu par l’année suit la naissance', () {
    final p = tree('0 @A@ INDI\n1 NAME A /A/\n1 BAPM\n2 DATE 1850\n1 BIRT\n2 DATE 3 MAY 1850').persons['A']!;
    expect(lifeOrder(p.baptism!, p.birth!.date), greaterThanOrEqualTo(lifeOrder(p.birth!)));
  });

  test('recherche par le nom d’un témoin sans fiche', () {
    expect(SearchIndex(t).find('costes').map((p) => p.id).toSet(), {'A', 'B'});
  });

  test('supprimer la fiche garde le nom dans l’acte', () {
    final x = again(t.edit((e) => e.delete('T')));
    expect(brief(fam(x), fam(x).marriage), 'Témoin=Luc Morel, Témoin=Paul Costes');
    expect(fam(x).marriage!.node.child('_ASSO')!.text('NOTE'), 'signe au registre');
  });

  test('fusionner deux fiches garde les actes', () {
    final x = tree('$village\n0 @T2@ INDI\n1 NAME Luc /Morel/\n1 SEX M').edit((e) => e.merge('T2', 'T'));
    expect(x.persons['T2']!.appearances.length, 1);
    // Deux baptêmes identiques : les témoins des deux sont réunis.
    final y = tree('0 @A@ INDI\n1 NAME A /A/\n1 BAPM\n2 DATE 1850\n2 _ASSO Un\n3 RELA Parrain\n0 @B@ INDI\n1 NAME A /A/\n1 BAPM\n2 DATE 1850\n2 _ASSO Deux\n3 RELA Marraine')
        .edit((e) => e.merge('A', 'B'));
    expect(brief(y.persons['A']!, y.persons['A']!.baptism), 'Parrain=Un, Marraine=Deux');
  });

  test('comparer deux fichiers apporte les témoins', () {
    final bare = tree(village.replaceAll(RegExp(r'\n2 (ASSO|_ASSO)[^\n]*(\n3[^\n]*)*'), ''));
    expect(fam(bare).marriage!.node.children.length, 1);
    for (final version in ['5.5.1', '7.0']) {
      final other = tree(village, version: version);
      final c = Comparison(bare, other), x = again(bare.edit(c.applyTo));
      expect(brief(fam(x), fam(x).marriage), 'Témoin=Luc Morel*, Témoin=Paul Costes', reason: version);
      expect(Comparison(x, other).isEmpty, isTrue);
    }
  });

  test('exports : les vivants restent masqués', () {
    final x = tree('$village\n1 EVEN\n2 TYPE Noces\n2 DATE 2015\n2 _ASSO Nina Actuelle\n3 RELA Témoin\n2 ASSO @V@\n3 RELA Témoin');
    final a = x.persons['A']!;
    String text(ReportOptions o) => ReportBuilder(a, o).build(ReportKind.person).blocks.whereType<Para>().map((b) => b.plain).join('\n');
    expect(text(ReportOptions()), allOf(contains('Témoins : Luc Morel (°1845  +), Paul Costes'), contains('Nina Actuelle'), contains('Zoé')));
    expect(text(ReportOptions(hideLiving: true)), allOf(contains('Paul Costes'), isNot(contains('Nina')), isNot(contains('Zoé'))));
    expect(text(ReportOptions(witnesses: false)), isNot(contains('Costes')));

    final part = writeGedcom(partialTree(x, {a, x.persons['B']!}, {x.persons['V']!}).roots);
    expect(part, allOf(contains('_ASSO Luc Morel'), contains('Paul Costes'), isNot(contains('Nina')), isNot(contains('Zoé'))));
  });
}
