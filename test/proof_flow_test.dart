import 'package:filiation/model/proof.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/ui/person_card.dart';
import 'package:filiation/ui/proof_view.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' as screens;

Future<void> press(WidgetTester t, Finder f) async {
  await t.ensureVisible(f.first);
  await t.pump();
  await t.tap(f.first);
  await screens.settle(t);
}

void main() {
  testWidgets('relire un acte : prouver le père laisse la mère à relire', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    LinkState now(Link l) => Proofs.of(st.tree).state((st.tree.persons[l.$1.id]!, st.tree.persons[l.$2.id]!));
    // Un acte original qui nomme les deux parents.
    final child = st.tree.persons.values.firstWhere((p) => p.parents.length == 2 && p.parents.every((q) => q.surname.isNotEmpty && q.given.length > 2) && p.birth != null && p.birth!.citations.isEmpty && Proofs.of(st.tree).acts(p).isEmpty && st.kinship.rootAncestors.containsKey(p));
    final a = child.parents[0], b = child.parents[1];
    st.edit('acte', (e) {
      final s = e.create('SOUR');
      e.rec(s).add('TITL', 'Registre d’essai');
      final c = e.rec(child.id).child('BIRT')!.add('SOUR', '@$s@')..add('PAGE', 'vue 48')..add('QUAY', '3');
      writeQuote(c, 'Ce jour a été baptisé ${child.given}, né de ${a.name} et de ${b.name} son épouse');
    });
    expect((now((child, a)), now((child, b))), (LinkState.review, LinkState.review));
    st.openJournal(JournalPart.strengthen);
    await screens.settle(t);
    await screens.shoot(t, 'preuves-consolider');
    st.select(st.tree.persons[child.id]);
    await screens.settle(t);
    expect(find.byType(LinkBtn), findsNWidgets(2));
    await screens.shoot(t, 'preuves-fiche');
    await press(t, find.descendant(of: find.byType(PersonCard), matching: find.byType(LinkBtn)));
    await screens.shoot(t, 'preuves-lien');
    await press(t, find.text('Il le prouve'));
    expect((now((child, a)), now((child, b))), (LinkState.proven, LinkState.review));
    expect(find.textContaining('Prouve : Registre d’essai'), findsOneWidget);
    await screens.shoot(t, 'preuves-prouve');
    // Une contradiction d'une autre source, puis son explication.
    await press(t, find.text('Ajouter une preuve'));
    await press(t, find.text('Contredit'));
    await t.enterText(find.widgetWithText(TextField, 'Source (registre, livre, site…)'), 'Table décennale');
    await t.pump();
    await screens.shoot(t, 'preuves-saisie');
    await press(t, find.text('Enregistrer'));
    expect(now((child, a)), LinkState.contested);
    await screens.shoot(t, 'preuves-conteste');
    await press(t, find.text('Écarter avec une explication'));
    await t.enterText(find.widgetWithText(TextField, 'Explication'), 'Un cousin du même nom');
    await t.pump();
    await press(t, find.widgetWithText(FilledButton, 'Écarter'));
    expect(now((child, a)), LinkState.proven);
    expect(find.textContaining('Écartée : Un cousin'), findsOneWidget);
    st.undo();
    await screens.settle(t);
    expect(now((child, a)), LinkState.contested);
    await press(t, find.text('Fermer'));

    for (final dark in [false, true]) {
      st.setLook(st.lookFor(dark: dark));
      st.show(ViewKind.up);
      st.showProofLines(true);
      await screens.settle(t);
      await screens.shoot(t, 'preuves-arbre-${dark ? 'sombre' : 'clair'}');
    }
    final far = st.kinship.rootAncestors.entries.firstWhere((e) => e.value == 4).key;
    showChain(t.element(find.byType(PersonCard).first), st, far);
    await screens.settle(t);
    expect(find.text('Chemin de preuve'), findsOneWidget);
    expect(find.textContaining('maillon le plus faible'), findsWidgets);
    await screens.shoot(t, 'preuves-chemin');
  });

  testWidgets('à consolider : relire, connu de la famille, petite fenêtre', (t) async {
    final st = await screens.start(t, const Size(900, 620));
    st.openJournal(JournalPart.strengthen);
    await screens.settle(t);
    await screens.shoot(t, 'preuves-consolider-petit');
    final n = wanted(Proofs.of(st.tree), st.root).length;
    final known = find.widgetWithText(Btn, 'Connu de la famille');
    if (known.evaluate().isNotEmpty) {
      await press(t, known);
      expect(wanted(Proofs.of(st.tree), st.root).length, lessThan(n));
    }
    final again = find.widgetWithText(Btn, 'Relire l’acte');
    await t.scrollUntilVisible(again, 300, scrollable: find.descendant(of: find.byType(ConsolidateView), matching: find.byType(Scrollable)).first);
    await press(t, again);
    await screens.shoot(t, 'preuves-relire');
    expect(find.text('Il l’appuie'), findsWidgets);
  });
}
