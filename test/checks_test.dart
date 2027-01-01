import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/checks.dart';
import 'package:filiation/model/kinship.dart';
import 'package:filiation/model/search.dart';
import 'package:filiation/model/tree.dart';
import 'package:flutter_test/flutter_test.dart';

/// id, nom, sexe, puis événements « BIRT 1 JAN 1900 ».
String indi(String id, String name, String sex, [List<String> ev = const []]) => [
      '0 @$id@ INDI', '1 NAME $name', '1 SEX $sex', //
      for (final e in ev) ...['1 ${e.split(' ').first}', if (e.contains(' ')) '2 DATE ${e.substring(e.indexOf(' ') + 1)}'],
    ].join('\n');
String fam(String id, {String? h, String? w, List<String> c = const [], String? marr}) =>
    ['0 @$id@ FAM', if (h != null) '1 HUSB @$h@', if (w != null) '1 WIFE @$w@', for (final x in c) '1 CHIL @$x@', if (marr != null) ...['1 MARR', '2 DATE $marr']].join('\n');
FamilyTree tree(List<String> r) => FamilyTree(parseGedcom(['0 HEAD', '1 GEDC', '2 VERS 5.5.1', ...r, '0 TRLR'].join('\n')));
Set<Rule> rules(List<String> r) => checkTree(tree(r)).map((i) => i.rule).toSet();

