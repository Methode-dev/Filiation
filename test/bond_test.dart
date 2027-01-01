import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/bond.dart';
import 'package:filiation/model/checks.dart';
import 'package:filiation/model/compare.dart';
import 'package:filiation/model/kinship.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/report/print_tree.dart';
import 'package:filiation/report/report.dart';
import 'package:filiation/report/writers.dart';
import 'package:flutter_test/flutter_test.dart';

/// Zoé (Z) : parents de naissance P et M dans F, parents adoptifs A et B dans G.
FamilyTree tree({String z = '1 FAMC @F@\n1 FAMC @G@\n2 PEDI adopted', String f = '1 CHIL @Z@', String g = '1 CHIL @Z@', String version = '5.5.1', String born = '1990'}) {
  String who(String id, String name, String sex, String year, String links) => '0 @$id@ INDI\n1 NAME $name\n1 SEX $sex\n1 BIRT\n2 DATE $year\n1 DEAT Y\n$links';
  return FamilyTree(parseGedcom([
    '0 HEAD\n1 GEDC\n2 VERS $version',
    who('Z', 'Zoé /Petit/', 'F', born, z),
    who('P', 'Paul /Petit/', 'M', '1960', '1 FAMS @F@'), who('M', 'Marie /Roux/', 'F', '1962', '1 FAMS @F@'),
    who('A', 'Alain /Morel/', 'M', '1950', '1 FAMS @G@\n1 FAMC @H@'), who('B', 'Berthe /Colin/', 'F', '1952', '1 FAMS @G@'),
    who('X', 'Xavier /Morel/', 'M', '1920', '1 FAMS @H@'),
    '0 @F@ FAM\n1 HUSB @P@\n1 WIFE @M@\n$f', '0 @G@ FAM\n1 HUSB @A@\n1 WIFE @B@\n$g', '0 @H@ FAM\n1 HUSB @X@\n1 CHIL @A@', '0 TRLR'
  ].join('\n')));
}

FamilyTree again(FamilyTree t) => FamilyTree(parseGedcom(writeGedcom(t.roots)));
(Bond?, Bond?) said(FamilyTree t, String fam) {
  final f = t.families[fam]!, z = t.persons['Z']!;
  return (f.stated(z, f.husband!), f.stated(z, f.wife!));
}

