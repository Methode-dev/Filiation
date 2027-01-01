import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/proof.dart';
import 'package:filiation/model/register.dart';
import 'package:filiation/model/tree.dart';
import 'package:flutter_test/flutter_test.dart';

FamilyTree tree(String body) => FamilyTree(parseGedcom('0 HEAD\n1 GEDC\n2 VERS 5.5.1\n$body\n0 TRLR\n'));
extension on FamilyTree {
  Register get reg => Registers.of(this)['S1']!;
  Expected? who(String id, [Sought s = Sought.birth, bool wide = false]) => Registers.of(this).expected(reg, wide: wide).where((e) => e.missing.owner.id == id && e.missing.sought == s).firstOrNull;
  FamilyTree get again => FamilyTree(parseGedcom(writeGedcom(roots)));
}

/// Deux sœurs nées en 1773 et un couple dont le premier enfant naît fin 1774.
const people = '0 @A@ INDI\n1 NAME Anne /Moreau/\n1 SEX F\n1 BIRT\n2 DATE 1773\n2 PLAC Tournus, 71\n1 DEAT Y\n1 FAMC @F0@\n'
    '0 @B@ INDI\n1 NAME Barbe /Moreau/\n1 SEX F\n1 BIRT\n2 DATE 1773\n1 DEAT Y\n1 FAMC @F0@\n'
    '0 @P@ INDI\n1 NAME Pierre /Moreau/\n1 SEX M\n1 BIRT\n2 DATE 1745\n1 FAMS @F0@\n'
    '0 @M@ INDI\n1 NAME Marie /Petit/\n1 SEX F\n1 BIRT\n2 DATE 1750\n2 PLAC Uchizy, 71\n1 FAMS @F0@\n'
    '0 @C@ INDI\n1 NAME Claude /Roux/\n1 SEX M\n1 BIRT\n2 DATE 1750\n1 FAMS @F1@\n'
    '0 @D@ INDI\n1 NAME Denise /Blanc/\n1 SEX F\n1 BIRT\n2 DATE 1754\n1 FAMS @F1@\n'
    '0 @E@ INDI\n1 NAME Edme /Roux/\n1 SEX M\n1 BIRT\n2 DATE 12 DEC 1774\n2 PLAC Tournus, 71\n1 FAMC @F1@\n'
    '0 @F0@ FAM\n1 HUSB @P@\n1 WIFE @M@\n1 CHIL @A@\n1 CHIL @B@\n'
    '0 @F1@ FAM\n1 HUSB @C@\n1 WIFE @D@\n1 CHIL @E@\n';
const register = '0 @S1@ SOUR\n1 TITL Tournus 1770-1780\n1 _REGI\n2 _COMM Tournus, 71\n2 _ACTS BAPM,MARR,BURI\n2 DATE FROM 1770 TO 1780\n2 _IMGS 100\n2 _MARK 10\n3 DATE JAN 1771\n2 _MARK 30\n3 DATE JAN 1773\n2 _MARK 42\n3 DATE JAN 1774\n2 _MARK 60\n3 DATE JAN 1776\n';

