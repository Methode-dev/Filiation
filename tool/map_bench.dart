// Mesure la carte sur la vraie carte graphique, sans lire ni écrire de réglages.
// flutter run --profile -d macos -t tool/map_bench.dart
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:filiation/main.dart';
import 'package:filiation/model/gazetteer.dart';
import 'package:filiation/ui/scenes/map_scene.dart';
import 'package:filiation/ui/scenes/scene.dart';
import 'package:filiation/ui/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final st = AppState(Prefs(null));
  await prepareCloth();
  await st.openExample();
  st.gazetteer = await Gazetteer.load();
  await WorldMap.load();
  runApp(FiliationApp(st));
  final times = <FrameTiming>[];
  SchedulerBinding.instance.addTimingsCallback(times.addAll);
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  SceneViewState? view() {
    SceneViewState? found;
    void look(Element e) {
      if (e is StatefulElement && e.state is SceneViewState) found = e.state as SceneViewState;
      e.visitChildren(look);
    }
    WidgetsBinding.instance.rootElement!.visitChildren(look);
    return found;
  }

  Future<void> run(String name, double? sx, [double zoom = 1]) async {
    final v = view()!;
    if (sx != null) v.cam.sx = v.cam.sy = sx;
    final c = v.cam.center;
    await wait(300);
    times.clear();
    final gaps = <int>[];
    final clock = Stopwatch()..start();
    for (var i = 0; i < 60; i++) {
      v.cam.center = c + Offset(cos(i / 8) * 60 / v.cam.sx, sin(i / 8) * 60 / v.cam.sx);
      v.cam.sx = v.cam.sy = v.cam.sx * (i < 30 ? zoom : 1 / zoom);
      // ignore: invalid_use_of_protected_member
      v.setState(() {});
      await SchedulerBinding.instance.endOfFrame;
      gaps.add(clock.elapsedMicroseconds);
      clock.reset();
    }
    await wait(1200);
    v.cam.center = c;
    String med(Iterable<int> x) {
      final l = x.toList()..sort();
      return l.isEmpty ? '?' : '${(l[l.length ~/ 2] / 1000).toStringAsFixed(1)} (pire ${(l[(l.length * .95).floor()] / 1000).toStringAsFixed(1)})';
    }
    stdout.writeln('BANC $name : ${times.length} images, calcul ${med(times.map((t) => t.buildDuration.inMicroseconds))} ms, dessin ${med(times.map((t) => t.rasterDuration.inMicroseconds))} ms, entre deux images ${med(gaps)} ms, maximum ${(gaps.reduce(max) / 1000).round()} ms');
  }

  await wait(1500);
  st.show(ViewKind.up);
  await wait(1500);
  await run('ascendance', null);
  st.show(ViewKind.map);
  await wait(1500);
  await run('carte départ', null);
  for (final sx in [5.0, 30.0, 80.0, 300.0, 900.0]) {
    await run('carte $sx', sx);
  }
  await run('zoom continu', 80, 1.04);
  final out = Platform.environment['OUT'];
  if (out != null) {
    // ignore: use_build_context_synchronously
    final box = view()!.context.findRenderObject()!;
    RenderRepaintBoundary? edge;
    void look(RenderObject o) => o is RenderRepaintBoundary ? edge ??= o : o.visitChildren(look);
    look(box);
    final png = await (await edge!.toImage()).toByteData(format: ImageByteFormat.png);
    File(out).writeAsBytesSync(png!.buffer.asUint8List());
  }
  final v = PlatformDispatcher.instance.views.first;
  stdout.writeln('BANC fenêtre ${v.physicalSize.width.round()} × ${v.physicalSize.height.round()}, écran ${v.display.refreshRate.round()} Hz');
  exit(0);
}
