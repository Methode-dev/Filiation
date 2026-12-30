import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/compare.dart';
import 'package:filiation/model/research.dart';
import 'package:filiation/model/search.dart';
import 'package:filiation/model/tree.dart';
import 'package:flutter_test/flutter_test.dart';

FamilyTree tree([String more = '']) => FamilyTree(parseGedcom('0 HEAD\n1 GEDC\n2 VERS 5.5.1\n0 @A@ INDI\n1 NAME Jean /Roux/\n1 SEX M\n1 BIRT\n2 DATE 1850\n1 DEAT Y\n1 FAMS @F@\n$more'
    '0 @B@ INDI\n1 NAME Anne /Petit/\n1 SEX F\n1 DEAT Y\n1 FAMS @F@\n0 @F@ FAM\n1 HUSB @A@\n1 WIFE @B@\n0 TRLR'));
FamilyTree again(FamilyTree t) => FamilyTree(parseGedcom(writeGedcom(t.roots)));

void main() {
  setUp(() => isFrench = true);

  test('écrire, relire, effacer', () {
    var t = tree().edit((e) => writeResearch(e.rec('A').add(researchTag),
        question: 'Acte de naissance', state: ResearchState.nothing, date: '3 SEP 2026', document: 'Baptêmes 1850', repository: 'AD 71', callNumber: '5 E 12', result: 'Rien\nde 1848 à 1852'));
    t = again(t);
    final r = t.persons['A']!.research.single;
    expect((r.question, r.state, r.where, r.result, r.date!.label), ('Acte de naissance', ResearchState.nothing, 'Baptêmes 1850, AD 71, 5 E 12', 'Rien\nde 1848 à 1852', '3 septembre 2026'));
    t = again(t.edit((e) => writeResearch(e.rec('A').children[r.index], repository: '', callNumber: '', result: '')));
    expect((t.persons['A']!.research.single.repository, t.persons['A']!.research.single.result), (null, null));
    expect(t.persons['A']!.research.single.document, 'Baptêmes 1850');
  });

  test('une fiche du couple, l’ordre, et une ligne d’un autre logiciel', () {
    final t = tree('1 _TODO Vieille note\n2 _PRTY 1\n1 _TODO @T1@\n').edit((e) {
      writeResearch(e.rec('F').add(researchTag), question: 'Contrat', state: ResearchState.asked);
      writeResearch(e.rec('B').add(researchTag), question: 'Décès', state: ResearchState.found);
    });
    expect(t.research.map((r) => r.question), ['Contrat', 'Vieille note', 'Décès']);
    expect(t.research.first.subject, 'Jean Roux et Anne Petit');
    expect(writeGedcom(t.roots), allOf(contains('1 _TODO @T1@'), contains('_PRTY 1')));
    expect(SearchIndex(t).find('contrat').map((p) => p.id).toSet(), {'A', 'B'});
  });

  test('un texte entre arobases ne devient pas un lien', () {
    final t = again(tree().edit((e) => writeResearch(e.rec('A').add(researchTag), question: '@B@')));
    expect(t.persons['A']!.research.single.question, 'B');
  });

  test('comparer : nouvelle recherche, avancée, contradiction', () {
    const open = '1 _TODO Acte\n2 STAT OPEN\n', none = '1 _TODO Acte\n2 STAT NOTHING\n', found = '1 _TODO Acte\n2 STAT FOUND\n2 NOTE vue 12\n';
    var c = Comparison(tree(), tree(open));
    expect((c.conflicts.length, c.additions.length), (0, 1));
    expect(again(tree().edit(c.applyTo)).research.single.state, ResearchState.todo);
    c = Comparison(tree(open), tree(found));
    expect(c.conflicts, isEmpty);
    final t = again(tree(open).edit(c.applyTo));
    expect((t.research.single.state, t.research.single.result), (ResearchState.found, 'vue 12'));
    expect(Comparison(tree(none), tree(found)).conflicts.length, 1);
    expect(Comparison(tree(found), tree(found)).changes, isEmpty);
  });

  test('fusionner deux fiches garde les deux journaux', () {
    final t = again(tree('1 _TODO Un\n').edit((e) {
      writeResearch(e.rec('B').add(researchTag), question: 'Deux');
      e.merge('A', 'B');
    }));
    expect(t.persons['A']!.research.map((r) => r.question), ['Un', 'Deux']);
  });
}
