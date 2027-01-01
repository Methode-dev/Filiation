import 'package:filiation/gedcom/node.dart';
import 'package:filiation/model/search.dart';
import 'package:filiation/model/tree.dart';
import 'package:flutter_test/flutter_test.dart';

/// « En vie après 1900 » : qui doit apparaître, et qui non.
void main() {
  const born = ['1 BIRT', '2 DATE 1850'];
  List<String> dead(String d, [String tag = 'DEAT']) => ['1 $tag', '2 DATE $d'];
  final yes = {
    'mort en 1905': [...born, ...dead('1905')],
    'mort en 1900, borne comprise': [...born, ...dead('1900')],
    'naissance inconnue': dead('3 MAY 1905'),
    'décès entre 1895 et 1905': [...born, ...dead('BET 1895 AND 1905')],
    'décès après 1890': [...born, ...dead('AFT 1890')],
    'décès sans date, inhumé en 1905': [...born, '1 DEAT Y', ...dead('1905', 'BURI')],
    'deux décès, le second daté': [...born, '1 DEAT Y', ...dead('1905')],
    'décès inconnu, recensé en 1905': ['1 BIRT', '2 DATE 1805', '1 CENS', '2 DATE 1905'],
    'décès inconnu, né en 1850': born,
    'décès sans date, né en 1850': [...born, '1 DEAT Y'],
  };
  final no = {
    'mort en 1890': [...born, ...dead('1890')],
    'mort en 1890, succession en 1905': [...born, ...dead('1890'), '1 PROB', '2 DATE 1905'],
    'décès inconnu, né en 1780': ['1 BIRT', '2 DATE 1780'],
    'aucune date': <String>[],
  };
  Map<String, bool> find(Map<String, List<String>> cases, {int? from, int? to}) {
    final names = cases.keys.toList();
    final t = FamilyTree(parseGedcom(['0 HEAD', for (final (i, k) in names.indexed) ...['0 @I$i@ INDI', '1 NAME A /B/', ...cases[k]!], '0 TRLR'].join('\n')));
    final r = SearchIndex(t).filter(PeopleFilter()..from = from..to = to, lineOf: const {}, direct: (_) => false);
    return {for (final (i, k) in names.indexed) k: r.contains(t.persons['I$i'])};
  }

  test('en vie après 1900', () {
    expect(find(yes, from: 1900), {for (final k in yes.keys) k: true});
    expect(find(no, from: 1900), {for (final k in no.keys) k: false});
  });

  test('en vie avant 1840 : né en 1850, non', () => expect(find({'x': born}, to: 1840), {'x': false}));

  test('un enfant né en 1905 prouve que sa mère vivait', () {
    final t = FamilyTree(parseGedcom('''0 HEAD
0 @M@ INDI
1 NAME M /A/
1 SEX F
1 FAMS @F@
0 @E@ INDI
1 NAME E /B/
1 BIRT
2 DATE 1905
1 FAMC @F@
0 @F@ FAM
1 WIFE @M@
1 CHIL @E@
0 TRLR'''));
    expect(aliveYears(t.persons['M']!), (1905, 1905));
  });
}
