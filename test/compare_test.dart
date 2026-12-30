import 'dart:io';
import 'dart:math';

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/compare.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/ui/state.dart';
import 'package:flutter_test/flutter_test.dart';

import 'checks_test.dart' show fam, indi, tree;

/// Même contenu, autres numéros : ce que donne un nouvel export.
FamilyTree renumber(FamilyTree t, [int seed = 3]) {
  final text = writeGedcom(t.roots), r = Random(seed);
  final ids = RegExp(r'^0 @([^@]+)@', multiLine: true).allMatches(text).map((m) => m[1]!).toList();
  final to = [for (var i = 0; i < ids.length; i++) 'N${i + 1}']..shuffle(r);
  final map = Map.fromIterables(ids, to);
  return FamilyTree(parseGedcom(text.replaceAllMapped(RegExp(r'@([^@\s]+)@'), (m) => map[m[1]] == null ? m[0]! : '@${map[m[1]]}@')));
}

/// Aucun pointeur ne mène dans le vide, et les liens sont posés des deux côtés.
void sound(FamilyTree t, FamilyTree before) {
  void walk(GedNode n, String at) {
    if (n.pointer != null) expect(t.record(n.pointer!), isNotNull, reason: '$at ${n.tag} ${n.value}');
    for (final c in n.children) {
      walk(c, at);
    }
  }

  for (final r in t.roots) {
    walk(r, r.xref ?? r.tag);
  }
  for (final f in t.families.values) {
    for (final n in f.node.children.where((c) => {'HUSB', 'WIFE', 'CHIL'}.contains(c.tag))) {
      // Un lien à sens unique déjà présent dans le fichier d'origine y reste.
      if (before.families[f.id]?.node.children.any((c) => c.value == n.value) ?? false) continue;
      expect(t.record(n.pointer!)!.children.any((c) => c.pointer == f.id), isTrue, reason: '${f.id} ${n.value}');
    }
  }
}

FamilyTree merged(Comparison c) {
  final t = c.mine.edit(c.applyTo);
  sound(t, c.mine);
  return t;
}

String brief(Comparison c) => [
      for (final x in c.changes) '${x.person.name} ${x.label}: ${x.mine} => ${x.theirs}${x.conflict ? ' !' : ''}',
      for (final n in c.added) '+ ${n.person.name}',
      for (final d in c.doubts) '? ${d.mine.name} / ${d.theirs.name}'
    ].take(25).join('\n');

