import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:filiation/gedcom/date.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/checks.dart';
import 'package:filiation/model/kinship.dart';
import 'package:filiation/model/layout.dart';
import 'package:filiation/model/search.dart';
import 'package:filiation/model/tree.dart';
import 'package:flutter_test/flutter_test.dart';

const small = '''
0 HEAD
1 GEDC
2 VERS 5.5.1
1 CHAR UTF-8
0 @I1@ INDI
1 NAME Anne /Morel/
1 SEX F
1 BIRT
2 DATE 12 MAR 1874
2 PLAC Cluny, 71
1 _HEREDIS inconnu
2 _SUB gardé
1 FAMC @F1@
0 @I2@ INDI
1 NAME Paul /Morel/
1 SEX M
1 FAMS @F1@
0 @I3@ INDI
1 NAME Élise /Œuvrard/
1 SEX F
1 FAMS @F1@
0 @F1@ FAM
1 HUSB @I2@
1 WIFE @I3@
1 CHIL @I1@
0 TRLR
''';

String flat(List<GedNode> r) {
  final b = StringBuffer();
  void w(GedNode n, int l) {
    b.writeln('$l ${n.xref} ${n.tag} ${jsonEncode(n.value)}');
    for (final c in n.children) {
      w(c, l + 1);
    }
  }

  for (final n in r) {
    w(n, 0);
  }
  return b.toString();
}