void main() {
  setUp(() => isFrench = true);

  test('un registre se lit et s’écrit dans la fiche de sa source', () {
    final t = tree('$people${'0 @S1@ SOUR\n1 TITL Tournus\n'}').edit((e) {
      writeRegister(e, 'S1', places: ['Tournus, 71', 'Plottes, 71'], acts: {ActType.baptism, ActType.table}, from: 1770, to: 1780, images: 212, address: 'https://archives.example/v/12');
      setMark(e, 'S1', 48, 'JAN 1773');
      addReading(e, 'S1', 40, 62, by: 'Anne', remark: 'Encre pâle');
      setFlaw(e, 'S1', 51, false);
      addLater(e, 'S1', 55, 'Mariage Roux');
    }).again;
    final r = t.reg;
    expect(r.places, ['Tournus, 71', 'Plottes, 71']);
    expect(r.acts, {ActType.baptism, ActType.table});
    expect((r.from, r.to, r.images, r.address), (1770, 1780, 212, 'https://archives.example/v/12'));
    expect((r.marks.single.$1, r.readings.single.to, r.readings.single.by), (48, 62, 'Anne'));
    expect(r.flaws, {51: false});
    expect(r.later, [(55, 'Mariage Roux')]);
    expect(t.sources.length, 1);
    final gone = t.edit((e) => dropRegister(e, 'S1'));
    expect(writeGedcom(gone.roots), isNot(contains('_REGI')));
  });

  test('l’image s’estime entre deux repères en ordre, jamais autrement', () {
    final r = tree('$people$register').reg;
    expect(r.estimate(1772.0), 20);
    expect(r.estimate(1769), isNull);
    expect(r.estimate(1778), isNull);
    expect(r.dateAt(20), closeTo(1772, .01));
    final bad = tree('$people${register}2 _MARK 70\n3 DATE JAN 1772\n').reg;
    expect((bad.ordered, bad.estimate(1772), bad.dateAt(20)), (false, null, null));
    expect(bad.useful(1773, 1774), (1, 100), reason: 'sans ordre, tout le registre est utile');
  });

  test('qui chercher, et pourquoi', () {
    final t = tree('$people$register');
    final a = t.who('A')!, b = t.who('B')!, f = t.who('F1', Sought.marriage)!;
    expect((a.rank, a.placeWhy), (0, 'lieu de naissance connu'));
    expect(b.placeWhy, contains('Anne, même fratrie'));
    expect(a.useful, (10, 60), reason: 'du repère d’avant 1773 au premier après le début de 1774');
    expect(f.why, 'mariage avant 12 décembre 1774, premier enfant né ici');
    expect(f.missing.to, closeTo(1774.95, .05));
    expect(t.who('F1', Sought.marriage, true)!.useful!.$2, 100);
    expect(t.who('M'), isNull, reason: 'née à Uchizy, et avant le registre');
  });

  test('une lecture ciblée ne vaut que pour sa recherche, une complète pour tous', () {
    final t = tree('$people$register');
    final one = t.edit((e) => addReading(e, 'S1', 10, 60, questions: [questionFor(e, t.who('A')!.missing)])).again;
    expect((one.who('A')!.done, one.who('B')!.done, one.who('B')!.read), (true, false, 0));
    expect(one.who('A')!.status, 'Absent du registre');
    final all = t.edit((e) => addReading(e, 'S1', 10, 60));
    expect((all.who('A')!.done, all.who('B')!.done), (true, true));
    final part = t.edit((e) => addReading(e, 'S1', 20, 40));
    expect((part.who('A')!.status, part.who('A')!.left), ('Non trouvé dans 21 images sur 51', 30));
    // La même question sert deux fois ; son texte peut changer.
    final again = one.edit((e) => addReading(e, 'S1', 61, 70, questions: [questionFor(e, one.who('A')!.missing)]));
    expect(again.persons['A']!.research, hasLength(1));
  });

  test('une image illisible empêche de dire « absent »', () {
    final t = tree('$people$register').edit((e) {
      addReading(e, 'S1', 10, 60);
      setFlaw(e, 'S1', 33, false);
    });
    final a = t.who('A')!;
    expect((a.done, a.absent, a.read, a.flawed), (true, false, 50, 1));
    expect(a.status, contains('50 images sur 51'));
  });

  test('sans nombre d’images, rien n’est dit absent', () {
    final t = tree('$people${register.replaceFirst('2 _IMGS 100\n', '')}').edit((e) => addReading(e, 'S1', 1, 60));
    expect((t.who('A')!.done, t.who('A')!.left), (false, null));
  });

  test('un acte déjà cité n’est plus attendu ; un arbre de tiers ne compte pas', () {
    String with_(int q) => people.replaceFirst('2 PLAC Tournus, 71\n', '2 PLAC Tournus, 71\n2 SOUR @S1@\n3 QUAY $q\n');
    expect(tree('${with_(3)}$register').who('A'), isNull);
    expect(tree('${with_(1)}$register').who('A'), isNotNull);
  });

  test('le registre où chercher vient avec l’acte à consolider', () {
    final t = tree('$people$register'), w = wanted(Proofs.of(t), t.persons['A']!).firstWhere((w) => w.tag == 'BIRT');
    final l = Registers.of(t).whereToLook(w);
    expect((l.single.register.title, l.single.left), ('Tournus 1770-1780', 51));
  });
}