void main() {
  setUp(() => isFrench = true);
  final jean = indi('A', 'Jean /Roux/', 'M', ['BIRT 1 JAN 1850', 'DEAT 1900']), anne = indi('B', 'Anne /Petit/', 'F', ['BIRT 1855']);
  final luc = indi('C', 'Luc /Roux/', 'M', ['BIRT 1880']);
  final base = tree([jean, anne, luc, fam('F', h: 'A', w: 'B', c: ['C'], marr: '1878')]);

  final example = FamilyTree(parseGedcom(File('assets/exemple.ged').readAsStringSync()));
  final real = Platform.environment['GED'];
  final trees = {'exemple': example, if (real != null) 'fichier réel': FamilyTree(parseGedcom(decodeGedcom(File(real).readAsBytesSync())))};

  trees.forEach((name, t) {
    test('$name : identique à lui-même, même renuméroté', () {
      expect(brief(Comparison(t, t)), '');
      final c = Comparison(t, renumber(t));
      expect(c.changes.where((x) => x.conflict).length, 0, reason: brief(c));
      expect(c.added.length + c.doubts.length, lessThanOrEqualTo(t.persons.length ~/ 50), reason: brief(c));
    });

    test('$name : une branche retirée revient par la fusion', () {
      final r = Random(5), gone = (t.persons.keys.toList()..shuffle(r)).take(30).toSet();
      final less = t.edit((e) => gone.forEach(e.delete));
      for (final other in [t, renumber(t)]) {
        final c = Comparison(less, other, forced: const {});
        final settled = Comparison(less, other, forced: {for (final d in c.doubts) d.theirs.id: null});
        final m = merged(settled);
        expect(m.persons.length, inInclusiveRange(t.persons.length - 2, t.persons.length + t.persons.length ~/ 50), reason: brief(settled));
        int links(FamilyTree x) => x.persons.values.fold(0, (n, p) => n + p.parents.length);
        expect(links(m), greaterThanOrEqualTo(links(t) - 4));
        final again = Comparison(m, other, forced: const {});
        expect(again.added.length + again.changes.where((x) => !x.conflict).length, lessThanOrEqualTo(t.persons.length ~/ 40), reason: brief(again));
      }
    });
  });

  test('compléments : fait nouveau, date plus précise, lieu, source', () {
    final other = tree([
      '${indi('A', 'Jean /Roux/', 'M', ['BIRT 1 JAN 1850', 'DEAT 4 MAR 1900', 'BURI 6 MAR 1900'])}\n1 SOUR @S1@\n2 PAGE acte 12', anne, luc, //
      fam('F', h: 'A', w: 'B', c: ['C'], marr: '1878'), '0 @S1@ SOUR\n1 TITL Registre de Cluny',
    ]);
    final c = Comparison(base, other);
    expect(c.conflicts, isEmpty, reason: brief(c));
    final m = merged(c), a = m.persons['A']!;
    expect(a.deathDate!.gedcom, '4 MAR 1900');
    expect(a.events.where((e) => e.tag == 'DEAT').length, 1);
    expect(a.burial, isNotNull);
    expect(m.sources[a.citations.single.sourceId]!.title, 'Registre de Cluny');
    expect(Comparison(m, other).isEmpty, isTrue);
  });

  test('contradiction : la version ouverte reste, sauf choix contraire', () {
    final other = tree([indi('A', 'Jean /Roux/', 'M', ['BIRT 5 FEB 1851', 'DEAT 1900']), anne, luc, fam('F', h: 'A', w: 'B', c: ['C'], marr: '1878')]);
    final c = Comparison(base, other);
    expect(c.conflicts.length, 1);
    expect(merged(c).persons['A']!.birthYear, 1850);
    c.conflicts.single.take = true;
    expect(merged(c).persons['A']!.birthYear, 1851);
  });

  test('avec la version de départ, on sait qui a changé quoi', () {
    final here = base.edit((e) => e.rec('A').child('BIRT')!.setText('DATE', '2 JAN 1850')).edit((e) => e.delete('C'));
    final there = base.edit((e) => e.rec('B').child('BIRT')!.setText('DATE', '1861'));
    final c = Comparison(here, there, base: base);
    expect(c.changes.length, 1, reason: brief(c));
    final m = merged(c);
    expect(m.persons['A']!.birthDate!.gedcom, '2 JAN 1850', reason: 'corrigé ici');
    expect(m.persons['B']!.birthYear, 1861, reason: 'corrigé là-bas');
    expect(m.persons.containsKey('C'), isFalse, reason: 'supprimé ici');
  });

  test('parents différents : le refus n’importe personne', () {
    final other = tree([luc, indi('X', 'Paul /Noir/', 'M', ['BIRT 1840']), indi('Y', 'Rose /Blanc/', 'F'), fam('G', h: 'X', w: 'Y', c: ['C'], marr: '1870')]);
    final c = Comparison(base, other);
    expect(c.conflicts.single.label, 'Parents');
    final no = merged(c);
    expect(no.persons.length, 3);
    expect(no.families.length, 1);
    c.conflicts.single.take = true;
    final yes = merged(c);
    expect(yes.persons['C']!.father!.name, 'Paul Noir');
    expect(yes.persons['C']!.parentFamilies.length, 1);
  });

  test('homonymes : rien n’est décidé sans l’utilisateur', () {
    final one = tree([indi('A', 'Jean /Roux/', 'M', ['BIRT 1850'])]), two = tree([indi('Z', 'Jean /Roux/', 'M', ['DEAT 1910'])]);
    expect(Comparison(one, two).match, isEmpty);
    final near = tree([indi('Z', 'Jean /Roux/', 'M', ['BIRT 1851'])]);
    final c = Comparison(one, near);
    expect(c.doubts.length, 1);
    expect(merged(Comparison(one, near, forced: {'Z': 'A'})).persons.length, 1);
    expect(merged(Comparison(one, near, forced: {'Z': null})).persons.length, 2);
  });

  test('vitesse sur 20 000 personnes', () {
    final b = <String>[];
    final r = Random(2);
    for (var i = 1; i <= 20000; i++) {
      b.add(indi('I$i', '${['Jean', 'Paul', 'Luc', 'Anne', 'Rose'][r.nextInt(5)]} /${String.fromCharCodes([for (var k = 0; k < 5; k++) 97 + r.nextInt(26)])}/', 'U', ['BIRT ${1600 + r.nextInt(300)}']));
    }
    final t = tree(b), other = renumber(t), w = Stopwatch()..start();
    Comparison(t, other);
    // ignore: avoid_print
    print('comparaison : ${w.elapsedMilliseconds} ms');
    expect(w.elapsedMilliseconds, lessThan(5000));
  });

  test('fichier modifié à côté : comparaison, fusion, sauvegarde', () async {
    final dir = Directory.systemTemp.createTempSync('filiation');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/arbre.ged')..writeAsStringSync(writeGedcom(base.roots));
    final st = AppState(Prefs(null));
    await st.open(f.path);
    st.edit('ici', (e) => e.rename('B', 'Annette', 'Petit'));
    await st.flush();
    final there = FamilyTree(parseGedcom(f.readAsStringSync())).edit((e) => e.addChild('A', e.person(given: 'Zoé', surname: 'Roux', sex: 'F')));
    f.writeAsStringSync(writeGedcom(there.roots));
    f.setLastModifiedSync(DateTime.now().add(const Duration(minutes: 2)));
    st.checkDisk();
    expect(st.changedOutside, isTrue);
    st.edit('ici encore', (e) => e.rename('C', 'Lucien', 'Roux'));
    await st.flush();
    expect(st.status, SaveStatus.failed);
    final c = Comparison(st.tree, await st.readOther(f.path), base: st.base);
    expect(c.conflicts, isEmpty, reason: brief(c));
    await st.mergeFrom(c, f.path);
    await st.flush();
    expect(st.status, SaveStatus.saved);
    final now = FamilyTree(parseGedcom(f.readAsStringSync()));
    expect(now.persons.values.map((p) => p.name), containsAll(['Annette Petit', 'Lucien Roux', 'Zoé Roux']));
    expect(now.persons['A']!.children.length, 2);
    st.undo();
    expect(st.tree.persons.length, 3);
    await st.flush();
    expect(Directory('${dir.path}/arbre - sauvegardes').listSync(), isNotEmpty);
  });

  test('médias : copiés à côté de l’arbre', () async {
    final dir = Directory.systemTemp.createTempSync('filiation');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/a.ged').writeAsStringSync(writeGedcom(base.roots));
    Directory('${dir.path}/autre/photos').createSync(recursive: true);
    File('${dir.path}/autre/photos/jean.jpg').writeAsBytesSync([1, 2, 3]);
    final other = base.edit((e) => e.rec('A').add('OBJE').add('FILE', 'photos/jean.jpg'));
    final g = File('${dir.path}/autre/b.ged')..writeAsStringSync(writeGedcom(other.roots));
    final st = AppState(Prefs(null));
    await st.open('${dir.path}/a.ged');
    await st.mergeFrom(Comparison(st.tree, await st.readOther(g.path)), g.path);
    await st.flush();
    final m = st.tree.persons['A']!.media.single;
    expect(m.file, 'a - médias/jean.jpg');
    expect(st.mediaPath(m), isNotNull);
  });
}
