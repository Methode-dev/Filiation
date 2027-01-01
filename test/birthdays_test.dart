import 'package:filiation/gedcom/node.dart';
import 'package:filiation/model/birthdays.dart';
import 'package:filiation/model/tree.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' as screens;

void main() {
  final t = FamilyTree(parseGedcom('0 HEAD\n${[
    ('A', '5 MAR 1850'), ('B', '5 MAR 1950'), ('C', 'MAR 1900'), ('D', 'ABT 5 MAR 1900'), ('E', '@#DFRENCH R@ 15 VENT 6'), ('F', '29 FEB 1904'), ('G', '5 MAR 2031')
  ].map((x) => '0 @${x.$1}@ INDI\n1 BIRT\n2 DATE ${x.$2}\n').join()}0 TRLR\n'));
  List<String> on(DateTime d) => [for (final p in birthdaysOn(d, t.persons.values)) p.id];

  test('jour et mois exacts, le plus récent en premier', () {
    expect(on(DateTime(2027, 3, 5)), ['B', 'A', 'E'], reason: '15 ventôse an VI : 5 mars 1798');
    expect((on(DateTime(2027, 2, 28)), on(DateTime(2028, 2, 28)), on(DateTime(2028, 2, 29))).toString(), '([F], [], [F])');
  });

  testWidgets('la rubrique se replie', (t) async {
    final st = await screens.start(t, const Size(1280, 860));
    final n = DateTime.now();
    const m = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
    st.edit('essai', (e) {
      for (final (g, y) in [('Ancienne', 1790), ('Récente', 1990)]) {
        e.rec(e.person(given: g, surname: 'Fête', sex: 'F')).add('BIRT').add('DATE', '${n.day} ${m[n.month - 1]} $y');
      }
    });
    await t.tap(find.text('Chiffres'));
    await screens.settle(t);
    await screens.shoot(t, 'anniversaires');
    expect(t.getTopLeft(find.text('Récente Fête')).dy, lessThan(t.getTopLeft(find.text('Ancienne Fête')).dy));
    expect(find.text('née il y a ${n.year - 1790} ans'), findsOneWidget);
    await t.tap(find.text('Anniversaires d’aujourd’hui'));
    await screens.settle(t);
    expect(find.text('Récente Fête'), findsNothing);
  });
}
