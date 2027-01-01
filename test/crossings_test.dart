import 'package:filiation/i18n.dart';
import 'package:filiation/model/crossings.dart';
import 'package:filiation/model/travels.dart';
import 'package:flutter_test/flutter_test.dart';

import 'travels_test.dart' as base;

String who(String id, String sex, {String? c, List<String> s = const [], String events = ''}) => '0 @$id@ INDI\n1 NAME $id /Test/\n1 SEX $sex\n$events${c == null ? '' : '1 FAMC @$c@\n'}${s.map((f) => '1 FAMS @$f@\n').join()}';
String fam(String id, String h, String w, List<String> c, [String events = '']) => '0 @$id@ FAM\n1 HUSB @$h@\n1 WIFE @$w@\n${c.map((x) => '1 CHIL @$x@\n').join()}$events';
final ev = base.ev;

/// Racine R ; père P (enfant de A et B), mère M (enfant de C et D), unis en 1850.
Travels travels({String a = '', String b = '', String c = '', String d = '', String p = '', String m = '', String married = '1850', String more = ''}) => Travels(
    base.tree('${who('R', 'M', c: 'F1', events: ev('BIRT', '1852', 'Colmar'))}${who('P', 'M', c: 'F2', s: ['F1'], events: p)}${who('M', 'F', c: 'F3', s: ['F1'], events: m)}'
        '${who('A', 'M', s: ['F2'], events: a)}${who('B', 'F', s: ['F2'], events: b)}${who('C', 'M', s: ['F3'], events: c)}${who('D', 'F', s: ['F3'], events: d)}'
        '${fam('F1', 'P', 'M', ['R'], married.isEmpty ? '' : '1 MARR\n2 DATE $married\n')}${fam('F2', 'A', 'B', ['P'])}${fam('F3', 'C', 'D', ['M'])}$more'),
    base.locate);

void main() {
  setUp(() => isFrench = true);
  (Crossings, List<Crossing>) run(Travels t, [int depth = 1, int span = 10]) {
    final x = Crossings(t.tree.persons['R']!, depth);
    return (x, x.find(t, span));
  }

  test('prouvé quand une même année porte un acte sourcé de chaque côté', () {
    final (x, l) = run(travels(a: ev('RESI', '1820', 'Lille'), c: ev('RESI', '1820', 'Lille')));
    final c = l.single;
    expect((c.proven, c.spot.name, c.best, c.a.number, c.b.number), (true, 'Lille', 1820, 2, 3));
    expect((c.sideA.keys.single.id, c.sideB.keys.single.id), ('A', 'C'));
    expect((c.from, c.to), (1820, 1830));
    expect(x.union(c.a, c.b)!.$3, 1850);
  });

  test('probable si aucune année ne réunit deux preuves', () {
    final (_, l) = run(travels(a: ev('RESI', '1820', 'Lille'), c: ev('RESI', '1823', 'Lille')));
    expect(l.single.proven, isFalse);
  });

  test('jamais après l’union, ni grâce à un acte postérieur', () {
    expect(run(travels(a: ev('RESI', '1855', 'Lille'), c: ev('RESI', '1855', 'Lille'))).$2, isEmpty);
    // En 1845, C n'est à Lille que par un acte de 1853.
    expect(run(travels(a: ev('BIRT', '1800', 'Cluny') + ev('RESI', '1845', 'Lille'), c: ev('BIRT', '1800', 'Colmar') + ev('RESI', '1853', 'Lille'))).$2, isEmpty);
    // Entre deux actes, seul le premier compte, et pendant dix ans.
    final (_, l) = run(travels(a: ev('RESI', '1820', 'Lille') + ev('RESI', '1849', 'Lille'), c: ev('RESI', '1820', 'Lille') + ev('RESI', '1853', 'Lille')));
    expect((l.single.from, l.single.to), (1820, 1830));
  });

  test('sans mariage daté, le premier enfant marque l’union', () {
    final (x, l) = run(travels(married: '', a: ev('RESI', '1851', 'Lille'), c: ev('RESI', '1851', 'Lille')));
    expect(x.union(x.branches[0], x.branches[1])!.$3, 1852);
    expect((l.single.from, l.single.to), (1851, 1851));
  });

  test('un écart de cinq ans au plus réunit deux périodes', () {
    final near = travels(a: ev('RESI', '1800', 'Lille') + ev('RESI', '1809', 'Lille', false), c: ev('RESI', '1800', 'Lille'));
    expect(run(near, 1, 5).$2.length, 1);
    final far = travels(a: ev('RESI', '1800', 'Lille') + ev('RESI', '1815', 'Cluny') + ev('RESI', '1830', 'Lille'), c: ev('RESI', '1800', 'Lille') + ev('RESI', '1830', 'Lille'));
    expect(run(far, 1, 5).$2.where((c) => c.spot.name == 'Lille').length, 2);
  });

  test('un collatéral compte pour la branche de ses parents', () {
    final t = travels(c: ev('RESI', '1820', 'Lille'), more: '${who('X', 'M', c: 'F4', s: [], events: ev('RESI', '1820', 'Lille'))}${who('G', 'M', s: ['F4'])}${who('H', 'F', s: ['F4'])}'
        '${fam('F4', 'G', 'H', ['A', 'X'])}');
    // Lien par CHIL seul : A est aussi enfant de F4.
    final (x, l) = run(t);
    expect(l.single.sideA.keys.single.id, 'X');
    expect(x.belongs(t.tree.persons['R']!, x.branches.first), isTrue, reason: 'la racine tient de ses deux parents');
    expect(x.side(t.tree.persons['R']!, l.single), 3);
  });

  test('quatre branches : quatre têtes, et l’union change selon la paire', () {
    final t = travels(a: ev('RESI', '1810', 'Lille'), b: ev('RESI', '1810', 'Lille'), c: ev('RESI', '1810', 'Lille'), p: ev('BIRT', '1815', 'Cluny'));
    final (x, l) = run(t, 2);
    expect([for (final b in x.branches) b.number], [4, 5, 6, 7]);
    expect(x.union(x.branches[0], x.branches[1])!.$3, 1815);
    expect({for (final c in l.where((c) => c.proven)) (c.a.number, c.b.number)}, {(4, 5), (4, 6), (5, 6)});
  });

  test('ancêtres communs : les vrais ancêtres, les plus proches d’abord', () {
    // A et C sont frères : enfants de G et H, et G a un père Z.
    final t = travels(more: '${who('G', 'M', c: 'F5', s: ['F4'])}${who('H', 'F', s: ['F4'])}${who('X', 'F', c: 'F4')}${who('Z', 'M', s: ['F5'])}${who('Y', 'F', s: ['F5'])}'
        '${fam('F4', 'G', 'H', ['A', 'C', 'X'])}${fam('F5', 'Z', 'Y', ['G'])}');
    final s = Crossings(t.tree.persons['R']!, 1).shared.single;
    expect(s.count, 4);
    expect({for (final p in s.nearest) p.id}, {'G', 'H'});
  });
}
