import 'dart:io';

import 'package:filiation/assistant/proposal.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/model/conditions.dart';
import 'package:filiation/model/refs.dart';
import 'package:filiation/model/search.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/ui/state.dart';
import 'package:flutter_test/flutter_test.dart';

String _file(List<(String, String, String?)> l) => '0 HEAD\n1 GEDC\n2 VERS 5.5.1\n1 CHAR UTF-8\n${[
      for (final (id, name, ref) in l) '0 @$id@ INDI\n1 NAME $name\n${ref == null ? '' : '1 REFN $ref\n'}1 DEAT Y\n'
    ].join()}0 TRLR\n';
FamilyTree _tree(List<(String, String, String?)> l) => FamilyTree(parseGedcom(_file(l)));
Map<String, String> _refs(FamilyTree t) => {for (final p in t.persons.values) p.id: p.ref};

void main() {
  test('trois lettres du nom', () {
    expect([for (final s in ['Lavergne', 'Béchu', 'de La Tour', 'd’Arc', 'Ly', 'Le Goff', 'De', '', '李', 'Œuvrard']) trigram(s)], //
        ['LAV', 'BEC', 'LAT', 'ARC', 'LYX', 'LEG', 'DEX', 'XXX', 'XXX', 'OEU']);
  });

  test('ce que l’on tape', () {
    for (final q in ['ID_LAV_012', 'id_lav_12', 'id-lav-12', 'LAV 12', 'lav12', ' lav_0012 ']) {
      expect(readPersonRef(q), 'ID_LAV_012', reason: q);
    }
    for (final q in ['Lavergne', '1812', 'I12', 'lav', 'jean 1812']) {
      expect(readPersonRef(q), isNull, reason: q);
    }
    for (final q in ['P_N_004', 'p_n_4', 'PN4', 'p-n-4']) {
      expect(Proposal.readRef(q), 'P_N_004', reason: q);
    }
    expect([Proposal.readRef('p_n'), Proposal.readRef('pn'), Proposal.readRef('paul'), Proposal.readRef('p12')], ['P_N_', null, null, null]);
  });

  test('numérotées dans l’ordre du fichier, sans voler celle d’une autre', () {
    final t = _tree([('I9', 'Jean /Morel/', null), ('I2', 'Paul /Morel/', null), ('I3', 'Anne /Petit/', null), ('I4', 'Luc /Morel/', 'ID_MOR_007'), ('I5', 'Guy /Morel/', 'ID_MOR_007'), ('I6', 'Zoé /Roy/', 'A-12')]);
    expect(_refs(t), {'I9': 'ID_MOR_008', 'I2': 'ID_MOR_009', 'I3': 'ID_PET_001', 'I4': 'ID_MOR_007', 'I5': 'ID_MOR_010', 'I6': 'ID_ROY_001'});
    final w = t.edit(t.refs.write);
    expect(_refs(w), _refs(t));
    expect(w.refs.unwritten, isEmpty);
    expect(w.persons['I5']!.node.all('REFN').single.value, 'ID_MOR_010');
    expect([for (final n in w.persons['I6']!.node.all('REFN')) n.value], ['A-12', 'ID_ROY_001'], reason: 'le numéro d’un autre logiciel reste');
    expect(_refs(FamilyTree(parseGedcom(writeGedcom(w.roots)))), _refs(t));
  });

  test('ne changent plus : nom corrigé, fiche supprimée, doublon réuni', () async {
    final dir = Directory.systemTemp.createTempSync('filiation-ref');
    addTearDown(() => dir.deleteSync(recursive: true));
    final text = _file([('I1', 'Jean /Morel/', null), ('I2', 'Paul /Morel/', null), ('I3', 'Luc /Morel/', null)]);
    final f = File('${dir.path}/a.ged')..writeAsStringSync(text);
    final st = AppState(Prefs(File('${dir.path}/r.json')));
    await st.open(f.path);
    expect(_refs(st.tree), {'I1': 'ID_MOR_001', 'I2': 'ID_MOR_002', 'I3': 'ID_MOR_003'});
    await st.flush();
    expect(f.readAsStringSync(), text, reason: 'ouvrir n’écrit rien');
    st.edit('nom', (e) => e.rec('I2').setText('NAME', 'Paul /Maurel/'));
    expect(st.tree.persons['I2']!.ref, 'ID_MOR_002');
    st.edit('suppression', (e) => e.delete('I1'));
    expect(st.tree.persons['I3']!.ref, 'ID_MOR_003');
    late String made;
    st.edit('ajout', (e) => made = e.person(given: 'Guy', surname: 'Morel', sex: 'M'));
    expect(st.tree.persons[made]!.ref, 'ID_MOR_004');
    st.edit('fusion', (e) => e.merge('I3', made));
    expect([for (final q in ['ID_MOR_003', 'mor 4']) st.index.find(q).first.id], ['I3', 'I3'], reason: 'l’ancienne référence mène à la fiche gardée');
    expect(st.tree.persons['I3']!.ref, 'ID_MOR_003');
    st.undo();
    expect(st.tree.persons[made]!.ref, 'ID_MOR_004');
    await st.flush();
    st.dispose();
  });

  test('dès la première modification, l’ancienne référence d’un doublon mène à l’autre', () async {
    final dir = Directory.systemTemp.createTempSync('filiation-ref');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/a.ged')..writeAsStringSync(_file([('I1', 'Jean /Morel/', null), ('I2', 'Jean /Morel/', null), ('I3', 'Luc /Morel/', null)]));
    final st = AppState(Prefs(File('${dir.path}/r.json')));
    await st.open(f.path);
    st.edit('fusion', (e) => e.merge('I2', 'I1'));
    expect([st.tree.persons['I2']!.ref, st.tree.persons['I3']!.ref], ['ID_MOR_002', 'ID_MOR_003']);
    expect(st.index.find('ID_MOR_001').first.id, 'I2');
    await st.flush();
    st.dispose();
  });

  test('recherche par référence, entière ou commencée', () {
    final t = FamilyTree(parseGedcom(File('assets/exemple.ged').readAsStringSync())), x = SearchIndex(t);
    expect({for (final p in t.persons.values) p.ref}, hasLength(t.persons.length));
    for (final p in t.persons.values) {
      expect(x.find(p.ref).first, p);
    }
    expect(x.find('id_lav').every((p) => p.ref.startsWith('ID_LAV')), isTrue);
    expect(x.find('id_lav').length, greaterThan(5));
    expect(x.find('ID_ZZZ_999'), isEmpty);
  });

  test('les propositions numérotées « P12 » reçoivent leur référence', () async {
    final dir = Directory.systemTemp.createTempSync('filiation-ref');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/a.ged')..writeAsStringSync(_file([('P2', 'Jean /Morel/', null), ('I2', 'Paul /Morel/', null)]));
    Map<String, dynamic> old(String id, String kind, String owner, Map<String, dynamic> data) => {'id': id, 'kind': kind, 'owner': owner, 'data': data, 'reason': 'r', 'client': 'c', 'at': '2026-12-31T10:00:00', 'verdict': 'pending'};
    final st = AppState(Prefs(File('${dir.path}/r.json')));
    st.prefs.set('propositions', {
      f.path: [
        old('P1', 'person', 'I2', {'given': 'Luc', 'surname': 'Morel', 'relation': 'parent', 'relative': 'I2', 'other_parent': 'unknown'}),
        old('P2', 'person', 'P1', {'given': 'Ida', 'surname': 'Roy', 'relation': 'partner', 'relative': 'P1'}),
        old('P3', 'link', 'P1', {'relation': 'child', 'relative': 'P2', 'other_parent': 'unknown'}),
        old('P4', 'fact', 'I2', {'tag': 'BIRT', 'date': '1800'}),
      ]
    });
    await st.open(f.path);
    final a = st.assistant, l = a.proposals;
    expect([for (final x in l) x.id], ['P_P_001', 'P_P_002', 'P_L_001', 'P_N_001']);
    expect([l[1].owner, l[1].data['relative'], l[2].owner, l[2].data['relative']], ['P_P_001', 'P_P_001', 'P_P_001', 'P2'], reason: 'P2 est une fiche de ce fichier');
    expect(l[1].waitsFor, [l[0]]);
    // Un numéro ne ressert pas, même après un retrait et une réouverture.
    a.withdraw([l[3]]);
    await st.flush();
    final again = AppState(st.prefs);
    await again.open(f.path);
    expect(again.assistant.propose('fact', 'I2', {'tag': 'BIRT', 'date': '1801'}, 'r', 'c').id, 'P_N_002');
    expect(again.assistant.propose('fact', 'I2', {'tag': 'OCCU', 'detail': 'Roi'}, 'r', 'c').id, 'P_F_001');
    await again.flush();
  });

  test('les références servent dans les filtres', () {
    final t = FamilyTree(parseGedcom(File('assets/exemple.ged').readAsStringSync())), x = SearchIndex(t);
    final lav = t.persons.values.where((p) => p.ref.startsWith('ID_LAV_')).toList(), a = lav[0], b = lav[1];
    Set<Person> by(PeopleFilter f) => x.filter(f, lineOf: const {}, direct: (_) => false);
    Set<Person> name(String s) => by(PeopleFilter()..surname = s);
    Set<Person> cond(String s) => by(PeopleFilter()..more = Conditions(all: [Condition(Field.ref, s)]));
    for (final f in [name, cond]) {
      expect(f(a.ref), {a});
      expect(f(a.ref.toLowerCase().replaceAll('_', ' ')), {a});
      expect(f('${a.ref}, ${b.ref}'), {a, b});
      expect(f('ID_LAV'), lav.toSet());
      expect(f('ID_ZZZ_999'), isEmpty);
    }
    expect(cond('lav'), lav.toSet());
    expect(name('lavergne'), isNot(isEmpty), reason: 'un nom reste un nom');
    expect(by(PeopleFilter()..more = Conditions(none: [Condition(Field.ref, a.ref)])), t.persons.values.toSet()..remove(a));
    final kept = PeopleFilter()..more = Conditions(all: [Condition(Field.ref, b.ref)]);
    expect(by(PeopleFilter.fromJson(kept.toJson(null), null)), {b});
  });
}
