import 'dart:io';
import 'dart:math';

import 'package:filiation/gedcom/date.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/checks.dart';
import 'package:filiation/model/context.dart';
import 'package:filiation/model/crossings.dart';
import 'package:filiation/model/kinship.dart';
import 'package:filiation/model/proof.dart';
import 'package:filiation/model/register.dart';
import 'package:filiation/model/travels.dart';
import 'package:filiation/model/tree.dart';
import 'package:flutter_test/flutter_test.dart';

import 'travels_test.dart' as base;

/// Les résultats attendus ici ont été établis à la main, avant de lancer le code.
/// Une famille s'écrit « père+mère>enfant,enfant » ; « _ » pour un parent inconnu.
FamilyTree family(String couples, {String women = '', Map<String, String> facts = const {}, Map<String, String> unions = const {}, String more = ''}) {
  final up = <String, List<String>>{}, down = <String, List<String>>{}, all = <String>{}, fams = StringBuffer();
  for (final (i, c) in couples.trim().split(RegExp(r'\s+')).indexed) {
    final [pair, kids] = c.split('>');
    final [h, w] = pair.split('+');
    final l = kids.split(',').where((k) => k.isNotEmpty).toList();
    fams.write('0 @F$i@ FAM\n${h == '_' ? '' : '1 HUSB @$h@\n'}${w == '_' ? '' : '1 WIFE @$w@\n'}${l.map((k) => '1 CHIL @$k@\n').join()}${unions[pair] ?? ''}');
    for (final p in [h, w]) {
      if (p == '_') continue;
      all.add(p);
      (down[p] ??= []).add('F$i');
    }
    for (final k in l) {
      all.add(k);
      (up[k] ??= []).add('F$i');
    }
  }
  final f = women.split(' ').toSet();
  return FamilyTree(parseGedcom('0 HEAD\n1 GEDC\n2 VERS 5.5.1\n${[
    for (final p in all) '0 @$p@ INDI\n1 NAME $p /Test/\n1 SEX ${f.contains(p) ? 'F' : 'M'}\n${facts[p] ?? ''}${[for (final x in up[p] ?? const []) '1 FAMC @$x@\n'].join()}${[for (final x in down[p] ?? const []) '1 FAMS @$x@\n'].join()}'
  ].join()}$fams${more}0 @S1@ SOUR\n1 TITL Registre\n0 TRLR\n'));
}

final ev = base.ev;

