import 'package:filiation/model/proof.dart';
import 'package:filiation/model/register.dart';
import 'package:filiation/ui/assistant_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'proof_flow_test.dart' show press;
import 'screens_test.dart' as screens;

void main() {
  testWidgets('relire une preuve et une lecture proposées', (t) async {
    final st = await screens.start(t, const Size(1180, 860));
    final m = Registers.of(st.tree).missing.firstWhere((m) => m.sought == Sought.birth && m.people.single.father != null && !m.people.single.maybeLiving), who = m.people.single;
    late String id;
    st.edit('acte', (e) {
      id = e.create('SOUR');
      e.rec(id).add('TITL', 'Registre d’essai');
      writeRegister(e, id, places: [m.places.first.$1], images: 40);
      final b = e.rec(who.id).child('BIRT') ?? e.rec(who.id).add('BIRT');
      b.add('SOUR', '@$id@')..add('PAGE', 'vue 4')..add('QUAY', '3');
    });
    final n = Registers.of(st.tree).missing.first;
    st.assistant
      ..propose('change', who.id, {'op': 'proof', 'other': who.father!.id, 'role': 'proves', 'source_id': id, 'page': 'vue 4', 'passage': 'fils de ${who.father!.name}, vigneron'}, 'L’acte nomme le père.', 'Claude')
      ..propose('change', id, {'op': 'reading', 'from': 5, 'to': 12, 'searches': [{'owner': n.owner.id, 'event': n.sought.name}], 'result': 'Rien sur ces vues.'}, 'Vues lues aujourd’hui.', 'Claude')
      ..propose('change', id, {'op': 'register', 'records': ['birth', 'baptism'], 'from': 1800, 'to': 1820}, 'D’après la page de garde.', 'Claude');
    showProposals(t.element(find.byType(Scaffold).first), st);
    await screens.settle(t);
    await screens.shoot(t, 'preuves-propositions');
    await press(t, find.text('Accepter').first);
    expect(Proofs.of(st.tree).state((st.tree.persons[who.id]!, st.tree.persons[who.id]!.father!)), LinkState.proven);
    await press(t, find.text('Accepter').first);
    expect(Registers.of(st.tree)[id]!.readings.single.complete, isFalse);
    await press(t, find.text('Accepter').first);
    expect(Registers.of(st.tree)[id]!.from, 1800);
  });
}
