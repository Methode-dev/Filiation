import 'dart:math';

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/model/checks.dart';
import 'package:filiation/model/kinship.dart';
import 'package:filiation/model/search.dart';
import 'package:filiation/model/tree.dart';
import 'package:flutter_test/flutter_test.dart';

/// 50 000 personnes : la recherche doit suivre la frappe.
void main() {
  test('vitesse sur 50 000 personnes', () {
    final r = Random(7);
    const syl = ['ma', 'su', 'rel', 'du', 'pont', 'le', 'fe', 'vre', 'gar', 'nier', 'ro', 'che', 'vin', 'cent', 'bar', 'tin', 'cal', 'mou', 'lin', 'ber'];
    const given = ['Jean', 'Marie', 'Paul', 'Anne', 'Louis', 'Jeanne', 'Pierre', 'Élise', 'François', 'Lucie'];
    final names = [for (var i = 0; i < 3000; i++) [for (var k = 0; k < 2 + r.nextInt(2); k++) syl[r.nextInt(20)]].join()];
    final b = StringBuffer('0 HEAD\n1 GEDC\n2 VERS 5.5.1\n');
    const n = 50000;
    for (var i = 1; i <= n; i++) {
      final g = (log(i) / ln2).floor();
      b.write('0 @I$i@ INDI\n1 NAME ${given[r.nextInt(10)]} ${given[r.nextInt(10)]} /${names[r.nextInt(3000)]}/\n1 SEX ${i.isEven ? 'M' : 'F'}\n'
          '1 BIRT\n2 DATE ${1990 - g * 28}\n2 PLAC ${names[r.nextInt(900)]}, 59\n1 DEAT\n2 DATE ${2050 - g * 28}\n1 OCCU ${names[r.nextInt(50)]}\n');
      if (2 * i + 1 <= n) b.write('0 @F$i@ FAM\n1 HUSB @I${2 * i}@\n1 WIFE @I${2 * i + 1}@\n1 CHIL @I$i@\n');
    }
    final text = b.toString();
    int ms(String what, void Function() f) {
      final w = Stopwatch()..start();
      f();
      // ignore: avoid_print
      print('$what : ${w.elapsedMicroseconds / 1000} ms');
      return w.elapsedMilliseconds;
    }

    late FamilyTree t;
    late SearchIndex s;
    ms('lecture', () => t = FamilyTree(parseGedcom(text)));
    ms('index', () => s = SearchIndex(t));
    for (final q in ['m', 'maurel', 'maurel jean', 'dupont 1800-1850', 'zzz', 'elise 1850']) {
      expect(ms('« $q »', () => s.find(q)), lessThan(250));
    }
    expect(ms('filtre', () => s.filter(PeopleFilter()..surname = 'maurel'..from = 1700..to = 1850, lineOf: {}, direct: (_) => true)), lessThan(250));
    ms('anomalies', () => checkTree(t));
    ms('parentés', () => Kinship(t.persons['I1']!));
    ms('modification', () => t.edit((e) => e.person(given: 'A', surname: 'B')));
  });
}