void main() {
  setUp(() => isFrench = true);

  group('parenté', () {
    // Zoé au centre ; Gil et Ada grands-parents, Hugo et Iris leurs parents à lui.
    final t = family('Hugo+Iris>Gil,Tim Gil+Ada>Paul,Rose Paul+Anne>Zoé,Luc Paul+Eve>Marc _+Anne>Nina Tim+_>Max Max+_>Leo Rose+Jean>Cléo Cléo+_>Dan Luc+_>Tom Tom+_>Sam Zoé+Yves>Lou Lou+_>Kim Yves+_>Ugo',
        women: 'Iris Ada Rose Anne Zoé Eve Nina Cléo Lou');
    final k = Kinship(t.persons['Zoé']!);
    for (final (who, said) in const [
      ('Paul', 'Père de Zoé'), ('Anne', 'Mère de Zoé'), ('Gil', 'Grand-père de Zoé'), ('Iris', 'Arrière-grand-mère de Zoé'), //
      ('Luc', 'Frère de Zoé'), ('Marc', 'Demi-frère de Zoé'), ('Rose', 'Tante de Zoé'), ('Tim', 'Grand-oncle de Zoé'),
      ('Cléo', 'Cousine germaine de Zoé'), ('Dan', 'Cousin de Zoé au 5e degré'), ('Max', 'Cousin de Zoé au 5e degré'), ('Leo', 'Cousin issu de germain de Zoé'),
      ('Tom', 'Neveu de Zoé'), ('Sam', 'Petit-neveu de Zoé'), ('Lou', 'Fille de Zoé'), ('Kim', 'Petit-fils de Zoé'), ('Yves', 'Conjoint de Zoé'), ('Eve', 'Conjointe de Paul Test'),
      // Le père de Nina est inconnu : rien ne dit demi-sœur ou sœur.
      ('Nina', 'Sœur de Zoé'), ('Ugo', 'Parenté par alliance avec Zoé'),
    ]) {
      test('$who : $said', () => expect(k.relation(t.persons[who]!), said));
    }

    test('en anglais', () {
      isFrench = false;
      final k = Kinship(t.persons['Zoé']!);
      expect([for (final w in ['Marc', 'Iris', 'Tim', 'Sam', 'Cléo', 'Dan', 'Max', 'Leo']) k.relation(t.persons[w]!)],
          ['Half-brother of Zoé', 'Great-grandmother of Zoé', 'Great-uncle of Zoé', 'Great-nephew of Zoé', 'First cousin of Zoé', 'First cousin once removed of Zoé', 'First cousin once removed of Zoé', 'Second cousin of Zoé']);
    });

    test('implexe : le chemin le plus court nomme, chaque ancêtre compte une fois', () {
      // Gil est le père de Paul, et le grand-père d'Anne par Rose.
      final t = family('Gil+Ada>Paul,Rose _+Rose>Anne Paul+Anne>Zoé', women: 'Ada Rose Anne Zoé'), z = t.persons['Zoé']!, k = Kinship(z);
      expect(k.relation(t.persons['Gil']!), 'Grand-père de Zoé');
      expect(k.relation(t.persons['Rose']!), 'Grand-mère de Zoé', reason: 'grand-mère avant tante');
      expect({for (final e in sosaNumbers(z).entries) e.key.id: e.value.toInt()}, {'Zoé': 1, 'Paul': 2, 'Anne': 3, 'Gil': 4, 'Ada': 5, 'Rose': 7});
      final i = Impact(z);
      // Sans le lien Zoé-Paul, seul Paul tombe : Gil et Ada restent par Rose.
      expect(i.of([(z, t.persons['Paul']!)]), 1);
      expect(i.of([(z, t.persons['Anne']!)]), 2, reason: 'Anne et Rose');
    });
  });

  group('boucle de parenté', () {
    // Une erreur du fichier : Paul, fils de Gil, est aussi le père de Hugo, père de Gil.
    final t = family('Paul+_>Zoé,Hugo Gil+Ada>Paul Hugo+_>Gil', women: 'Ada Zoé');
    Link l(String a, String b) => (t.persons[a]!, t.persons[b]!);
    test('l’impact compte tous ceux qu’on perd', () {
      final i = Impact(t.persons['Zoé']!);
      expect(i.of([l('Zoé', 'Paul')]), 4, reason: 'Paul, Gil, Ada, Hugo');
      expect(i.of([l('Paul', 'Gil')]), 2, reason: 'Gil et Hugo ; Ada reste la mère de Paul');
      expect(i.of([l('Gil', 'Hugo')]), 1);
      expect(i.of([l('Hugo', 'Paul')]), 0);
    });
    test('les chemins et la parenté s’arrêtent', () {
      final all = Proofs.of(t);
      expect([for (final l in all.paths(t.persons['Zoé']!, t.persons['Hugo']!).single) l.$2.id], ['Paul', 'Gil', 'Hugo']);
      expect(Kinship(t.persons['Zoé']!).relation(t.persons['Hugo']!), 'Frère de Zoé', reason: 'le lien le plus court nomme');
      expect(wanted(all, t.persons['Zoé']!).map((w) => w.impact).first, 4);
    });
  });

  group('carte dans le temps', () {
    test('dix ans tout juste, puis onze', () {
      final t = base.one(ev('BIRT', '1800', 'Cluny') + ev('RESI', '1840', 'Lille') + ev('DEAT', '1870', 'Tournus')), p = t.tree.persons['I1']!;
      String at(int y) => switch (t.at(p, y, 10)) { null => '-', final w => '${w.sure.name} ${w.spot.name}' };
      expect([for (final y in [1799, 1800, 1810, 1811, 1829, 1830, 1840, 1850, 1851, 1859, 1860, 1870, 1871]) at(y)], [
        '-', 'proven Cluny', 'probable Cluny', 'unknown Cluny', 'unknown Cluny', 'probable Lille', 'proven Lille', 'probable Lille', 'unknown Lille', 'unknown Lille', 'probable Tournus', 'proven Tournus', '-' //
      ]);
    });
    test('un père mort avant la naissance n’y est pas', () {
      final t = Travels(family('Jean+Anne>Zoé', women: 'Anne Zoé', facts: {'Jean': ev('BIRT', '1800', 'Cluny') + ev('DEAT', '3 MAR 1830', 'Cluny'), 'Zoé': ev('BIRT', '9 OCT 1831', 'Lille')}), base.locate);
      expect([for (final x in t.of[t.tree.persons['Jean']!]!) x.year], [1800, 1830]);
    });
  });

  group('pays à une date', () {
    final eras = readEras(File('assets/contexte-historique.json').readAsStringSync(), {'BE', for (var i = 1; i < 96; i++) '$i'.padLeft(2, '0'), '2A', '2B', ...{for (final m in RegExp(r'"([A-Z]{2})"').allMatches(File('assets/contexte-historique.json').readAsStringSync())) m[1]!}..remove('FR')}).$1;
    final h = History(eras, (z) => RegExp(r'^\d|^2[AB]').hasMatch(z));
    for (final (town, zone, last, first) in const [
      // La dernière année à l'étranger, puis la première en France.
      ('Lille', '59', 1667, 1668), ('Solesmes', '59', 1678, 1679), ('Arras', '62', 1659, 1660), ('Besançon', '25', 1678, 1679), //
      ('Nancy', '54', 1766, 1767), ('Chambéry', '73', 1859, 1860), ('Nice', '06', 1859, 1860), ('Ajaccio', '2A', 1767, 1768),
      ('Avignon', '84', 1791, 1792), ('Mulhouse', '68', 1798, 1799), ('Metz', '57', 1918, 1919), ('Colmar', '68', 1944, 1945), ('Perpignan', '66', 1659, 1660),
    ]) {
      test('$town : étranger en $last, français en $first', () {
        final s = Spot(town, 0, 0, zone);
        expect(h.countryAt(s, last), isNotNull);
        expect(h.countryAt(s, first), isNull);
      });
    }
    test('la commune avant le département, « FR » seulement en France', () {
      expect(h.countryAt(const Spot('Mulhouse', 0, 0, '68'), 1700)!.title, contains('Mulhouse'));
      expect(h.countryAt(const Spot('Colmar', 0, 0, '68'), 1700), isNull);
      const e = Era(id: 'x', from: 1870, to: 1900, places: ['FR'], title: 'T');
      expect((h.touches(e, const Spot('Metz', 0, 0, '57'), 1870), h.touches(e, const Spot('Metz', 0, 0, '57'), 1871), h.touches(e, const Spot('Liège', 0, 0, 'BE'), 1880)), (true, false, false));
    });
    test('deux pays ne se disputent jamais la même année', () {
      final c = eras.where((e) => e.country).toList();
      for (final (i, a) in c.indexed) {
        for (final b in c.skip(i + 1)) {
          if (a.from <= b.to && b.from <= a.to) expect(a.places.toSet().intersection(b.places.toSet()), isEmpty, reason: '${a.id} et ${b.id}');
        }
      }
    });
  });

  group('registre', () {
    Expected look(String born, String marks, String reads, {int images = 100}) {
      final t = FamilyTree(parseGedcom('0 HEAD\n0 @A@ INDI\n1 NAME Anne /M/\n1 SEX F\n1 BIRT\n2 DATE $born\n2 PLAC Tournus, 71\n1 DEAT Y\n'
          '0 @S1@ SOUR\n1 TITL R\n1 _REGI\n2 _COMM Tournus, 71\n2 _ACTS BIRT\n2 DATE FROM 1770 TO 1780\n2 _IMGS $images\n$marks${reads}0 TRLR\n'));
      return Registers.of(t).expected(Registers.of(t)['S1']!).single;
    }

    String mark(int i, String d) => '2 _MARK $i\n3 DATE $d\n';
    String read(int a, int b, [String type = 'FULL']) => '2 _READ $a-$b\n3 TYPE $type\n';

    test('un repère au mois près peut suivre la naissance', () {
      // « Janvier 1773 » vu image 30 peut être le 25 : un acte du 10 serait avant.
      final m = mark(10, '3 MAR 1771') + mark(30, 'JAN 1773') + mark(50, 'JUN 1774');
      expect(look('10 JAN 1773', m, '').useful, (10, 50));
      expect(look('10 JAN 1773', m, read(30, 50)).absent, isFalse);
      expect(look('10 JAN 1773', m, read(10, 50)).absent, isTrue);
      expect(look('10 JAN 1773', mark(10, '3 MAR 1771') + mark(30, '9 JAN 1773') + mark(50, 'JUN 1774'), '').useful, (30, 50), reason: 'au jour près, l’image 30 suffit');
      expect(look('10 JUN 1773', mark(10, '1771') + mark(30, '1773') + mark(50, 'JUN 1774'), '').useful!.$1, 10, reason: '« 1773 » peut être décembre');
    });
    test('absent : toutes les images, toutes lisibles, et une vraie lecture', () {
      final m = mark(10, '3 MAR 1771') + mark(50, 'JUN 1774');
      expect(look('1773', m, '').absent, isFalse);
      expect(look('1773', m, read(10, 49)).absent, isFalse);
      expect(look('1773', m, read(10, 50)).absent, isTrue);
      expect(look('1773', m, read(10, 50, 'TARGET')).absent, isFalse, reason: 'ciblée sur quelqu’un d’autre');
      expect(look('1773', m, '${read(10, 50)}2 _FLAW 20\n3 TYPE ILLEGIBLE\n').absent, isFalse);
      expect(look('1773', '$m${mark(60, '1772')}', read(10, 50)).absent, isFalse, reason: 'repères en désordre : tout est à lire');
    });
    test('un repère au-delà de la dernière image ne conclut rien', () {
      final e = look('1775', mark(10, '3 MAR 1771') + mark(101, '4 APR 1774'), '');
      expect((e.done, e.absent, e.left, e.useful), (false, false, null, (101, 101)));
    });
  });

  test('400 registres au hasard : un acte présent n’est jamais dit absent', () {
    const months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
    var sure = 0;
    for (var seed = 0; seed < 400; seed++) {
      final r = Random(seed), n = 20 + r.nextInt(60);
      // Un acte par image, dans l'ordre des jours ; l'un d'eux est celui qu'on cherche.
      final days = [for (var i = 0; i < n; i++) (1770 + r.nextInt(10), r.nextInt(12), 1 + r.nextInt(28))]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 != b.$2 ? a.$2 - b.$2 : a.$3 - b.$3);
      String say((int, int, int) d) => switch (r.nextInt(3)) { 0 => '${d.$1}', 1 => '${months[d.$2]} ${d.$1}', _ => '${d.$3} ${months[d.$2]} ${d.$1}' };
      final at = r.nextInt(n), marks = {for (var k = r.nextInt(8); k > 0; k--) r.nextInt(n)}.toList();
      String gedcom(String reads) => '0 HEAD\n0 @A@ INDI\n1 NAME Anne /M/\n1 SEX F\n1 BIRT\n2 DATE ${say(days[at])}\n2 PLAC Tournus, 71\n1 DEAT Y\n'
          '0 @S1@ SOUR\n1 TITL R\n1 _REGI\n2 _COMM Tournus, 71\n2 _ACTS BIRT\n2 DATE FROM 1770 TO 1780\n2 _IMGS $n\n${marks.map((i) => '2 _MARK ${i + 1}\n3 DATE ${say(days[i])}\n').join()}${reads}0 TRLR\n';
      // Tout est lu, sauf l'image qui porte l'acte.
      final reads = '${at > 0 ? '2 _READ 1-$at\n3 TYPE FULL\n' : ''}${at < n - 1 ? '2 _READ ${at + 2}-$n\n3 TYPE FULL\n' : ''}';
      final t = FamilyTree(parseGedcom(gedcom(reads))), e = Registers.of(t).expected(Registers.of(t)['S1']!).single;
      expect(e.absent, isFalse, reason: 'graine $seed : image ${at + 1}, à lire ${e.useful}');
      if (e.useful != (1, n)) sure++;
    }
    expect(sure, greaterThan(100), reason: 'les repères servent encore');
  });

  test('calendrier républicain : dates connues', () {
    for (final (rep, day) in const [
      ('1 VEND 1', '22 SEP 1792'), ('9 THER 2', '27 JUL 1794'), ('13 VEND 4', '5 OCT 1795'), ('18 BRUM 8', '9 NOV 1799'), ('1 VEND 12', '24 SEP 1803'), ('11 FRIM 14', '2 DEC 1805'), ('10 NIVO 14', '31 DEC 1805'), ('6 COMP 7', '22 SEP 1799'), //
    ]) {
      expect(GedDate.parse('@#DFRENCH R@ $rep')!.first!.gregorian.gedcom, day, reason: rep);
    }
  });

  // ------------------------------------------------------------ au hasard

  /// Des générations mêlées : remariages, cousins mariés, dates manquantes.
  FamilyTree random(int seed, {bool loops = false}) {
    final r = Random(seed), n = 30 + r.nextInt(50), couples = <String>[], facts = <String, String>{}, unions = <String, String>{}, women = <String>[];
    const towns = ['Cluny', 'Tournus', 'Lille', 'Colmar', 'Tournai'];
    String where() => towns[r.nextInt(5)];
    String date(int y) => switch (r.nextInt(6)) { 0 => 'ABT $y', 1 => 'BET $y AND ${y + r.nextInt(4)}', 2 => '${1 + r.nextInt(28)} MAR $y', _ => '$y' };
    final born = [for (var i = 0; i < n; i++) 1650 + i * 200 ~/ n];
    for (var i = 0; i < n; i++) {
      if (i.isOdd) women.add('p$i');
      facts['p$i'] = [
        if (r.nextInt(5) > 0) ev('BIRT', date(born[i]), where(), r.nextBool()), for (var k = r.nextInt(3); k > 0; k--) ev('RESI', date(born[i] + r.nextInt(90)), where(), r.nextBool()), //
        if (r.nextInt(4) > 0) ev('DEAT', date(born[i] + 20 + r.nextInt(60)), where(), r.nextBool()),
      ].join();
    }
    final kids = <String, List<int>>{};
    for (var i = 2; i < n; i++) {
      if (r.nextInt(6) == 0) continue;
      final back = loops && r.nextInt(12) == 0 ? n - 1 : max(1, i - 4);
      final h = r.nextInt(back + 1) & ~1, w = min(n - 1, r.nextInt(back + 1) | 1);
      if (h == i || w == i) continue;
      (kids['${r.nextInt(9) == 0 ? '_' : 'p$h'}+p$w'] ??= []).add(i);
    }
    for (final e in kids.entries) {
      couples.add('${e.key}>${e.value.map((i) => 'p$i').join(',')}');
      if (r.nextBool()) unions[e.key] = ev('MARR', date(born[e.value.first] - 1), where(), r.nextBool());
    }
    return family(couples.join(' '), women: women.join(' '), facts: facts, unions: unions);
  }

  /// Ceux qu'on atteint en montant, sans passer par [cut]. La version naïve.
  Set<Person> reach(Person root, [Set<Link> cut = const {}]) {
    final out = {root}, todo = [root];
    while (todo.isNotEmpty) {
      final p = todo.removeLast();
      for (final q in p.lineParents) {
        if (!cut.contains((p, q)) && out.add(q)) todo.add(q);
      }
    }
    return out;
  }

  test('300 arbres au hasard : impact, chemins et parenté', () {
    for (var seed = 0; seed < 300; seed++) {
      final t = random(seed, loops: seed % 3 == 0), r = Random(seed), all = t.persons.values.toList(), root = defaultRoot(t)!, why = 'graine $seed';
      final up = reach(root), i = Impact(root), depth = ancestors(root), k = Kinship(root), sosa = sosaNumbers(root), proofs = Proofs.of(t);
      expect(depth.keys.toSet(), up, reason: why);
      for (var n = 0; n < 12 && i.links.isNotEmpty; n++) {
        final cut = {for (var c = 1 + r.nextInt(3); c > 0; c--) i.links[r.nextInt(i.links.length)]};
        expect(i.of(cut), up.length - reach(root, cut).length, reason: '$why, ${cut.map((l) => '${l.$1.id}-${l.$2.id}')}');
      }
      // Les boucles signalées sont les vraies, et chaque ancêtre a une seule lignée.
      bool looped(Person p) {
        final seen = <Person>{}, todo = [...p.parents];
        while (todo.isNotEmpty) {
          final q = todo.removeLast();
          if (q == p) return true;
          if (seen.add(q)) todo.addAll(q.parents);
        }
        return false;
      }

      expect({for (final x in checkTree(t)) if (x.rule == Rule.ownAncestor) x.persons.single}, {for (final p in all) if (looped(p)) p}, reason: why);
      final members = [for (final l in lineages(root)) ...l.members];
      expect(members.toSet().length, members.length, reason: why);
      expect(up.containsAll(members), isTrue, reason: why);
      // Un numéro Sosa pair est un père, et sa moitié son enfant.
      final by = {for (final e in sosa.entries) e.value: e.key};
      expect(by.length, sosa.length, reason: why);
      for (final MapEntry(key: n, value: p) in by.entries) {
        if (n > BigInt.one) expect(by[n ~/ BigInt.two]!.lineParents, contains(p), reason: why);
      }
      for (var n = 0; n < 12; n++) {
        final p = all[r.nextInt(all.length)], mine = ancestors(p), both = mine.keys.toSet().intersection(up), c = k.common(p), way = k.path(p);
        expect(c == null, both.isEmpty, reason: why);
        if (c != null) {
          final near = both.map((q) => mine[q]! + depth[q]!).reduce(min);
          expect((c.$2 + c.$3, way.length), (near, near + 1), reason: '$why, ${p.id}');
        }
        for (var s = 1; s < way.length; s++) {
          expect(way[s - 1].parents.contains(way[s]) || way[s].parents.contains(way[s - 1]) || way[s].partners.contains(way[s - 1]), isTrue, reason: why);
        }
        final paths = proofs.paths(root, p);
        if (up.contains(p) && p != root) expect(paths, isNotEmpty, reason: '$why : ${p.id} est un ancêtre');
        for (final w in paths) {
          expect({for (final l in w) l}.length, w.length, reason: why);
          expect(w.every((l) => l.$1.lineParents.contains(l.$2)), isTrue, reason: why);
        }
        k.relation(p);
      }
    }
  });

  test('200 arbres au hasard : carte et croisements', () {
    var crossed = 0;
    for (var seed = 0; seed < 200; seed++) {
      final t = random(seed, loops: seed % 4 == 0), m = Travels(t, base.locate), why = 'graine $seed';
      for (final p in m.of.keys) {
        bool firm(GedDate? d) => d != null && (d.qualifier.isEmpty);
        for (var y = 1600; y < 1990; y++) {
          final w = m.at(p, y, 10);
          if (w == null) continue;
          if (firm(p.birthDate)) expect(y, greaterThanOrEqualTo(p.birthYear!), reason: '$why, ${p.id} avant sa naissance');
          if (firm(p.deathDate)) expect(y, lessThanOrEqualTo(p.deathYear!), reason: '$why, ${p.id} après son décès');
          if (w.sure == Sure.proven) expect((w.from.year, w.from.exact, w.from.event.citations.isNotEmpty), (y, true, true), reason: why);
          if (w.sure == Sure.probable && w.next == null) expect((w.from.year - y).abs(), lessThanOrEqualTo(10), reason: why);
        }
      }
      for (final depth in [1, 2, 3]) {
        final root = defaultRoot(t)!, x = Crossings(root, depth), heads = {for (final b in x.branches) b: reach(b.head)};
        for (final c in x.find(m, 10)) {
          crossed++;
          final u = x.union(c.a, c.b)?.$3;
          if (u != null) expect(c.to, lessThan(u), reason: '$why : après l’union');
          expect(c.from <= c.best && c.best <= c.to, isTrue, reason: why);
          expect(c.sideA.keys.toSet().intersection(c.sideB.keys.toSet()), isEmpty, reason: why);
        }
        for (final s in x.shared) {
          final both = heads[s.a]!.intersection(heads[s.b]!);
          expect(s.count, both.length, reason: why);
          expect(both.containsAll(s.nearest), isTrue, reason: '$why : de vrais ancêtres communs');
          if (seed % 4 != 0) expect(s.nearest, isNotEmpty, reason: why);
        }
      }
    }
    expect(crossed, greaterThan(100));
  });
}
