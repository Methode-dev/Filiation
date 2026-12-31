import 'dart:io';

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/deed.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/model/witness.dart';
import 'package:flutter_test/flutter_test.dart';

FamilyTree ged(String body) => FamilyTree(parseGedcom('0 HEAD\n1 GEDC\n2 VERS 5.5.1\n$body\n0 TRLR\n'));

/// Jean Morel et Anne Petit, parents de Paul ; un autre Jean Morel sans famille.
FamilyTree small() => ged('''
0 @I1@ INDI
1 NAME Jean /Morel/
1 SEX M
1 BIRT
2 DATE 1820
1 FAMS @F1@
0 @I2@ INDI
1 NAME Anne /Petit/
1 SEX F
1 FAMS @F1@
0 @I3@ INDI
1 NAME Paul /Morel/
1 SEX M
1 BIRT
2 DATE 1850
1 FAMC @F1@
0 @I4@ INDI
1 NAME Jean /Morel/
1 SEX M
0 @F1@ FAM
1 HUSB @I1@
1 WIFE @I2@
1 CHIL @I3@''');

void put(Deed d, Who w, String given, [String surname = '', String? id]) => d[w]
  ..given = given
  ..surname = surname
  ..personId = id;

FamilyTree save(FamilyTree t, Deed d, {List<String> Function(TreeEdit)? images}) {
  final i = DeedIndex(t);
  expect(d.problems(i), isEmpty);
  final said = d.preview(i), before = flat(t);
  late List<(Effect, String)> done;
  final next = t.edit((e) => done = d.apply(e, i, images: images));
  if (images == null) expect(said, done, reason: 'l’aperçu dit ce qui est fait');
  expect(flat(t), before, reason: 'l’aperçu et l’ajout ne touchent pas l’ancien arbre');
  return next;
}

String flat(FamilyTree t) => writeGedcom(t.roots);
Person named(FamilyTree t, String n) => t.persons.values.singleWhere((p) => p.name == n);