void main() {
  group('gedcom', () {
    test('aller-retour sans perte, balises inconnues comprises', () {
      final a = parseGedcom(small);
      expect(flat(parseGedcom(writeGedcom(a))), flat(a));
      expect(writeGedcom(a), contains('1 _HEREDIS inconnu\r\n2 _SUB gardé'));
    });
    test('textes longs, sauts de ligne, arobases, espaces', () {
      for (final head in ['5.5.1', '7.0']) {
        final note = '${'mot ' * 300}\n\njean@exemple.fr\n@début${'😀' * 200}${'@' * 500}';
        final roots = parseGedcom('0 HEAD\n1 GEDC\n2 VERS $head\n0 @I1@ INDI\n0 TRLR');
        roots[1].add('NOTE', note);
        final text = writeGedcom(roots);
        expect(parseGedcom(text)[1].text('NOTE'), note.trim(), reason: head);
        if (head == '5.5.1') expect(text.split('\r\n').every((l) => l.length <= 255), isTrue);
      }
    });
    test('note coupée par un logiciel bavard', () {
      final r = parseGedcom('0 HEAD\n0 @I1@ INDI\n1 NOTE début\nsuite sans niveau\n1 SEX F');
      expect(r[1].text('NOTE'), 'début\nsuite sans niveau');
      expect(r[1].text('SEX'), 'F');
    });
    test('refuse un autre fichier', () {
      expect(() => parseGedcom('<html>'), throwsA(isA<GedcomFormatException>()));
      expect(() => parseGedcom(''), throwsA(isA<GedcomFormatException>()));
    });
    String name(String charset, List<int> given) => parseGedcom(decodeGedcom(Uint8List.fromList([...ascii.encode('0 HEAD\n1 CHAR $charset\n0 @I1@ INDI\n1 NAME '), ...given, ...ascii.encode(' /X/\n0 TRLR\n')])))[1].text('NAME')!.replaceAll(' /X/', '');
    test('vieux codages : aucun caractère perdu', () {
      expect(name('ANSEL', [0xE2, 0x65, 0xEE, 0x6F, 0xF1, 0x61, 0xE4, 0x65]), 'éőąẽ');
      expect(name('ANSEL', [0xE2, 0x71]), 'q\u0301', reason: 'sans lettre composée, l’accent reste');
      expect(name('ANSEL', [0x41, 0xBB, 0x42]), 'A»B', reason: 'un octet inconnu reste visible');
      expect(name('ANSEL', [0xE3, 0xE2, 0x65]), 'ê\u0301', reason: 'deux accents');
      expect(name('MACINTOSH', [0x5A, 0x6F, 0x8E, 0x8D, 0x8F]), 'Zoéçè');
      expect(name('IBMPC', [0x5A, 0x6F, 0x82, 0x87, 0x8A]), 'Zoéçè');
      expect(name('IBMPC', [0x5A, 0x6F, 0xE9, 0xE7, 0xE8]), 'Zoéçè', reason: 'un fichier Windows qui s’annonce mal');
      expect(name('IBM WINDOWS', [0xE9]), 'é');
      expect(name('ANSEL', utf8.encode('Zoé')), 'Zoé', reason: 'de l’UTF-8 qui s’annonce mal');
    });
    test('UTF-8 avec une ligne venue d’ailleurs', () {
      final b = [...utf8.encode('\uFEFF0 HEAD\n1 CHAR UTF-8\n1 NOTE Zoé\n1 NOTE Ren'), 0xE9, 0x0A];
      expect(decodeGedcom(Uint8List.fromList(b)), endsWith('Zoé\n1 NOTE René\n'));
      expect(decodeGedcom(Uint8List.fromList(b.sublist(3))), endsWith('Zoé\n1 NOTE René\n'));
    });
    test('tabulation après la balise, année en tête d’une suite de note', () {
      final r = parseGedcom('0 HEAD\n1 NOTE\tUn mot\n1850 mariage\n99999999999999999999 x\n1 CHAR UTF-8');
      expect(r.first.text('NOTE'), 'Un mot\n1850 mariage\n99999999999999999999 x');
      expect(r.first.text('CHAR'), 'UTF-8');
    });
    test('deux fiches du même numéro restent toutes les deux', () {
      const t = '0 HEAD\n0 @I1@ INDI\n1 NAME Ana /X/\n0 @I1@ INDI\n1 NAME Bob /X/\n0 @I1_2@ INDI\n1 NAME Cid /X/\n0 TRLR\n';
      final twins = <String>[], a = parseGedcom(t, renamed: twins);
      expect(FamilyTree(a).persons.values.map((p) => p.given), unorderedEquals(['Ana', 'Bob', 'Cid']));
      expect(twins, ['I1']);
      expect(a.map((r) => r.xref), parseGedcom(t).map((r) => r.xref), reason: 'même numéro sur chaque appareil');
      expect(writeGedcom(parseGedcom(writeGedcom(a))), writeGedcom(a));
    });
    test('encodages', () {
      const t = '0 HEAD\n1 CHAR X\n0 @I1@ INDI\n1 NAME Zoé /Lefèvre/';
      expect(decodeGedcom(Uint8List.fromList(utf8.encode(t))), t);
      expect(decodeGedcom(Uint8List.fromList(latin1.encode(t))), t);
      final u16 = Uint8List.fromList([0xFF, 0xFE, for (final c in t.codeUnits) ...[c & 255, c >> 8]]);
      expect(parseGedcom(decodeGedcom(u16))[1].text('NAME'), 'Zoé /Lefèvre/');
      final ansel = [...ascii.encode('0 HEAD\n1 CHAR ANSEL\n1 NOTE Zo'), 0xE2, 0x65, 0x0A];
      expect(decodeGedcom(Uint8List.fromList(ansel)), endsWith('Zoé\n'));
    });
  });

  group('dates', () {
    test('saisie libre', () {
      const cases = {
        '12 mars 1874': '12 MAR 1874', '12/03/1874': '12 MAR 1874', '1er août 1900': '1 AUG 1900', //
        'vers 1850': 'ABT 1850', 'avant le 3 mai 1900': 'BEF 3 MAY 1900', 'avril 1850': 'APR 1850',
        'après 1700': 'AFT 1700', 'entre 1800 et 1810': 'BET 1800 AND 1810', '1650': '1650',
        '3 brumaire an XII': '@#DFRENCH R@ 3 BRUM 12', 'c. 1700': 'ABT 1700', 'mars 1874': 'MAR 1874',
        'de 1890 à 1895': 'FROM 1890 TO 1895', '12 MAR 1874': '12 MAR 1874', 'août 1914': 'AUG 1914',
      };
      cases.forEach((k, v) => expect(GedDate.fromInput(k)?.gedcom, v, reason: k));
      for (final bad in ['bonjour', '31/02/1900', '12/15/1900', 'ju 1900']) {
        expect(GedDate.fromInput(bad), isNull, reason: bad);
      }
    });
    test('calendrier républicain', () {
      DayDate g(int y, int m, int d) => DayDate(y, m, d, Calendar.french).gregorian;
      String s(DayDate d) => '${d.year}-${d.month}-${d.day}';
      expect(s(g(1, 1, 1)), '1792-9-22');
      expect(s(g(2, 11, 9)), '1794-7-27'); // 9 thermidor an II
      expect(s(g(8, 2, 18)), '1799-11-9'); // 18 brumaire an VIII
      expect(s(g(13, 3, 11)), '1804-12-2'); // sacre de Napoléon
      expect(s(g(4, 1, 1)), '1795-9-23');
    });
    test('affichage', () {
      isFrench = true;
      expect(GedDate.parse('BEF 1900')!.label, 'avant 1900');
      expect(GedDate.parse('@#DFRENCH R@ 18 BRUM 8')!.label, '18 brumaire an VIII (9 novembre 1799)');
      expect(GedDate.parse('11 FEB 1731/32')!.year, 1731);
      expect(GedDate.parse('(peu après Pâques)')!.label, 'peu après Pâques');
    });
  });

  group('arbre', () {
    FamilyTree load() => FamilyTree(parseGedcom(small));
    test('liens', () {
      final p = load().persons['I1']!;
      expect(p.father!.id, 'I2');
      expect(p.mother!.id, 'I3');
      expect(Kinship(p).relation(p.father!), 'Père d’Anne');
    });
    test('modifier laisse la version précédente intacte', () {
      final a = load();
      final before = flat(a.roots);
      final b = a.edit((e) {
        final id = e.person(given: 'Luc', surname: 'Morel', sex: 'M');
        e.addSibling('I1', id);
        e.rename('I1', 'Annette', 'Morel');
        final gp = e.person(given: 'Jean', surname: 'Morel', sex: 'M');
        e.addParent('I2', gp);
        final gm = e.person(given: 'Marie', surname: 'Roy', sex: 'F');
        e.addParent('I2', gm);
      });
      expect(flat(a.roots), before);
      final p = b.persons['I1']!;
      expect(p.siblings.single.given, 'Luc');
      expect(p.father!.parents.map((x) => x.given), ['Jean', 'Marie']);
      expect(p.father!.parentFamilies.length, 1);
      expect(Kinship(p).relation(p.father!.mother!), 'Grand-mère d’Annette');
      expect(flat(parseGedcom(writeGedcom(b.roots))), flat(b.roots));
    });
    test('supprimer ne laisse aucun lien mort', () {
      final b = load().edit((e) => e.delete('I2'));
      expect(writeGedcom(b.roots), isNot(contains('@I2@')));
      expect(b.persons['I1']!.parents.single.id, 'I3');
    });
    test('délier', () {
      final b = load().edit((e) => e.unlink('F1', 'I1'));
      expect(b.persons['I1']!.parents, isEmpty);
      expect(b.families['F1']!.partners.length, 2);
    });
    test('recherche', () {
      final i = SearchIndex(load());
      expect(i.find('maurelle').map((p) => p.id), containsAll(['I1', 'I2']));
      expect(i.find('elise').single.id, 'I3');
      expect(i.find('oeuvrard').single.id, 'I3');
      expect(i.find('morel cluny').single.id, 'I1');
      expect(i.find('1870-1880').single.id, 'I1');
      expect(i.find('morel 1600'), isEmpty);
    });
    test('un cycle ne bloque rien', () {
      final t = load().edit((e) => e.family(partners: ['I1'], children: ['I2']));
      expect(checkTree(t).any((i) => i.rule == Rule.ownAncestor), isTrue);
      final p = t.persons['I1']!;
      TreeLayout.build(t, p);
      lineages(p);
      Kinship(p).relation(t.persons['I3']!);
    });
  });

  // Fichier personnel facultatif : GED=/chemin/arbre.ged flutter test
  final path = Platform.environment['GED'];
  test('fichier réel', skip: path == null, () {
    final roots = parseGedcom(decodeGedcom(File(path!).readAsBytesSync()));
    expect(flat(parseGedcom(writeGedcom(roots))), flat(roots));
    final sw = Stopwatch()..start();
    final t = FamilyTree(roots);
    final root = defaultRoot(t)!;
    final l = TreeLayout.build(t, root);
    print('${t.persons.length} personnes, ${l.rows} rangs, générations ${l.minGen}..${l.maxGen}, ${sw.elapsedMilliseconds} ms');
    print('racine ${root.name}');
    for (final x in lineages(root)) {
      print('  ${x.head.name} ${x.members.length}');
    }
    expect(l.spots.length, t.persons.length);
    final taken = <String>{};
    for (final s in l.spots.values) {
      expect(taken.add('${s.generation}/${s.row.toStringAsFixed(3)}'), isTrue);
    }
    final bad = [
      for (final p in t.persons.values)
        for (final e in p.events)
          if (e.date != null && e.date!.first == null) e.date!.raw
    ];
    print('dates non lues : $bad');
    final issues = checkTree(t);
    print('${issues.length} contrôles : ${{for (final i in issues) i.rule.name}}');
    print('total ${sw.elapsedMilliseconds} ms');
  });
}
