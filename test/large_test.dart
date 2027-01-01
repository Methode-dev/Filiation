import 'dart:io';
import 'dart:math';

import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' as screens;

/// Un grand arbre : moitié d'ancêtres directs, moitié de frères et sœurs.
String large(int n) {
  final r = Random(7), b = StringBuffer('0 HEAD\n1 GEDC\n2 VERS 5.5.1\n'), line = n ~/ 2;
  const towns = ['Lille, 59', 'Cluny, 71', 'Tournus, 71', 'Colmar, 68', 'Roubaix, 59', 'Arras, 62', 'Douai, 59', 'Cambrai, 59', 'Nancy, 54', 'Metz, 57'];
  const given = ['Jean', 'Marie', 'Paul', 'Anne', 'Louis', 'Jeanne', 'Pierre', 'Élise', 'François', 'Lucie'];
  const names = ['Maurel', 'Dupont', 'Lefèvre', 'Garnier', 'Roche', 'Vincent', 'Martin', 'Moulin', 'Berger', 'Calmet', 'Durand', 'Petit'];
  void person(int i, int g, String more) => b.write('0 @I$i@ INDI\n1 NAME ${given[r.nextInt(10)]} /${names[r.nextInt(12)]}${r.nextInt(99)}/\n1 SEX ${i.isEven ? 'M' : 'F'}\n'
      '1 BIRT\n2 DATE ${1990 - g * 28}\n2 PLAC ${towns[r.nextInt(10)]}\n${r.nextBool() ? '2 SOUR @S1@\n3 PAGE vue $i\n' : ''}1 RESI\n2 DATE ${2015 - g * 28}\n2 PLAC ${towns[r.nextInt(10)]}\n1 DEAT\n2 DATE ${2050 - g * 28}\n2 PLAC ${towns[r.nextInt(10)]}\n$more');
  for (var i = 1; i <= line; i++) {
    final g = (log(i) / ln2).floor(), up = 2 * i + 1 <= line;
    person(i, g, '${up ? '1 FAMC @F$i@\n' : ''}${i > 1 ? '1 FAMS @F${i ~/ 2}@\n' : ''}');
    if (up) {
      person(line + i, g, '1 FAMC @F$i@\n');
      b.write('0 @F$i@ FAM\n1 HUSB @I${2 * i}@\n1 WIFE @I${2 * i + 1}@\n1 CHIL @I$i@\n1 CHIL @I${line + i}@\n1 MARR\n2 DATE ${1985 - g * 28}\n2 PLAC ${towns[r.nextInt(10)]}\n');
    }
  }
  for (var i = line + line ~/ 2; i <= n; i++) {
    person(i, 3, '');
  }
  return '${b}0 @S1@ SOUR\n1 TITL Registre\n0 TRLR\n';
}

/// Limites en millisecondes : ouvrir, chercher, avancer d'un an, « À consolider », modifier.
/// Les machines de GitHub sont plus lentes et partagées : la limite y attrape
/// seulement un calcul qui s'emballe.
final _slow = Platform.environment['CI'] == 'true' ? 4 : 1;

void main() {
  for (final (n, open, find_, year, weak, change) in const [(1000, 1000, 100, 100, 1000, 1000), (10000, 5000, 300, 150, 5000, 2000), (50000, 60000, 1000, 1000, 60000, 20000)]) {
    testWidgets('$n personnes', (t) async {
      final st = await screens.start(t, const Size(1440, 900), open: false);
      final dir = Directory.systemTemp.createTempSync('filiation-grand');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/grand.ged')..writeAsStringSync(large(n));
      final w = Stopwatch();
      int lap(String what) {
        final ms = w.elapsedMilliseconds;
        // ignore: avoid_print
        print('$n · $what : $ms ms');
        w.reset();
        return ms;
      }

      w.start();
      await t.runAsync(() => st.open(f.path));
      final read = lap('lecture');
      await t.pump();
      expect(read + lap('premier affichage'), lessThan(open * _slow));
      for (final v in ViewKind.values) {
        w.reset();
        st.show(v);
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        lap('vue ${v.name}');
      }
      st.index;
      lap('index');
      for (final q in ['m', 'maurel jean', 'dupont 1800-1850', 'zzz']) {
        w.reset();
        st.index.find(q);
        expect(lap('« $q »'), lessThan(find_ * _slow));
      }
      final trip = t.state<WorkspaceState>(find.byType(Workspace)).trip;
      st.show(ViewKind.trip);
      await t.pump();
      trip.setYear(1850);
      await t.pump();
      w.reset();
      for (var y = 1851; y < 1861; y++) {
        trip.setYear(y);
        await t.pump(const Duration(milliseconds: 400));
      }
      expect(lap('dix années') / 10, lessThan(year * _slow));
      st.show(ViewKind.journal);
      await t.pump();
      w.reset();
      st.openJournal(JournalPart.strengthen);
      await t.pump();
      expect(lap('à consolider'), lessThan(weak * _slow));
      w.reset();
      st.edit('essai', (e) => e.person(given: 'A', surname: 'B'));
      await t.pump();
      expect(lap('modification'), lessThan(change * _slow));
      await t.runAsync(st.flush);
      lap('enregistrement');
      expect(t.takeException(), isNull);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}