void main() {
  setUp(() => isFrench = true);

  test('un mariage entier dans un arbre vide de ces noms', () {
    final d = Deed(DeedKind.marriage)
      ..date = '12 février 1874'
      ..place = 'Cluny, 71'
      ..title = 'Mariages Cluny 1873-1877'
      ..page = 'acte 9'
      ..transcript = 'L’an mil huit cent soixante-quatorze…'
      ..present = [Present(Role.witness, 'Luc Roy'), Present(Role.witness, 'Jean Morel', personId: 'I4')];
    put(d, Who.main, 'Louis', 'Garnier');
    d[Who.main]
      ..born = '26 ans'
      ..job = 'maçon';
    put(d, Who.father, 'Pierre');
    d[Who.father].dead = true;
    put(d, Who.mother, 'Marie', 'Blanc');
    put(d, Who.spouse, 'Rose', 'Chevalier');
    d[Who.spouse].born = '3 mai 1852';
    put(d, Who.spouseMother, 'Jeanne', 'Colin');
    final t = save(small(), d);
    final louis = named(t, 'Louis Garnier'), rose = named(t, 'Rose Chevalier'), pierre = named(t, 'Pierre Garnier');
    expect(t.persons.length, 9);
    expect(louis.parents.map((p) => p.name), unorderedEquals(['Pierre Garnier', 'Marie Blanc']));
    expect(rose.mother!.name, 'Jeanne Colin');
    expect(rose.isFemale, isTrue);
    final m = louis.families.single;
    expect(m.partners, containsAll([louis, rose]));
    expect(m.marriage!.date!.gedcom, '12 FEB 1874');
    expect(m.marriage!.citations.single.quote, startsWith('L’an mil'));
    expect(m.witnesses(m.marriage).map((w) => (w.name, w.person?.id)), [('Luc Roy', null), ('Jean Morel', 'I4')]);
    expect(louis.birth!.date!.gedcom, 'ABT 1848');
    expect(rose.birth!.date!.gedcom, '3 MAY 1852');
    expect(louis.occupations, ['maçon']);
    expect(pierre.death!.date!.gedcom, 'BEF 12 FEB 1874');
    expect(t.sources.length, 1);
    for (final p in [louis, rose, pierre, named(t, 'Marie Blanc'), named(t, 'Jeanne Colin')]) {
      expect(p.sourced, isTrue, reason: p.name);
    }
    // Relu depuis le fichier, rien ne change.
    expect(flat(FamilyTree(parseGedcom(flat(t)))), flat(t));
  });

  test('la famille fait reconnaître les fiches', () {
    final t = small(), i = DeedIndex(t);
    final d = Deed(DeedKind.birth)
      ..date = '4 mars 1853'
      ..place = 'Cluny, 71';
    put(d, Who.main, 'Lucie', 'Morel');
    put(d, Who.father, 'Jean');
    expect(d.find(i, Who.father).maybe.map((p) => p.id), ['I1', 'I4'], reason: 'deux Jean Morel : il faut choisir');
    expect(d.problems(i), hasLength(1));
    put(d, Who.mother, 'Anne', 'Petit');
    expect(d.find(i, Who.father).person?.id, 'I1');
    expect(d.find(i, Who.mother).person?.id, 'I2');
    final n = save(t, d);
    expect(n.persons.length, 5);
    expect(n.families.length, 1);
    expect(n.persons['I3']!.siblings.single.name, 'Lucie Morel');
  });

  test('un homonyme aux parents différents n’est pas repris', () {
    final d = Deed(DeedKind.marriage)..date = '1874';
    put(d, Who.main, 'Paul', 'Morel');
    put(d, Who.father, 'Antoine', 'Morel');
    put(d, Who.spouse, 'Zoé', 'Roy');
    final f = d.find(DeedIndex(small()), Who.main);
    expect(f.person, isNull);
    expect(f.maybe, isEmpty);
    // La même fiche choisie à la main : le désaccord bloque.
    d[Who.main].personId = 'I3';
    expect(d.problems(DeedIndex(small())).single, contains('déjà Jean Morel pour père'));
  });

  test('un acte précise la fiche, ou garde les deux versions', () {
    Deed birth(String date) {
      final d = Deed(DeedKind.birth)..date = date;
      put(d, Who.main, 'Paul', 'Morel', 'I3');
      return d;
    }

    expect(save(small(), birth('7 juin 1850')).persons['I3']!.birth!.date!.gedcom, '7 JUN 1850');
    final d = birth('7 juin 1851');
    expect(d.preview(DeedIndex(small())).single.$1, Effect.warn);
    final p = save(small(), d).persons['I3']!;
    expect(p.events.where((e) => e.tag == 'BIRT').map((e) => e.date!.gedcom), ['1850', '7 JUN 1851']);
    // Un âge approximatif ne remplace pas une date.
    final m = Deed(DeedKind.death)..date = '1 mai 1900';
    put(m, Who.main, 'Paul', 'Morel', 'I3');
    m[Who.main].born = '48 ans';
    final q = save(small(), m).persons['I3']!;
    expect(q.birth!.date!.gedcom, '1850');
    expect(q.death!.date!.gedcom, '1 MAY 1900');
  });

  test('décès : le conjoint et les parents se rattachent', () {
    final d = Deed(DeedKind.death)
      ..date = '2 janvier 1910'
      ..title = 'Décès Cluny';
    put(d, Who.main, 'Paul', 'Morel');
    put(d, Who.father, 'Jean', 'Morel');
    put(d, Who.mother, 'Anne', 'Petit');
    put(d, Who.spouse, 'Berthe', 'Roux');
    d[Who.main].sex = 'M';
    final t = save(small(), d);
    expect(t.persons.length, 5);
    expect(t.persons['I3']!.partners.single.name, 'Berthe Roux');
    expect(t.persons['I3']!.families.single.marriage, isNull);
    expect(t.persons['I3']!.death!.citations, hasLength(1));
  });

  test('second parent ajouté à une famille connue', () {
    final t = ged('''
0 @I1@ INDI
1 NAME Jean /Morel/
1 SEX M
1 FAMS @F1@
0 @I3@ INDI
1 NAME Paul /Morel/
1 SEX M
1 FAMC @F1@
0 @F1@ FAM
1 HUSB @I1@
1 CHIL @I3@''');
    final d = Deed(DeedKind.baptism)..date = '3 mars 1850';
    put(d, Who.main, 'Paul', 'Morel');
    put(d, Who.father, 'Jean', 'Morel');
    put(d, Who.mother, 'Anne', 'Petit');
    final n = save(t, d);
    expect(n.families.length, 1);
    expect(n.persons['I3']!.mother!.name, 'Anne Petit');
  });

  test('l’image suit chaque fait, l’acte recopié une seule fois', () {
    final d = Deed(DeedKind.baptism)
      ..date = '5 mai 1853'
      ..title = 'Baptêmes'
      ..transcript = 'Texte';
    put(d, Who.main, 'Lucie', 'Morel');
    d[Who.main].born = '4 mai 1853';
    final t = save(small(), d, images: (e) {
      final id = e.create('OBJE');
      e.rec(id).add('FILE', 'medias/acte.jpg');
      return ['@$id@'];
    });
    final p = named(t, 'Lucie Morel');
    expect(p.allCitations, hasLength(2));
    expect(p.allCitations.every((c) => c.hasImage), isTrue);
    expect(p.allCitations.map((c) => c.quote).nonNulls, ['Texte']);
  });

  test('âges', () {
    expect(readAge('35'), 35);
    expect(readAge('35 ans'), 35);
    expect(readAge('6 mois'), .5);
    expect(readAge('1874'), isNull);
    expect(readAge('3 mai 1852'), isNull);
  });

  test('aller et retour, acte suivant', () {
    final d = Deed(DeedKind.burial)
      ..date = '1780'
      ..place = 'Cluny'
      ..title = 'BMS'
      ..present = [Present(Role.other, 'Luc', other: 'curé')];
    put(d, Who.main, 'Anne', 'Petit', 'I2');
    expect(Deed.fromJson(d.toJson())!.toJson(), d.toJson());
    expect(d.next().title, 'BMS');
    expect(d.next()[Who.main].isEmpty, isTrue);
    expect(Deed.fromJson({'type': 'x'}), isNull);
  });

  test('vrai arbre : rapide, et relit ses propres actes', () {
    final f = File(Platform.environment['GED'] ?? 'assets/exemple.ged');
    final t = FamilyTree(parseGedcom(f.readAsStringSync())), i = DeedIndex(t);
    var asked = 0, right = 0, wrong = 0;
    final clock = Stopwatch()..start();
    for (final m in t.families.values) {
      final h = m.husband, w = m.wife;
      if (h == null || w == null || h.given.isEmpty || w.given.isEmpty || h.surname.isEmpty || w.surname.isEmpty) continue;
      final d = Deed(DeedKind.marriage)..date = m.marriage?.date?.label ?? '';
      put(d, Who.main, h.given, h.surname);
      put(d, Who.spouse, w.given, w.surname);
      asked++;
      final x = d.find(i, Who.main).person;
      if (x == h) right++;
      if (x != null && x != h) wrong++;
    }
    final per = clock.elapsedMilliseconds / (asked == 0 ? 1 : asked);
    // ignore: avoid_print
    print('$asked couples, $right retrouvés, $wrong confondus, ${per.toStringAsFixed(1)} ms chacun');
    expect(right / asked, greaterThan(.8));
    expect(wrong / asked, lessThan(.02));
    expect(per, lessThan(40));
  });
}
