import 'dart:io';
import 'dart:math';

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/proof.dart';
import 'package:filiation/model/register.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/share/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

/// Un appareil simulé : un arbre, son journal, et ce qu'il a reçu.
class Device {
  final String id;
  final List<GedNode> origin;
  final Map<String, List<Entry>> logs = {};
  late FamilyTree tree = FamilyTree(origin);
  late List<GedNode> common = origin;
  Replay? last;
  Device(this.id, this.origin);

  void edit(void Function(TreeEdit e) f) {
    TreeEdit.suffix = id;
    tree = tree.edit(f);
    TreeEdit.suffix = '';
    note();
  }

  void note() {
    final c = changesBetween(common, tree.roots);
    if (c.isEmpty) return;
    final all = logs.values.expand((l) => l), mine = logs[id] ??= [];
    final e = Entry(
        device: id, n: mine.length + 1, turn: all.fold(0, (m, x) => max(m, x.turn)) + 1, seen: {for (final l in logs.entries) if (l.key != id) l.key: l.value.length}, //
        at: DateTime(2027), by: id, label: 'x', changes: c);
    mine.add(Entry.fromLine(id, e.toLine())!);
    common = tree.roots;
  }

  /// Reçoit une partie du journal d'un autre, comme le ferait un service lent.
  void hear(Device o, [int? upTo]) {
    final l = o.logs[o.id] ?? const <Entry>[], n = min(upTo ?? l.length, l.length);
    if (n <= (logs[o.id]?.length ?? 0)) return;
    logs[o.id] = l.sublist(0, n);
    last = replay(origin, logs.values.expand((x) => x));
    common = last!.roots;
    tree = FamilyTree(common);
  }
}

String state(FamilyTree t) => ([for (final r in t.roots) if (r.xref != null) '${r.xref} ${([for (final c in r.children) flat(c)]..sort()).join()}']..sort()).join('\n');
List<GedNode> example() => parseGedcom(File('assets/exemple.ged').readAsStringSync());

