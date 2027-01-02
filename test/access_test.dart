import 'package:filiation/motion.dart';
import 'package:filiation/ui/guide.dart';
import 'package:filiation/ui/keyboard_entry.dart';
import 'package:filiation/ui/customize.dart';
import 'package:filiation/ui/first_steps.dart';
import 'package:filiation/ui/assistant_view.dart';
import 'package:filiation/ui/conditions_view.dart';
import 'package:filiation/ui/context_view.dart';
import 'package:filiation/ui/deed_view.dart';
import 'package:filiation/ui/event_picker.dart';
import 'package:filiation/ui/export_dialog.dart';
import 'package:filiation/ui/film_dialog.dart';
import 'package:filiation/ui/forms.dart';
import 'package:filiation/ui/import_view.dart';
import 'package:filiation/ui/line_view.dart';
import 'package:filiation/ui/pair_view.dart';
import 'package:filiation/ui/print_dialog.dart';
import 'package:filiation/ui/proof_view.dart';
import 'package:filiation/ui/register_view.dart';
import 'package:filiation/ui/settings.dart';
import 'package:filiation/ui/scenes/scene.dart';
import 'package:filiation/ui/share_view.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/tabs_view.dart';
import 'package:filiation/ui/theme.dart';
import 'package:filiation/ui/update_bar.dart';
import 'package:filiation/ui/values_view.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' as screens;

/// Ce qui déborde pendant [f], avec l'endroit du code.
Future<Set<String>> overflows(Future<void> Function() f) async {
  final out = <String>{}, before = FlutterError.onError;
  FlutterError.onError = (d) {
    final text = d.toString(), at = RegExp(r'lib/ui/[^\s:]+:\d+').firstMatch(text)?[0];
    out.add('${d.exceptionAsString().split('\n').first} $at');
  };
  try {
    await f();
  } finally {
    FlutterError.onError = before;
  }
  return out;
}

/// Chaque fenêtre de l'application, ouverte comme depuis ses menus.
final Map<String, void Function(BuildContext, AppState, WorkspaceState)> windows = {
  'preuves': (c, st, _) => showProofs(c, st, [(st.root, st.root.father!)]),
  'preuve': (c, st, _) => editProof(c, st, (st.root, st.root.father!)),
  'chemin': (c, st, _) => showChain(c, st, st.root.father!.father!),
  'partage': (c, st, _) => showShare(c, st),
  'mises à jour': (c, st, _) => showUpdates(c, st),
  'personne': (c, st, _) => editPerson(c, st, st.root),
  'parent': (c, st, _) => addRelative(c, st, st.root, Relative.values.last),
  'filiation': (c, st, _) => editBonds(c, st, st.root),
  'témoins': (c, st, _) => editAssociates(c, st, st.root),
  'métier': (c, st, _) => addJob(c, st, [st.root]),
  'événement': (c, st, _) => editEvent(c, st, st.root, st.root.birth),
  'choix d’événement': (c, st, _) => addEvent(c, st, st.root),
  'source': (c, st, _) => editSource(c, st, null),
  'recherche': (c, st, _) => editResearch(c, st, st.root),
  'acte': (c, st, _) => showDeed(c, st),
  'export': (c, st, _) => openExport(c, st, null),
  'impression': (c, st, _) => openPrint(c, st),
  'conditions': (c, st, _) => showConditions(c, st),
  'registre': (c, st, _) => editRegister(c, st),
  'assistant': (c, st, _) => showAssistant(c, st),
  'propositions': (c, st, _) => showProposals(c, st),
  'lignée': (c, st, _) => showLine(c, st, st.root.father!),
  'import': (c, st, _) => showImport(c, st),
  'lieux': (c, st, _) => showValues(c, st),
  'personnalisation, thème': (c, st, _) => showCustomize(c, st, Custom.theme),
  'personnalisation, disposition': (c, st, _) => showCustomize(c, st),
  'ouvrir un onglet': (c, st, _) => showOpenTab(c, st),
  'médias': (c, st, _) => showMediaPlaces(c, st),
  'contexte': (c, st, ws) => showContextBook(c, ws.trip),
  'vidéo': (c, st, ws) => showFilm(c, ws.trip),
  'comparaison': (c, st, _) => showPair(c, st, st.root.father!, st.root.mother!),
  'signes': (c, st, ws) => ws.legend(),
  'premiers pas': (c, st, _) => showFirstSteps(c, st),
  'guide': (c, st, _) => showGuide(c, st, topic: 'fiche'),
  'personnalisation, texte': (c, st, _) => showCustomize(c, st, Custom.text),
  'clavier': (c, st, _) => enterFamily(c, st, st.root),
};

/// Ce que le lecteur d'écran trouverait sans nom.
List<String> nameless(WidgetTester t) {
  final out = <String>[];
  void walk(SemanticsNode n) {
    final d = n.getSemanticsData();
    final acts = d.hasAction(SemanticsAction.tap) || d.hasFlag(SemanticsFlag.isButton) || d.hasFlag(SemanticsFlag.isTextField);
    if (acts && !n.isInvisible && !n.isMergedIntoParent && !d.hasFlag(SemanticsFlag.isHidden) && [d.label, d.value, d.hint, d.tooltip].every((s) => s.trim().isEmpty)) out.add('${n.rect} ${d.hasFlag(SemanticsFlag.isTextField) ? 'champ' : 'bouton'}');
    n.visitChildren((c) {
      walk(c);
      return true;
    });
  }

  walk(t.binding.pipelineOwner.semanticsOwner!.rootSemanticsNode!);
  return out;
}

