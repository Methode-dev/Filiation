import 'package:filiation/gedcom/node.dart';
import 'package:filiation/model/proof.dart';
import 'package:filiation/model/register.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/ui/register_view.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'proof_flow_test.dart' show press;
import 'screens_test.dart' as screens;

void main() {
  test('les fichiers se numérotent dans l’ordre des nombres', () {
    expect(numbered(['/a/vue10.jpg', '/a/vue2.jpg', '/a/vue1.jpg'], 40), {40: '/a/vue1.jpg', 41: '/a/vue2.jpg', 42: '/a/vue10.jpg'});
  });

  testWidgets('du registre à la preuve', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    // Un ancêtre daté, sans acte, dont les deux parents sont connus.
    final w = wanted(Proofs.of(st.tree), st.root).firstWhere((w) => w.tag == 'BIRT' && !w.review && w.links.length == 2 && !(w.owner as Person).maybeLiving && Registers.of(st.tree).missing.any((m) => m.owner == w.owner && m.sought == Sought.birth));
    final who = w.owner as Person, m = Registers.of(st.tree).missing.firstWhere((m) => m.owner == who && m.sought == Sought.birth);
    st.openJournal(JournalPart.registers);
    await screens.settle(t);
    await press(t, find.text('Ajouter un registre'));
    Future<void> type(String label, String text) async {
      await t.enterText(find.widgetWithText(TextField, label).first, text);
      await t.pump();
    }

    final y = m.from.floor();
    await type('Titre du registre', 'Registre d’essai');
    await type('Commune ou paroisse', m.places.first.$1);
    await press(t, find.text('Naissances'));
    await type('De l’année', '${y - 3}');
    await type('À l’année', '${y + 4}');
    await type('Nombre d’images', '80');
    await screens.shoot(t, 'registre-saisie');
    await press(t, find.text('Enregistrer'));
    final id = Registers.of(st.tree).all.single.source.id;
    Register reg() => Registers.of(st.tree)[id]!;
    Expected him() => Registers.of(st.tree).expected(reg()).firstWhere((e) => e.missing.owner.id == who.id && e.missing.sought == Sought.birth);
    expect(him().left, 80);
    st.edit('repères', (e) {
      for (final (i, k) in [(1, -3), (20, -1), (50, 2), (70, 4)]) {
        setMark(e, id, i, '${y + k}');
      }
      setFlaw(e, id, 33, false);
      addReading(e, id, 1, 12, by: 'Anne', date: '1 JAN 2027');
      addLater(e, id, 61, 'Mariage à relire');
    });
    await screens.settle(t);
    await screens.shoot(t, 'registre-liste');
    await press(t, find.text('Registre d’essai'));
    await press(t, find.text('Tout le registre'));
    await press(t, find.text(who.name));
    await screens.shoot(t, 'registre-atelier');

    // Lecture ciblée : elle ne compte que pour lui.
    final left = him().left!;
    await t.enterText(find.widgetWithText(TextField, 'De'), '20');
    await t.enterText(find.widgetWithText(TextField, 'À'), '29');
    await t.pump();
    await press(t, find.text('Lu pour la personne cochée'));
    expect(him().left, left - 10);
    expect(reg().readings.last.complete, isFalse);
    expect(st.tree.persons[who.id]!.research, hasLength(1));
    await screens.shoot(t, 'registre-cible');
    await press(t, find.byTooltip('Annuler : Images 20 à 29 lues'));
    expect(him().left, left);

    // L'acte est trouvé : saisie ordinaire, puis une question par parent.
    for (final dark in [true, false]) {
      st.setLook(st.lookFor(dark: dark));
      await screens.settle(t);
      await screens.shoot(t, 'registre-${dark ? 'sombre' : 'clair'}');
    }
    final row = find.ancestor(of: find.text(who.name), matching: find.byType(RowTap)).last;
    await press(t, find.descendant(of: row, matching: find.byIcon(Icons.history_edu)));
    expect(find.text('Saisir un acte'), findsWidgets);
    Finder inside(String key, String label) => find.descendant(of: find.byKey(ValueKey('party-$key')), matching: find.widgetWithText(TextField, label));
    for (final (k, q) in [('father', who.father!), ('mother', who.mother!)]) {
      await t.ensureVisible(inside(k, 'Prénoms'));
      await t.enterText(inside(k, 'Prénoms'), q.given);
      await t.enterText(inside(k, 'Nom de naissance'), q.surname);
      await t.pump(const Duration(milliseconds: 300));
    }
    await screens.settle(t);
    await screens.shoot(t, 'registre-acte');
    await press(t, find.text('Enregistrer l’acte'));
    expect(find.text('Que prouve cet acte ?'), findsOneWidget);
    await screens.shoot(t, 'registre-question');
    await press(t, find.text('Il le prouve'));
    await press(t, find.text('Il n’en dit rien').last);
    final p = st.tree.persons[who.id]!, all = Proofs.of(st.tree);
    expect((all.state((p, p.father!)), all.state((p, p.mother!))), (LinkState.proven, LinkState.none));
    expect(all.proofs((p, p.father!)).single.page, startsWith('vue '));
    expect(Registers.of(st.tree).expected(reg()).any((e) => e.missing.owner.id == who.id && e.missing.sought == Sought.birth), isFalse, reason: 'l’acte est trouvé');
    await press(t, find.text('Fermer').last);
    final again = FamilyTree(parseGedcom(writeGedcom(st.tree.roots)));
    expect(Registers.of(again)[id]!.readings, hasLength(1));
  });

  testWidgets('petite fenêtre, et le registre depuis « À consolider »', (t) async {
    final st = await screens.start(t, const Size(900, 620));
    final regs = Registers.of(st.tree), w = wanted(Proofs.of(st.tree), st.root).firstWhere((w) => !w.review && regs.missing.any((m) => m.owner == w.owner && m.sought.tag == w.tag));
    final m = regs.missing.firstWhere((m) => m.owner == w.owner && m.sought.tag == w.tag);
    st.edit('registre', (e) {
      final s = e.create('SOUR');
      e.rec(s).add('TITL', 'Registre d’essai');
      writeRegister(e, s, places: [m.places.first.$1], acts: {}, from: m.from.floor() - 1, to: m.to.ceil() + 1, images: 40);
    });
    st.openJournal(JournalPart.strengthen);
    await screens.settle(t);
    final open = find.text('Ouvrir le registre');
    await t.scrollUntilVisible(open, 200, scrollable: find.byType(Scrollable).last);
    await screens.shoot(t, 'registre-consolider');
    await press(t, open);
    expect(find.text('Qui chercher'), findsOneWidget);
    await screens.shoot(t, 'registre-petit');
    await t.enterText(find.widgetWithText(TextField, 'De'), '1');
    await t.enterText(find.widgetWithText(TextField, 'À'), '40');
    await t.pump();
    await press(t, find.text('Tout lu'));
    expect(Registers.of(st.tree).all.single.readings.single.complete, isTrue);
    // Lu en entier sans rien trouver : c'est un résultat, et le fichier le garde.
    final after = Registers.of(FamilyTree(parseGedcom(writeGedcom(st.tree.roots))));
    final him = after.expected(after.all.single).firstWhere((e) => e.missing.owner.id == w.owner.id && e.missing.sought.tag == w.tag);
    expect((him.left, him.status), (0, 'Absent du registre'));
    st.openJournal(JournalPart.registers);
    await screens.settle(t);
    await screens.shoot(t, 'registre-non-trouve');
  });
}