void main() {
  setUp(() => isFrench = true);

  test('deux corrections différentes d’une même naissance se réunissent', () {
    final o = example(), a = Device('aa', o), b = Device('bb', o);
    a.edit((e) => e.rec('I1').child('BIRT')!.setText('DATE', '3 APR 1986'));
    b.edit((e) => e.rec('I1').child('BIRT')!.setText('PLAC', 'Cluny, 71'));
    a.hear(b);
    b.hear(a);
    expect(state(a.tree), state(b.tree));
    final births = a.tree.persons['I1']!.events.where((e) => e.tag == 'BIRT').toList();
    expect(births.single.date!.gedcom, '3 APR 1986');
    expect(births.single.place, 'Cluny, 71');
    expect(a.last!.disputes, isEmpty);
  });

  test('deux dates contraires : les deux restent, et c’est signalé', () {
    final o = example(), a = Device('aa', o), b = Device('bb', o);
    a.edit((e) => e.rec('I1').child('BIRT')!.setText('DATE', '3 APR 1986'));
    b.edit((e) => e.rec('I1').child('BIRT')!.setText('DATE', '4 APR 1986'));
    a.hear(b);
    b.hear(a);
    expect(state(a.tree), state(b.tree));
    expect(a.tree.persons['I1']!.events.where((e) => e.tag == 'BIRT').map((e) => e.date!.gedcom), unorderedEquals(['3 APR 1986', '4 APR 1986']));
    expect(a.last!.disputes.single.id, 'I1');
    // Choisir règle la question partout.
    final d = a.last!.disputes.single;
    a.edit((e) => e.rec(d.id).children.removeWhere((c) => flat(c) == flat(d.second)));
    b.hear(a);
    expect(b.last!.disputes, isEmpty);
    expect(state(a.tree), state(b.tree));
  });

  test('une fiche supprimée ici et complétée là-bas revient entière', () {
    final o = example(), a = Device('aa', o), b = Device('bb', o);
    final whole = state(a.tree), who = a.tree.persons['I1']!.father!.id;
    a.edit((e) => e.delete(who));
    b.edit((e) => e.rec(who).add('NOTE', 'Vu aux archives'));
    a.hear(b);
    b.hear(a);
    expect(state(a.tree), state(b.tree));
    expect(a.tree.persons['I1']!.father!.id, who);
    expect(a.tree.persons[who]!.note, contains('Vu aux archives'));
    expect(a.last!.spared, hasLength(1));
    expect(state(a.tree).length, greaterThan(whole.length));
    // Supprimée après avoir tout vu : elle part vraiment.
    a.edit((e) => e.delete(who));
    b.hear(a);
    expect(b.tree.persons.containsKey(who), isFalse);
  });

  test('deux personnes créées en même temps ne se confondent pas', () {
    final o = example(), a = Device('aa', o), b = Device('bb', o), n = a.tree.persons.length;
    a.edit((e) => e.addChild('I1', e.person(given: 'Ada', surname: 'Roy')));
    b.edit((e) => e.addChild('I1', e.person(given: 'Léo', surname: 'Roy')));
    a.hear(b);
    b.hear(a);
    expect(state(a.tree), state(b.tree));
    expect(a.tree.persons.length, n + 2);
    expect(a.tree.persons['I1']!.children.map((p) => p.given), containsAll(['Ada', 'Léo']));
  });

  test('journal coupé en cours d’envoi', () {
    final a = Device('aa', example());
    a.edit((e) => e.rec('I1').add('NOTE', 'un'));
    a.edit((e) => e.rec('I1').add('NOTE', 'deux'));
    final text = a.logs['aa']!.map((e) => '${e.toLine()}\n').join();
    expect(readLog('aa', text), hasLength(2));
    expect(readLog('aa', text.substring(0, text.length - 20)), hasLength(1));
    expect(readLog('aa', ''), isEmpty);
  });

  test('l’annulation ne défait que ce qui vient d’ici', () {
    final t = FamilyTree(example()), mine = t.edit((e) => e.rec('I1').add('NOTE', 'ici'));
    final theirs = mine.edit((e) => e.rec('I2').add('NOTE', 'ailleurs'));
    final back = FamilyTree(patched(t.roots, changesBetween(mine.roots, theirs.roots)));
    expect(back.persons['I1']!.note ?? '', isNot(contains('ici')));
    expect(back.persons['I2']!.note, contains('ailleurs'));
  });

  test('trois appareils au hasard finissent toujours d’accord', () {
    for (var seed = 0; seed < 60; seed++) {
      final r = Random(seed), o = example();
      final all = [for (final n in ['aa', 'bb', 'cc']) Device(n, o)];
      for (var step = 0; step < 36; step++) {
        final d = all[r.nextInt(3)];
        if (r.nextInt(3) == 0) {
          final from = all[r.nextInt(3)];
          if (from != d) d.hear(from, r.nextInt((from.logs[from.id]?.length ?? 0) + 1));
          continue;
        }
        // Peu de fiches, pour se marcher souvent sur les pieds.
        final ids = d.tree.persons.keys.take(6).toList(), id = ids[r.nextInt(ids.length)], undo = d.tree;
        d.edit((e) {
          switch (r.nextInt(9)) {
            case 0: (e.rec(id).child('BIRT') ?? e.rec(id).add('BIRT')).setText('DATE', '${1900 + r.nextInt(5)}');
            case 1: (e.rec(id).child('BIRT') ?? e.rec(id).add('BIRT')).setText('PLAC', 'Lieu ${r.nextInt(4)}');
            case 2: e.rename(id, 'Nom ${r.nextInt(5)}', 'Roy');
            case 3: e.rec(id).setText('SEX', r.nextBool() ? 'M' : 'F');
            case 4: e.addChild(id, e.person(given: 'Enfant $step', surname: 'Roy'));
            case 5: if (r.nextInt(3) == 0) e.delete(id);
            case 6: e.rec(id).children.removeWhere((c) => c.tag == 'BIRT');
            case 7: e.addPartner(id, e.person(given: 'Conjoint $step', surname: 'Petit'));
            case 8: final other = ids[r.nextInt(ids.length)]; if (other != id && r.nextInt(3) == 0) e.merge(id, other);
          }
        });
        if (r.nextInt(5) == 0) {
          final before = d.tree;
          d.tree = undo;
          d.note();
          expect(state(FamilyTree(replay(o, d.logs.values.expand((l) => l)).roots)), state(undo), reason: 'graine $seed : annuler');
          if (r.nextBool()) {
            d.tree = before;
            d.note();
          }
        }
        expect(state(FamilyTree(replay(o, d.logs.values.expand((l) => l)).roots)), state(d.tree), reason: 'graine $seed : sa propre modification');
      }
      for (final d in all) {
        for (final x in all) {
          if (x != d) d.hear(x);
        }
      }
      for (final d in all) {
        d.tree = FamilyTree(replay(o, d.logs.values.expand((l) => l)).roots);
      }
      expect(state(all[1].tree), state(all[0].tree), reason: 'graine $seed');
      expect(state(all[2].tree), state(all[0].tree), reason: 'graine $seed');
    }
  });

  test('deux preuves posées en même temps sur le même lien restent toutes les deux', () {
    final o = example(), a = Device('aa', o), b = Device('bb', o);
    final root = a.tree.persons['I1']!, link = (root, root.father!);
    final s = a.tree.sources.keys.take(2).toList();
    a.edit((e) => writeProof(e, link, role: ProofRole.proves, source: s[0], quality: 3, by: 'Anne'));
    b.edit((e) => writeProof(e, (b.tree.persons['I1']!, b.tree.persons['I1']!.father!), role: ProofRole.contradicts, source: s[1], by: 'Paul'));
    a.hear(b);
    b.hear(a);
    expect(state(a.tree), state(b.tree));
    final me = a.tree.persons['I1']!;
    expect({for (final p in Proofs.of(a.tree).proofs((me, me.father!))) p.by}, {'Anne', 'Paul'});
    expect(Proofs.of(a.tree).state((me, me.father!)), LinkState.contested);
    expect(a.last!.disputes, isEmpty);
    // La même preuve jugée autrement par chacun : le désaccord se signale.
    void judge(Device d, ProofRole r) => d.edit((e) {
          final p = d.tree.persons['I1']!, l = (p, p.father!), old = Proofs.of(d.tree).proofs(l).firstWhere((x) => x.by == 'Anne');
          writeProof(e, l, old: old, role: r, source: s[0], quality: 3, by: 'Anne');
        });
    judge(a, ProofRole.supports);
    judge(b, ProofRole.contradicts);
    a.hear(b);
    b.hear(a);
    expect(state(a.tree), state(b.tree));
    expect(a.last!.disputes, hasLength(1));
  });

  test('deux lectures du même registre, notées en même temps, sont gardées', () {
    final o = example(), a = Device('aa', o), b = Device('bb', o), s = a.tree.sources.keys.first;
    a.edit((e) => writeRegister(e, s, places: ['Tournus, 71'], from: 1770, to: 1780, images: 100));
    b.hear(a);
    a.edit((e) {
      addReading(e, s, 10, 20, by: 'Anne');
      setMark(e, s, 10, 'JAN 1771');
    });
    b.edit((e) {
      addReading(e, s, 21, 40, by: 'Paul');
      setFlaw(e, s, 30, true);
    });
    a.hear(b);
    b.hear(a);
    expect(state(a.tree), state(b.tree));
    final r = Registers.of(a.tree)[s]!;
    expect({for (final x in r.readings) x.by}, {'Anne', 'Paul'});
    expect(r.flaws, {30: true});
    expect((r.marks.length, a.last!.disputes.length), (1, 0));
  });

  test('un registre créé des deux côtés n’en fait qu’un', () {
    final o = example(), a = Device('aa', o), b = Device('bb', o), s = a.tree.sources.keys.first;
    for (final (d, n) in [(a, 10), (b, 30)]) {
      d.edit((e) {
        writeRegister(e, s, places: ['Tournus, 71'], images: 100);
        addReading(e, s, n, n + 5, by: d.id);
      });
    }
    a.hear(b);
    b.hear(a);
    expect(Registers.of(b.tree)[s]!.readings, hasLength(2));
    b.edit((e) => setMark(e, s, 12, '1771'));
    expect(Registers.of(b.tree)[s]!.readings, hasLength(2));
    expect(b.tree.sources[s]!.node.all(registerTag), hasLength(1));
  });
}