void main() {
  setUp(() => isFrench = true);

  group('anomalies', () {
    final cases = <Rule, List<String>>{
      Rule.deathBeforeBirth: [indi('A', 'Jean /Roux/', 'M', ['BIRT 1 JAN 1850', 'DEAT 1 JAN 1840'])],
      Rule.baptismBeforeBirth: [indi('A', 'Jean /Roux/', 'M', ['BIRT 5 JAN 1850', 'BAPM 3 JAN 1850', 'DEAT'])],
      Rule.burialBeforeDeath: [indi('A', 'Jean /Roux/', 'M', ['DEAT 5 JAN 1850', 'BURI 3 JAN 1850'])],
      Rule.tooOld: [indi('A', 'Jean /Roux/', 'M', ['BIRT 1700', 'DEAT 1815'])],
      Rule.noDeath: [indi('A', 'Jean /Roux/', 'M', ['BIRT 1850'])],
      Rule.earlyMarriage: [indi('A', 'Jean /Roux/', 'M', ['BIRT 1850', 'DEAT']), indi('B', 'Anne /Petit/', 'F', ['BIRT 1 MAY 1860', 'DEAT']), fam('F', h: 'A', w: 'B', marr: '30 APR 1875')],
      Rule.marriageAfterDeath: [indi('A', 'Jean /Roux/', 'M', ['BIRT 1850', 'DEAT 1880']), indi('B', 'Anne /Petit/', 'F'), fam('F', h: 'A', w: 'B', marr: '1885')],
      Rule.youngParent: [indi('A', 'Jean /Roux/', 'M', ['BIRT 1850', 'DEAT']), indi('B', 'Luc /Roux/', 'M', ['BIRT 1860', 'DEAT']), fam('F', h: 'A', c: ['B'])],
      Rule.oldParent: [indi('A', 'Anne /Roux/', 'F', ['BIRT 1800', 'DEAT']), indi('B', 'Luc /Roux/', 'M', ['BIRT 1860', 'DEAT']), fam('F', w: 'A', c: ['B'])],
      Rule.bornAfterParent: [indi('A', 'Anne /Roux/', 'F', ['BIRT 1800', 'DEAT 1830']), indi('B', 'Luc /Roux/', 'M', ['BIRT 1832', 'DEAT']), fam('F', w: 'A', c: ['B'])],
      Rule.closeSiblings: [indi('A', 'Ida /Roux/', 'F', ['BIRT 1 JAN 1850', 'DEAT']), indi('B', 'Luc /Roux/', 'M', ['BIRT 1 APR 1850', 'DEAT']), fam('F', c: ['A', 'B'])],
      Rule.future: [indi('A', 'Jean /Roux/', 'M', ['BIRT 2950'])],
      Rule.ownAncestor: [indi('A', 'Jean /Roux/', 'M'), indi('B', 'Luc /Roux/', 'M'), fam('F', h: 'A', c: ['B']), fam('G', h: 'B', c: ['A'])],
      Rule.duplicate: [indi('A', 'Jean /Maurel/', 'M', ['BIRT 1850', 'DEAT']), indi('B', 'Jean /Maurel/', 'M', ['BIRT 1851', 'DEAT'])],
      Rule.severalParents: [indi('A', 'Jean /Roux/', 'M'), indi('B', 'Luc /Roux/', 'M'), indi('C', 'Guy /Roux/', 'M'), fam('F', h: 'A', c: ['C']), fam('G', h: 'B', c: ['C'])],
      Rule.ageGap: [indi('A', 'Jean /Roux/', 'M', ['BIRT 1800', 'DEAT']), indi('B', 'Anne /Petit/', 'F', ['BIRT 1845', 'DEAT']), fam('F', h: 'A', w: 'B')],
      Rule.badDate: [indi('A', 'Jean /Roux/', 'M', ['BIRT vers la moisson', 'DEAT'])],
      Rule.alone: [indi('A', 'Jean /Roux/', 'M'), indi('B', 'Luc /Petit/', 'M')],
    };
    test('chaque règle a son cas', () => expect(cases.keys.toSet(), Rule.values.toSet()));
    cases.forEach((r, c) => test(r.label, () => expect(rules(c), contains(r))));

    test('une famille ordinaire ne déclenche rien', () {
      expect(
          rules([
            indi('A', 'Jean /Roux/', 'M', ['BIRT 1 JAN 1850', 'BAPM 1 JAN 1850', 'DEAT 3 MAR 1899', 'BURI 5 MAR 1899']), //
            indi('B', 'Anne /Petit/', 'F', ['BIRT 1 MAY 1860', 'DEAT 1920']),
            indi('C', 'Luc /Roux/', 'M', ['BIRT 2 OCT 1899', 'DEAT 1960']), // posthume
            indi('D', 'Ida /Roux/', 'F', ['BIRT 4 FEB 1890', 'DEAT 1960']),
            indi('E', 'Léa /Roux/', 'F', ['BIRT 4 FEB 1890', 'DEAT 1961']), // jumelle
            fam('F', h: 'A', w: 'B', c: ['C', 'D', 'E'], marr: '1 MAY 1875'),
          ]),
          isEmpty);
    });
  });

  test('fusion : liens, événements et retour arrière', () {
    final t = tree([
      indi('A', 'Jean /Maurel/', 'M', ['BIRT 1850']), indi('B', 'Jean /Maurel/', 'M', ['BIRT 1850', 'DEAT 1900']), //
      indi('P', 'Paul /Maurel/', 'M'), indi('W', 'Anne /Petit/', 'F'), indi('K', 'Luc /Maurel/', 'M'),
      fam('F', h: 'P', c: ['A']), fam('G', h: 'B', w: 'W', c: ['K']),
    ]);
    final m = t.edit((e) => e.merge('A', 'B'));
    final a = m.persons['A']!;
    expect(m.persons.containsKey('B'), isFalse);
    expect(a.father!.id, 'P');
    expect(a.children.single.id, 'K');
    expect(a.partners.single.id, 'W');
    expect(a.deathYear, 1900);
    expect(a.events.where((e) => e.tag == 'BIRT').length, 1);
    expect(writeGedcom(m.roots), isNot(contains('@B@')));
    expect(t.persons.length, 5, reason: 'l’arbre d’origine reste intact');
  });

  test('filtres combinés', () {
    final t = tree([
      indi('A', 'Jean /Maurel/', 'M', ['BIRT 1850', 'DEAT 1900']), indi('B', 'Anne /Morelle/', 'F', ['BIRT 1860', 'DEAT 1899']), //
      indi('C', 'Luc /Petit/', 'M', ['BIRT 1855', 'DEAT']), fam('F', h: 'A', w: 'C'),
    ]);
    final i = SearchIndex(t), k = Kinship(t.persons['A']!);
    Set<String> f(void Function(PeopleFilter) set) {
      final x = PeopleFilter();
      set(x);
      return i.filter(x, lineOf: {}, direct: k.rootAncestors.containsKey).map((p) => p.id).toSet();
    }

    expect(f((x) => x.surname = 'maurel'), {'A', 'B'});
    expect(f((x) => x..surname = 'maurel'..sex = 'F'), {'B'});
    expect(f((x) => x..from = 1899..to = 1905), {'A', 'B', 'C'}, reason: 'C est décédé sans date, il a pu vivre jusque-là');
    expect(f((x) => x.gaps.add(Gap.death)), {'C'});
    expect(i.find('morel 1850').map((p) => p.id), ['A']);
  });
}