void main() {
  setUp(() => isFrench = true);
  Person of(FamilyTree t, String id) => t.persons[id]!;

  test('lecture des écritures connues', () {
    expect(said(tree(), 'G'), (Bond.adopted, Bond.adopted));
    expect(said(tree(), 'F'), (null, null));
    expect(said(tree(version: '7.0', z: '1 FAMC @G@\n2 PEDI FOSTER'), 'G'), (Bond.foster, Bond.foster));
    expect(said(tree(g: '1 CHIL @Z@\n2 _FREL Step\n2 _MREL Natural'), 'G'), (Bond.step, Bond.birth));
    // L'acte d'adoption précise qui a adopté.
    expect(said(tree(z: '1 FAMC @G@\n2 PEDI adopted\n1 ADOP\n2 FAMC @G@\n3 ADOP HUSB'), 'G'), (Bond.adopted, Bond.birth));
    expect(said(tree(z: '1 FAMC @G@\n1 ADOP Y\n2 FAMC @G@'), 'G'), (Bond.adopted, Bond.adopted));
  });

  test('écrire puis relire toutes les combinaisons', () {
    for (final version in ['5.5.1', '7.0']) {
      for (final start in ['1 FAMC @G@', '1 FAMC @G@\n2 PEDI adopted\n1 ADOP\n2 FAMC @G@\n3 ADOP BOTH']) {
        for (final a in Bond.values) {
          for (final b in Bond.values) {
            final t = again(tree(z: start, version: version).edit((e) => writeBonds(e, 'G', 'Z', {'A': a, 'B': b})));
            expect(said(t, 'G'), (a, b), reason: '$version $a $b');
          }
        }
      }
    }
    final one = tree().edit((e) => writeBonds(e, 'G', 'Z', {'B': Bond.birth}));
    expect(said(again(one), 'G'), (Bond.adopted, Bond.birth), reason: 'l’autre parent ne change pas');
  });

  test('une seule lignée à la fois, au choix', () {
    final t = tree(), z = of(t, 'Z');
    expect((z.father!.id, z.mother!.id), ('P', 'M'));
    expect(z.parents.map((p) => p.id), ['P', 'M', 'A', 'B']);
    expect(ancestors(z).keys.map((p) => p.id).toSet(), {'Z', 'P', 'M'});
    final other = again(t.edit((e) => followLine(e, 'Z', 'G'))), y = of(other, 'Z');
    expect((y.father!.id, y.mother!.id), ('A', 'B'));
    expect(sosaNumbers(y)[of(other, 'X')], BigInt.from(4));
    expect(said(other, 'G'), (Bond.adopted, Bond.adopted));
    // Rien d'expliqué : comme avant, les deux familles comptent.
    expect(of(tree(z: '1 FAMC @F@\n1 FAMC @G@'), 'Z').lineParents.length, 4);
  });

  test('beau-père et famille d’accueil ne sont pas des ancêtres', () {
    for (final w in ['Step', 'Foster']) {
      final z = of(tree(z: '1 FAMC @G@', f: '1 NOTE rien', g: '1 CHIL @Z@\n2 _FREL $w'), 'Z');
      expect((z.father, z.mother!.id), (null, 'B'));
      expect(ancestors(z).length, 2);
    }
  });

  test('noms des liens', () {
    final t = tree(), k = Kinship(of(t, 'Z'));
    expect(k.relation(of(t, 'P')), 'Père de Zoé');
    expect(k.relation(of(t, 'A')), 'Père adoptif de Zoé');
    final u = t.edit((e) => followLine(e, 'Z', 'G')), l = Kinship(of(u, 'Z'));
    expect(l.relation(of(u, 'A')), 'Père adoptif de Zoé');
    expect(l.relation(of(u, 'X')), 'Grand-père de Zoé, par adoption');
    expect(l.relation(of(u, 'M')), 'Mère de naissance de Zoé');
    expect(Kinship(of(u, 'X')).relation(of(u, 'Z')), 'Petite-fille de Xavier, par adoption');
    expect(Kinship(of(u, 'A')).relation(of(u, 'Z')), contains('adoption'));
  });

  test('anomalies : une famille expliquée n’en est pas une', () {
    Set<Rule> rules(FamilyTree t) => {for (final i in checkTree(t)) i.rule};
    expect(rules(tree()), isNot(contains(Rule.severalParents)));
    expect(rules(tree(z: '1 FAMC @F@\n1 FAMC @G@')), contains(Rule.severalParents));
    // Adopter à soixante-dix ans n'a rien d'anormal.
    expect(rules(tree(born: '2022')), isNot(contains(Rule.bornAfterParent)));
    final late = checkTree(tree(born: '2022')).where((i) => i.rule == Rule.oldParent).expand((i) => i.persons).map((p) => p.id);
    expect(late, isNot(contains('B')));
  });

  test('situation à la naissance', () {
    var t = tree(z: '1 FAMC @G@', f: '1 NOTE rien', g: '1 CHIL @Z@\n2 _FREL Step');
    expect(gaps(of(t, 'Z')).join(), contains('le père'));
    t = again(t.edit((e) => writeStatus(e.rec('Z'), BirthStatus.fatherUnknown, true)));
    expect(of(t, 'Z').status(BirthStatus.fatherUnknown), isTrue);
    expect(gaps(of(t, 'Z')).join(), isNot(contains('père')));
    t = again(t.edit((e) => writeStatus(e.rec('Z'), BirthStatus.fatherUnknown, false)));
    expect(of(t, 'Z').node.child('FACT'), isNull);
    final old = tree(z: '1 EVEN\n2 TYPE Enfant naturel');
    expect(of(old, 'Z').status(BirthStatus.natural), isTrue);
  });

  test('ajouter un parent adoptif, puis le second, puis un conjoint existant', () {
    var t = tree(z: '1 FAMC @F@', g: '1 NOTE rien');
    t = t.edit((e) => adoptBy(e, 'Z', 'X'));
    t = t.edit((e) => adoptBy(e, 'Z', 'B'));
    final z = of(t, 'Z');
    expect(z.parentFamilies.length, 2);
    expect(z.parentFamilies.last.partners.map((p) => p.id).toSet(), {'X', 'B'});
    expect(z.bondWith(of(t, 'B')), Bond.adopted);
    expect(z.father!.id, 'P');
    // Le mari de la mère adopte : il rejoint le couple qu'il forme avec elle.
    var u = tree(z: '1 FAMC @F@', g: '1 NOTE rien').edit((e) => e.family(partners: ['X', 'M']));
    u = again(u.edit((e) => adoptBy(e, 'Z', 'X')));
    expect(of(u, 'Z').parentFamilies.last.partners.map((p) => p.id).toSet(), {'X', 'M'});
    expect((of(u, 'Z').bondWith(of(u, 'X')), of(u, 'Z').bondWith(of(u, 'M'))), (Bond.adopted, Bond.birth));
  });

  test('comparer : le lien arrive avec sa nature', () {
    final plain = tree(z: '1 FAMC @F@\n1 FAMC @G@');
    final c = Comparison(plain, tree());
    expect(c.conflicts, isEmpty);
    expect(said(again(plain.edit(c.applyTo)), 'G'), (Bond.adopted, Bond.adopted));
    // Une famille adoptive nouvelle s'ajoute sans détacher les parents de naissance.
    final alone = tree(z: '1 FAMC @F@', g: '1 NOTE rien');
    final d = Comparison(alone, tree());
    expect(d.conflicts, isEmpty);
    final m = of(again(alone.edit(d.applyTo)), 'Z');
    expect((m.father!.id, m.parentFamilies.length, m.bondWith(m.parentFamilies.last.husband!)), ('P', 2, Bond.adopted));
    final clash = Comparison(tree(), tree(z: '1 FAMC @F@\n1 FAMC @G@\n2 PEDI foster'));
    expect(clash.conflicts.length, 1);
  });

  test('rapports, impression et vivants masqués', () {
    final t = tree(), z = of(t, 'Z');
    String text(Person p, ReportKind k) => ReportBuilder(p, ReportOptions()).build(k).blocks.whereType<Para>().map((b) => b.plain).join('\n');
    expect(text(z, ReportKind.person), allOf(contains('père adoptif'), contains('père de naissance')));
    expect(text(of(t, 'A'), ReportKind.descent), contains('adoptée'));
    final u = t.edit((e) => followLine(e, 'Z', 'G'));
    expect(text(of(u, 'Z'), ReportKind.ahnentafel), contains('Filiation : Alain Morel'));
    expect(PrintKind.values, isNotEmpty);
    final now = tree(g: '1 CHIL @Z@\n2 _FREL Adopted').edit((e) => e.rec('Z').children.removeWhere((c) => c.tag == 'DEAT'));
    expect(now.persons['Z']!.maybeLiving, isTrue);
    final hidden = writeGedcom(partialTree(now, now.persons.values.toSet(), hideLiving: true).roots);
    expect(hidden, allOf(isNot(contains('PEDI')), isNot(contains('_FREL'))));
  });

  test('fusionner deux fiches ne double pas le lien', () {
    final t = tree().edit((e) {
      final id = e.create('INDI');
      e.rec(id)
        ..add('NAME', 'Zoé /Petit/')
        ..add('FAMC', '@G@');
      e.merge(id, 'Z');
    });
    final z = t.persons.values.firstWhere((p) => p.firstName == 'Zoé');
    expect(z.node.all('FAMC').length, 2);
    expect(z.parentFamilies.any((f) => f.explained(z)), isTrue);
  });
}
