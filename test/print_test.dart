import 'dart:io';

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/bond.dart';
import 'package:filiation/model/kinship.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/report/print_tree.dart';
import 'package:flutter_test/flutter_test.dart';

/// Avec PDFS=dossier, garde les fichiers produits. Avec GED=fichier, prend ce fichier.
void main() {
  final out = Platform.environment['PDFS'], ged = Platform.environment['GED'];
  final tree = FamilyTree(parseGedcom(decodeGedcom(File(ged ?? 'assets/exemple.ged').readAsBytesSync())));
  final root = defaultRoot(tree)!;
  final old = ancestors(root).keys.reduce((a, b) => (a.birthYear ?? 9999) < (b.birthYear ?? 9999) ? a : b);
  final fonts = PrintFonts([for (final n in ['AlegreyaSans-Regular', 'AlegreyaSans-Bold', 'AlfaSlabOne']) File('assets/fonts/$n.ttf').readAsBytesSync()]);
  setUp(() => isFrench = true);

  PrintPlan plan(PrintKind k, [void Function(PrintRequest)? f, Person? who]) {
    final r = PrintRequest()..kind = k;
    f?.call(r);
    return PrintPlan(who ?? (k == PrintKind.down ? old : root), r, fonts);
  }

  /// Tout le dessin tient dans les feuilles, et les cases ne se touchent pas.
  void sound(PrintPlan p) {
    expect(p.width * p.scale, lessThanOrEqualTo(p.gridW + .5));
    expect(p.height * p.scale, lessThanOrEqualTo(p.gridH + .5));
    for (final m in p.marks) {
      final (a, b, c, d) = m.bounds;
      expect(a >= -1 && b >= -1 && c <= p.width + 1 && d <= p.height + 1, isTrue, reason: '${m is Label ? m.text : 'trait'} $a $b $c $d / ${p.width} ${p.height}');
    }
    if (p.request.kind.round) return;
    final s = [...p.spots]..sort((a, b) => a.$2.compareTo(b.$2));
    for (var i = 0; i < s.length; i++) {
      for (var j = i + 1; j < s.length && s[j].$2 < s[i].$2 + s[i].$4 - .1; j++) {
        final apart = s[j].$3 >= s[i].$3 + s[i].$5 - .1 || s[i].$3 >= s[j].$3 + s[j].$5 - .1;
        expect(apart, isTrue, reason: '${s[i].$1.person.name} / ${s[j].$1.person.name}');
      }
    }
  }

  Future<void> save(String name, PrintPlan p) async {
    final b = await printPdf(p, fonts);
    expect(String.fromCharCodes(b.take(5)), '%PDF-');
    if (out != null) File('$out/$name.pdf').writeAsBytesSync(b);
    // ignore: avoid_print
    print('$name : ${p.shown}/${p.known} pers., conseil ${p.suggested}, taille ${p.size}, ${p.columns}x${p.rows} (${p.printed}), texte ${p.nameSize.toStringAsFixed(1)} pt, ${(b.length / 1024).round()} Ko');
  }

  for (final k in PrintKind.values) {
    test('un lien adoptif se lit sur la carte de l’enfant', () {
    if (ged != null) return;
    final kid = tree.persons.values.firstWhere((p) => p.parents.any((q) => p.bondWith(q) == Bond.adopted));
    final word = Bond.adopted.child(kid);
    for (final (k, who) in [(PrintKind.up, kid), (PrintKind.down, kid.father!), (PrintKind.hourglass, kid)]) {
      final p = plan(k, null, who);
      sound(p);
      expect(p.marks.whereType<Label>().where((l) => l.text.contains(word)).length, 1, reason: '$k');
    }
  });

  test('${k.name} : découpé en A4, puis forcé sur une feuille', () async {
      for (final gens in [2, 5, 8, 0]) {
        final p = plan(k, (r) => r..up = gens..down = gens);
        sound(p);
        if (gens == 5) await save('${k.name}-a4', p);
        final one = plan(k, (r) => r..up = gens..down = gens..single = true);
        sound(one);
        expect(one.printed, 1);
        expect(one.size, 0);
        expect(one.legible, isTrue, reason: '${k.name} $gens : ${one.scale}');
        expect(one.shown, greaterThan(1));
        // Chacun reste relié à la personne de départ.
        for (final (n, _, _, _, _) in one.spots) {
          expect(n.from == null || n.from!.on, isTrue);
        }
        if (gens == 0) await save('${k.name}-seule', one);
      }
    });
  }

  test('imprimeur : une page au format conseillé', () async {
    final p = plan(PrintKind.hourglass, (r) => r..sheet = null..up = 6);
    sound(p);
    expect(p.printed, 1);
    await save('imprimeur', p);
  });

  test('une branche retirée ne laisse rien derrière elle', () {
    final all = plan(PrintKind.up, (r) => r.up = 0), cut = plan(PrintKind.up, (r) => r..up = 0..cut.add(root.father!.id));
    expect(cut.spots.any((s) => s.$1.person == root.father), isFalse);
    expect(cut.shown, lessThan(all.shown));
    sound(cut);
  });

  test('les vivants n’apparaissent ni par leur prénom ni par leurs dates', () async {
    for (final k in PrintKind.values) {
      for (final who in [root, old]) {
        final p = plan(k, (r) => r..up = 0..down = 0..hideLiving = true, who);
        final living = {for (final x in tree.persons.values) if (x.maybeLiving) x};
        expect(p.spots.where((s) => living.contains(s.$1.person)).every((s) => s.$1.masked), isTrue);
        if (who.maybeLiving) expect(p.title, isNot(contains(who.firstName)));
        expect(p.marks.whereType<Label>().where((l) => l.text.contains('en vie')).length, p.spots.where((s) => s.$1.masked).length);
      }
    }
  });

  test('un arbre en A3 sur des feuilles A4', () {
    final p = plan(PrintKind.up, (r) => r..up = 4..size = 1);
    // ignore: avoid_print
    print('A3 sur A4 : ${p.printed} feuilles, texte ${p.nameSize.toStringAsFixed(1)} pt');
    expect(p.columns * p.rows, inInclusiveRange(2, 4));
    sound(p);
  });

  test('remariages et sablier complet, dans les deux sens', () async {
    // La personne qui a eu le plus de conjoints, avec des parents connus.
    final who = tree.persons.values.where((p) => p.parents.isNotEmpty && p.children.isNotEmpty).reduce((a, b) => b.families.length * 100 + b.children.length > a.families.length * 100 + a.children.length ? b : a);
    for (final side in [false, true]) {
      final p = plan(PrintKind.hourglass, (r) => r..up = 3..down = 3..sheet = null..sideways = side, who);
      sound(p);
      expect(p.spots.map((s) => s.$1.person), containsAll([...who.partners, ...who.children, ...who.parents]));
      await save('sablier-$side', p);
    }
  });

  test('vitesse', () {
    final w = Stopwatch()..start();
    for (final k in PrintKind.values) {
      plan(k, (r) => r..up = 0..down = 0..single = true);
    }
    // ignore: avoid_print
    print('cinq plans complets : ${w.elapsedMilliseconds} ms');
  });
}
