import 'package:filiation/i18n.dart';
import 'package:filiation/motion.dart';
import 'package:filiation/ui/arrangement.dart';
import 'package:filiation/ui/guide.dart';
import 'package:filiation/ui/look.dart';
import 'package:filiation/ui/main_menu.dart';
import 'package:filiation/ui/panel.dart';
import 'package:filiation/ui/panes_view.dart';
import 'package:filiation/ui/scenes/scene.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/tabs_view.dart';
import 'package:filiation/ui/theme.dart';
import 'package:filiation/ui/trip_view.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'access_test.dart' show nameless, overflows;
import 'arrangement_test.dart' show cmd, open, press;
import 'screens_test.dart' as screens;

/// Les textes et les icônes trop pâles pour leur fond. Le fond est celui des
/// boîtes et des matières traversées, jusqu'à la première opaque.
Set<String> pale(WidgetTester t, Finder inside) {
  final out = <String>{};
  for (final e in find.descendant(of: inside, matching: find.byType(RichText)).evaluate()) {
    final box = e.renderObject;
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) continue;
    // Sur un bouton qui porte un mot, l'icône n'est qu'un ornement.
    if (e.findAncestorWidgetOfExactType<Icon>() != null && e.findAncestorWidgetOfExactType<Btn>()?.label != null) continue;
    final layers = <Color>[];
    var off = false;
    e.visitAncestorElements((a) {
      final w = a.widget;
      if (w is ButtonStyleButton && !w.enabled || w is IconButton && w.onPressed == null) off = true;
      final c = switch (w) {
        ColoredBox(:final color) => color,
        DecoratedBox(decoration: BoxDecoration(:final color?), position: DecorationPosition.background) => color,
        Material(:final color?, :final type) when type != MaterialType.transparency => color,
        InputDecorator(:final decoration) when decoration.filled ?? false => decoration.fillColor,
        _ => null,
      };
      if (c != null) layers.add(c);
      return !off && (c == null || c.a < 1);
    });
    if (off) continue;
    var ground = C.cloth;
    for (final c in layers.reversed) {
      ground = Color.alphaBlend(c, ground);
    }
    void look(InlineSpan s, TextStyle up) {
      if (s is! TextSpan) return;
      final st = up.merge(s.style), text = s.text?.trim() ?? '';
      if (text.isNotEmpty) {
        final size = st.fontSize ?? 14, big = st.fontFamily == 'MaterialIcons' || size >= 24 || size >= 18.66 && (st.fontWeight ?? FontWeight.w400).index >= FontWeight.w700.index;
        final ratio = contrast(Color.alphaBlend(st.color ?? C.wool, ground), ground);
        if (ratio < (big ? 3 : 4.5) - .01) out.add('« $text » ${ratio.toStringAsFixed(2)}');
      }
      for (final c in s.children ?? const <InlineSpan>[]) {
        look(c, st);
      }
    }

    look((e.widget as RichText).text, const TextStyle());
  }
  return out;
}

