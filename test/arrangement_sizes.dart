import 'package:filiation/ui/arrangement.dart';
import 'package:filiation/ui/guide_spots.dart';
import 'package:filiation/ui/panes_view.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'access_test.dart' show nameless, overflows;
import 'arrangement_test.dart' show open, press;
import 'screens_test.dart' as screens;

/// Une disposition dans chaque taille de fenêtre, et sous la goutte du guide.
/// Un fichier de test par disposition : ils tournent en même temps.
void everySize(Arrangement a) {
  for (final (size, growth) in const [(Size(1440, 900), 1.0), (Size(900, 620), 1.0), (Size(1440, 900), 2.0), (Size(1000, 700), 2.0), (Size(820, 560), 2.0)]) {
    testWidgets('${a.name} : ${size.width.toInt()}, texte à ${(growth * 100).toInt()} %', (t) async {
      final spoken = t.ensureSemantics();
      final st = await screens.start(t, size);
      t.platformDispatcher.textScaleFactorTestValue = growth;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final far = st.root.father!.father!, tag = '${a.name}-${size.width.toInt()}-${(growth * 100).toInt()}';
      Future<void> check(String what) async {
        final bad = await overflows(() async {
          await screens.settle(t);
          await screens.shoot(t, '$tag-$what');
        });
        expect(bad, isEmpty, reason: what);
        expect(nameless(t), isEmpty, reason: what);
      }

      // Le passage d'une disposition à l'autre compte aussi.
      expect(await overflows(() async {
        st.setArrangement(a);
        await screens.settle(t);
      }), isEmpty);
      for (final v in ViewKind.values) {
        st.show(v);
        st.select(null);
        await check(v.name);
        st.select(far);
        await check('${v.name}-choix');
      }
      for (final c in Cover.values) {
        st.showCover(c);
        await check(c.name);
      }
      if (a == Arrangement.onglets) {
        st.openTree(far);
        await check('autre-centre');
      } else if (a == Arrangement.volets) {
        final ws = t.state<WorkspaceState>(find.byType(Workspace));
        await t.tap(find.byTooltip(find.byType(ToolPane).evaluate().isEmpty ? 'Montrer les outils' : 'Cacher les outils'));
        await check('outils');
        expect(ws.mounted, isTrue);
      }
      spoken.dispose();
    });
  }
}

void everySpot(Arrangement a) {
  testWidgets('${a.name} : la goutte du guide trouve chaque endroit', (t) async {
    final st = await open(t, a, const Size(1280, 800));
    final c = t.element(find.byType(Workspace));
    for (final id in guideSpots.keys) {
      // Le pire départ : une fiche cache les vues.
      a == Arrangement.onglets ? st.openPerson(st.root) : st.showCover(Cover.data);
      await screens.settle(t);
      showSpot(c, st, id, back: () {});
      await screens.settle(t);
      expect(find.text('Revenir au guide'), findsOneWidget, reason: id);
      final r = GuideSpot.find(guideSpots[id]!.at)!;
      expect((Offset.zero & const Size(1280, 800)).contains(r.center), isTrue, reason: id);
      await press(t, LogicalKeyboardKey.escape);
    }
  });
}
