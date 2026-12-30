import 'dart:io';
import 'dart:ui' as ui;

import 'package:filiation/i18n.dart';
import 'package:filiation/main.dart';
import 'package:filiation/model/gazetteer.dart';
import 'package:filiation/ui/scenes/map_scene.dart';
import 'package:filiation/ui/scenes/scene.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Affiche chaque écran à trois tailles ; un débordement fait échouer le test.
/// Avec SHOTS=dossier, garde les images. Avec GED=fichier, prend ce fichier.
final shots = Platform.environment['SHOTS'];
final ged = Platform.environment['GED'];

Future<void> fonts() async {
  final files = {
    'Bricolage': ['Bricolage'], 'AlfaSlabOne': ['AlfaSlab'], 'AlegreyaSans': ['Alegreya'], //
  };
  for (final e in files.entries) {
    final l = FontLoader(e.key);
    for (final f in Directory('assets/fonts').listSync().whereType<File>().where((f) => e.value.any((p) => f.uri.pathSegments.last.startsWith(p)) && f.path.endsWith('.ttf'))) {
      l.addFont(f.readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    await l.load();
  }
  final icons = File('${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(icons.readAsBytes().then((b) => ByteData.sublistView(b)))).load();
}

Gazetteer? atlas;

Future<AppState> start(WidgetTester t, Size size, {bool open = true}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final st = AppState(Prefs(null));
  isFrench = true;
  await t.runAsync(() async {
    await fonts();
    await prepareCloth();
    st.gazetteer = atlas ??= await Gazetteer.load();
    await WorldMap.load();
    if (open) ged == null ? await st.openExample() : await st.open(ged!);
  });
  await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: FiliationApp(st)));
  await settle(t);
  return st;
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 400));
  }
}

Future<void> shoot(WidgetTester t, String name) async {
  expect(t.takeException(), isNull, reason: name);
  if (shots == null) return;
  await t.runAsync(() async {
    final img = await (t.renderObject(find.byKey(const Key('shot'))) as RenderRepaintBoundary).toImage();
    final b = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$shots/$name.png').writeAsBytesSync(b!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('accueil', (t) async {
    await start(t, const Size(1280, 800), open: false);
    await shoot(t, 'accueil');
  });

  for (final v in ViewKind.values) {
    testWidgets('vue ${v.name}', (t) async {
      final st = await start(t, const Size(1440, 900));
      st.show(v);
      if (v == ViewKind.down) st.center(st.kinship.rootAncestors.entries.firstWhere((e) => e.value == 3).key);
      await settle(t);
      await shoot(t, 'vue-${v.name}');
      final far = st.kinship.rootAncestors.keys.reduce((a, b) => (st.kinship.rootAncestors[a]! >= st.kinship.rootAncestors[b]!) ? a : b);
      st.select(far);
      await settle(t);
      await shoot(t, 'vue-${v.name}-choix');
      t.view.physicalSize = const Size(900, 620);
      await settle(t);
      await shoot(t, 'vue-${v.name}-petit');
    });
  }

  testWidgets('anglais et dialogues', (t) async {
    final st = await start(t, const Size(1280, 820));
    final ws = t.state<WorkspaceState>(find.byType(Workspace));
    ws.export();
    await settle(t);
    await shoot(t, 'export-vue');
    await t.tap(find.text('L’arbre en GEDCOM').first);
    await settle(t);
    await shoot(t, 'export-gedcom');
    for (final l in ['Livre de famille', 'numérotée']) {
      final f = find.descendant(of: find.byType(Dialog), matching: find.textContaining(l));
      if (f.evaluate().isEmpty) continue;
      await t.tap(f.first, warnIfMissed: false);
      await settle(t);
    }
    await shoot(t, 'export-rapport');
    await t.tap(find.text('Fermer'));
    await settle(t);
    ws.legend();
    await settle(t);
    await shoot(t, 'signes');
    await t.tap(find.text('Fermer'));
    await settle(t);
    ws.panel.currentState!.openFilter();
    await settle(t);
    await shoot(t, 'filtres');
    st.setLanguage(false);
    await settle(t);
    await shoot(t, 'anglais');
  });
}