/// Tout ce que la disposition d'origine permet, dans la disposition [a].
void parity(Arrangement a) {
  final tabs = a == Arrangement.onglets;
  final page = find.byType(Workspace);

  /// Les écrans propres à la disposition, puis ceux qu'elle partage.
  List<(String, VoidCallback)> places(AppState st) => [
        for (final v in [ViewKind.thread, ViewKind.trip, ViewKind.list, ViewKind.checks, ViewKind.journal, ViewKind.frame]) (v.name, () => st.show(v)),
        ('famille', () => st.showCover(Cover.near)),
        ('données', () => st.showCover(Cover.data)),
      ];

  testWidgets('${a.name} : le même menu que dans la disposition classique', (t) async {
    List<String> lines() => [for (final (g, l) in t.widget<MainMenu>(find.byType(MainMenu)).groups()) ...[g, for (final x in l) '${x.label} ${x.keys}']];
    final st = await open(t, Arrangement.fil);
    final classic = lines();
    st.setArrangement(a);
    await screens.settle(t);
    expect(lines(), classic);
  });

  for (final folded in [false, true]) {
    testWidgets('${a.name} : chaque raccourci${folded ? ', panneau replié' : ''}', (t) async {
      final st = await open(t, a), root = st.root, father = root.father!;
      const shift = LogicalKeyboardKey.shiftLeft;
      Future<void> fold() async {
        final hide = find.byTooltip(tabs ? 'Cacher le panneau' : 'Cacher la liste');
        if (!folded || hide.evaluate().isEmpty) return;
        await t.tap(hide);
        await screens.settle(t);
        expect(find.byType(SidePanel), findsNothing);
      }

      Future<void> window(String what, LogicalKeyboardKey k, {List<LogicalKeyboardKey> held = const []}) async {
        await press(t, k, held: held);
        expect(find.byType(Dialog), findsOneWidget, reason: what);
        for (var i = 0; i < 2 && find.byType(Dialog).evaluate().isNotEmpty; i++) {
          await press(t, LogicalKeyboardKey.escape);
        }
        expect(find.byType(Dialog), findsNothing, reason: what);
      }

      await fold();
      await press(t, LogicalKeyboardKey.keyF, held: [cmd]);
      final ws = t.state<WorkspaceState>(page);
      expect(ws.searchFocus.hasFocus, isTrue, reason: 'chercher');
      await t.enterText(find.descendant(of: find.byType(SidePanel), matching: find.byType(TextField)).first, father.name);
      await screens.settle(t);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await screens.settle(t);
      expect(st.selected, father, reason: 'chercher puis Entrée');
      await press(t, LogicalKeyboardKey.escape);
      expect(st.selected, isNull, reason: 'Échap désélectionne');

      await fold();
      await press(t, LogicalKeyboardKey.keyF, held: [cmd, shift]);
      expect(find.byType(FilterPanel), findsOneWidget, reason: 'filtrer');
      await fold();
      await press(t, LogicalKeyboardKey.keyH);
      expect(find.byType(PopupMenuItem<Person>), findsWidgets, reason: 'favoris et fiches vues');
      await press(t, LogicalKeyboardKey.escape);

      await fold();
      ws.canvasFocus.requestFocus();
      await t.pump();
      for (final (what, k, held, want) in [
        ('père', LogicalKeyboardKey.arrowLeft, <LogicalKeyboardKey>[], father), //
        ('enfant', LogicalKeyboardKey.arrowRight, <LogicalKeyboardKey>[], root),
        ('mère', LogicalKeyboardKey.arrowLeft, [shift], root.mother!),
        ('conjoint', LogicalKeyboardKey.arrowRight, [shift], root.mother!.partners.first),
      ]) {
        await press(t, k, held: held);
        expect(st.selected, want, reason: what);
      }
      st.select(father);
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(father.siblings, contains(st.selected), reason: 'frère ou sœur');
      st.select(father);
      await press(t, LogicalKeyboardKey.enter);
      expect(st.root, father, reason: 'Entrée met au centre');
      st.center(root);

      await window('ajouter une famille', LogicalKeyboardKey.keyA);
      await window('modifier', LogicalKeyboardKey.f2);
      await window('personne centrale', LogicalKeyboardKey.keyC);
      await window('acte', LogicalKeyboardKey.keyN, held: [cmd]);
      await window('exporter', LogicalKeyboardKey.keyE, held: [cmd]);
      await press(t, LogicalKeyboardKey.f1);
      expect(find.byType(GuideView), findsOneWidget, reason: 'guide');
      await press(t, LogicalKeyboardKey.escape);

      st.edit('Note', (e) => e.rec(root.id).add('NOTE', 'essai'));
      await press(t, LogicalKeyboardKey.keyZ, held: [cmd]);
      expect((st.undoLabel, st.redoLabel), (null, 'Note'), reason: 'annuler');
      await press(t, LogicalKeyboardKey.keyZ, held: [cmd, shift]);
      expect(st.undoLabel, 'Note', reason: 'rétablir');
      await press(t, LogicalKeyboardKey.equal, held: [cmd]);
      expect(st.textSize, greaterThan(1), reason: 'texte plus grand');
      await press(t, LogicalKeyboardKey.minus, held: [cmd]);
      expect(st.textSize, 1, reason: 'texte plus petit');

      const digits = [
        PhysicalKeyboardKey.digit1, PhysicalKeyboardKey.digit2, PhysicalKeyboardKey.digit3, PhysicalKeyboardKey.digit4, PhysicalKeyboardKey.digit5, //
        PhysicalKeyboardKey.digit6, PhysicalKeyboardKey.digit7, PhysicalKeyboardKey.digit8, PhysicalKeyboardKey.digit9, PhysicalKeyboardKey.digit0
      ];
      for (final (i, k) in digits.indexed) {
        ws.canvasFocus.requestFocus();
        await t.pump();
        await t.sendKeyEvent(LogicalKeyboardKey.digit1, physicalKey: k);
        await screens.settle(t);
        expect(st.front, ViewKind.values[i], reason: 'touche ${(i + 1) % 10}');
      }
      expect(t.takeException(), isNull);
    });
  }

  if (!tabs) {
    testWidgets('${a.name} : Ctrl + Tab passe d’un onglet du centre à l’autre', (t) async {
      final st = await open(t, a);
      const ctrl = LogicalKeyboardKey.controlLeft, tab = LogicalKeyboardKey.tab;
      for (final d in [...Desk.values.skip(1), Desk.family]) {
        await press(t, tab, held: [ctrl]);
        expect(deskOf(st), d);
      }
      await press(t, tab, held: [ctrl, LogicalKeyboardKey.shiftLeft]);
      expect(deskOf(st), Desk.graphs);
    });

    testWidgets('${a.name} : le double clic met au centre, le parcours et les lieux se voient', (t) async {
      final st = await open(t, a), root = st.root, father = root.father!;
      Future<void> twice(Finder f) async {
        await t.tap(f);
        await t.pump(const Duration(milliseconds: 80));
        await t.tap(f);
        await screens.settle(t);
      }

      await twice(find.descendant(of: find.byType(NearView), matching: find.text(father.name)).first);
      expect(st.root, father);
      await twice(find.descendant(of: find.byType(PeopleColumn), matching: find.text('${root.surname} ${root.given}')).first);
      expect(st.root, root);
      st.show(ViewKind.trip);
      st.select(father);
      await screens.settle(t);
      expect(find.descendant(of: find.byType(ToolPane), matching: find.byType(TripInfo)), findsOneWidget);
      await screens.shoot(t, 'volets-parcours');
      st.show(ViewKind.map);
      await screens.settle(t);
      expect(find.textContaining('sur la carte. Cliquez'), findsOneWidget);
    });
  }

  for (final l in builtInLooks) {
    testWidgets('${a.name} : thème ${l.name}, tout se lit', (t) async {
      final st = await open(t, a), before = C.look;
      addTearDown(() => C.look = before);
      st.select(st.root.father);
      st.toggleFavorite(st.root.mother!);
      st.setLook(l);
      for (final (name, go) in places(st)) {
        go();
        await screens.settle(t);
        await screens.shoot(t, 'theme-${l.id}-${a.name}-$name');
        expect(C.look.id, l.id);
        expect(pale(t, tabs ? find.byType(TabStrip) : find.byType(PanesToolbar)), isEmpty, reason: '$name, en haut');
        if (tabs) {
          if (name == 'famille') expect(pale(t, find.byType(NearView)), isEmpty, reason: name);
          if (name == 'données') expect(pale(t, find.byType(RecordPage)), isEmpty, reason: name);
        } else {
          for (final w in [DeskBar, ToolPane, PanesStatus, if (name == 'famille') NearView, if (name == 'données') RecordPage, if (find.byType(PeopleColumn).evaluate().isNotEmpty) PeopleColumn]) {
            expect(pale(t, find.byType(w)), isEmpty, reason: '$name, $w');
          }
        }
      }
    });
  }

  testWidgets('${a.name} : la tabulation atteint chaque zone', (t) async {
    await open(t, a);
    final seen = <Type>{}, names = <String>{};
    final zones = tabs ? [TabStrip, SidePanel, SceneView] : [PanesToolbar, SidePanel, DeskBar, NearView, ToolPane];
    // La liste des personnes ne retient pas le clavier : on passe au-delà.
    for (var i = 0; i < 140 && !(seen.containsAll(zones.where((z) => z != SceneView))); i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      final c = FocusManager.instance.primaryFocus!.context!;
      c.visitAncestorElements((e) {
        if (zones.contains(e.widget.runtimeType)) seen.add(e.widget.runtimeType);
        if (e.widget case final Btn b) names.add(b.label ?? b.tip ?? '');
        return true;
      });
    }
    expect(seen, containsAll(zones.where((z) => z != SceneView)));
    expect(names, isNot(contains('')));
  });

  testWidgets('${a.name} : moins d’animations', (t) async {
    final st = await open(t, a);
    calmed.value = true;
    addTearDown(() => calmed.value = false);
    for (final v in [ViewKind.up, ViewKind.wheel, ViewKind.trip]) {
      st.show(v);
      await t.pump();
      await t.pump();
      expect(t.state<SceneViewState>(find.byType(SceneView)).moving, isFalse, reason: v.name);
    }
    await screens.settle(t);
  });

  for (final french in [true, false]) {
    testWidgets('${a.name} : bloc-notes et texte à 200 %, en ${french ? 'français' : 'anglais'}', (t) async {
      final spoken = t.ensureSemantics();
      final st = await open(t, a, const Size(1000, 700));
      st.setLanguage(french);
      addTearDown(() => isFrench = true);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      t.state<WorkspaceState>(page).toggleNotes();
      for (final (name, go) in places(st)) {
        final bad = await overflows(() async {
          go();
          await screens.settle(t);
          await screens.shoot(t, 'notes-${a.name}-${french ? 'fr' : 'en'}-$name');
        });
        expect(bad, isEmpty, reason: name);
        expect(nameless(t), isEmpty, reason: name);
      }
      spoken.dispose();
    });
  }
}