void main() {
  const part = int.fromEnvironment('part', defaultValue: -1);
  for (final size in const [Size(1440, 900), Size(1000, 700)]) {
    testWidgets('vues, texte à 200 %, ${size.width.toInt()}', (t) async {
      final st = await screens.start(t, size);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final far = st.root.father!.father!;
      for (final v in ViewKind.values) {
        final bad = await overflows(() async {
          st.show(v);
          await screens.settle(t);
          await screens.shoot(t, 'grand-${size.width.toInt()}-${v.name}');
          st.select(far);
          await screens.settle(t);
          await screens.shoot(t, 'grand-${size.width.toInt()}-${v.name}-fiche');
          st.select(null);
          await t.pump();
        });
        expect(bad, isEmpty, reason: v.name);
      }
    });
  }

  for (final (i, w) in windows.entries.indexed) {
    if (part >= 0 && i % 4 != part) continue;
    testWidgets('fenêtre ${w.key} : texte à 200 %, noms et clavier', (t) async {
      final spoken = t.ensureSemantics();
      final st = await screens.start(t, const Size(1000, 700));
      final ws = t.state<WorkspaceState>(find.byType(Workspace));
      w.value(ws.context, st, ws);
      await screens.settle(t);
      expect(find.byType(Dialog), findsWidgets);
      expect(nameless(t), isEmpty);
      // La tabulation reste dans la fenêtre et passe d'un élément à l'autre.
      final reached = <FocusNode>{};
      for (var k = 0; k < 12; k++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
        final f = FocusManager.instance.primaryFocus!;
        reached.add(f);
        expect(f.context!.findAncestorWidgetOfExactType<Dialog>(), isNotNull, reason: 'tabulation $k');
      }
      expect(reached, isNotEmpty);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final bad = await overflows(() async {
        await screens.settle(t);
        await screens.shoot(t, 'fenetre-$i');
      });
      expect(bad, isEmpty);
      t.platformDispatcher.clearTextScaleFactorTestValue();
      // La première fois peut ne fermer qu'une liste de suggestions.
      for (var k = 0; k < 2 && find.byType(Dialog).evaluate().isNotEmpty; k++) {
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await screens.settle(t);
      }
      expect(find.byType(Dialog), findsNothing, reason: 'Échap ferme la fenêtre');
      spoken.dispose();
    });
  }

  for (final size in const [Size(1440, 900), Size(1000, 700)]) {
    testWidgets('bloc-notes : texte à 200 % et noms, ${size.width.toInt()}', (t) async {
      final spoken = t.ensureSemantics();
      final st = await screens.start(t, size);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      t.state<WorkspaceState>(find.byType(Workspace)).toggleNotes();
      for (final v in ViewKind.values) {
        final bad = await overflows(() async {
          st.show(v);
          await screens.settle(t);
          await screens.shoot(t, 'grand-notes-${size.width.toInt()}-${v.name}');
        });
        expect(bad, isEmpty, reason: v.name);
        expect(nameless(t), isEmpty, reason: v.name);
      }
      spoken.dispose();
    });
  }

  testWidgets('lecteur d’écran : chaque bouton de chaque vue a un nom', (t) async {
    final spoken = t.ensureSemantics();
    final st = await screens.start(t, const Size(1440, 900));
    for (final v in ViewKind.values) {
      st.show(v);
      st.select(null);
      await screens.settle(t);
      expect(nameless(t), isEmpty, reason: v.name);
      st.select(st.root.father);
      await screens.settle(t);
      expect(nameless(t), isEmpty, reason: '${v.name}, fiche');
    }
    st.show(ViewKind.thread);
    await screens.settle(t);
    expect(find.bySemanticsLabel(RegExp('^${st.root.father!.name}, .*Père')), findsWidgets);
    spoken.dispose();
  });

  testWidgets('clavier : on atteint la vue, le panneau et la fiche', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    final seen = <String>{};
    for (var i = 0; i < 45; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      final c = FocusManager.instance.primaryFocus!.context!;
      final b = c.findAncestorWidgetOfExactType<Btn>();
      if (b != null) seen.add(b.label ?? b.tip ?? '');
    }
    expect(seen, containsAll(['Cadre', 'Époques', 'Exporter et imprimer']));
    expect(seen, isNot(contains('')));
    expect(st.isOpen, isTrue);
  });

  testWidgets('moins d’animations : le dessin et la carte changent d’un coup', (t) async {
    final st = await screens.start(t, const Size(1440, 900));
    calmed.value = true;
    addTearDown(() => calmed.value = false);
    await t.pump();
    for (final v in [ViewKind.up, ViewKind.wheel, ViewKind.trip]) {
      st.show(v);
      await t.pump();
      await t.pump();
      expect(t.state<SceneViewState>(find.byType(SceneView)).moving, isFalse, reason: v.name);
    }
    st.select(st.root.father!.father!);
    await t.pump();
    await t.pump();
    expect(t.state<SceneViewState>(find.byType(SceneView)).moving, isFalse, reason: 'fil rouge');
    calmed.value = false;
    await t.pump();
    st.show(ViewKind.thread);
    await t.pump();
    expect(t.state<SceneViewState>(find.byType(SceneView)).moving, isTrue, reason: 'et sinon le dessin se déplace');
  });
}
