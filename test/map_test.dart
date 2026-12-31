import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:filiation/ui/scenes/map_scene.dart';
import 'package:filiation/ui/scenes/scene.dart';
import 'package:filiation/ui/scenes/world_map.dart';
import 'package:filiation/ui/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' show start;

/// La carte doit rester fluide : le fond ne se redessine qu'en cas de besoin,
/// et avec peu de points.
void main() {
  test('un contour allégé garde ses bouts et ses écarts', () {
    final v = Float32List.fromList([0, 0, 1, .01, 2, 0, 3, 2, 4, 0]);
    expect(simplify(v, .1), [0, 0, 2, 0, 3, 2, 4, 0]);
    expect(simplify(Float32List.fromList([0, 0, 1, 1]), .1), hasLength(4));
    expect(simplify(Float32List.fromList([0, 0, 2, 0, 2, 2, 0, 0]), .1), hasLength(8), reason: 'un contour fermé ne se réduit pas à un point');
  });

  testWidgets('le fond de carte sert plusieurs images', (t) async {
    final st = await start(t, const Size(1280, 800));
    st.show(ViewKind.map);
    await t.pumpAndSettle();
    final map = WorldMap.instance!, back = map.backdrop;
    final view = t.state<SceneViewState>(find.byType(SceneView));
    final before = back.drawn;
    expect(before, greaterThan(0));

    await t.drag(find.byType(SceneView), const Offset(60, 40));
    await t.pump();
    expect(back.drawn, before, reason: 'un petit déplacement garde la même image');
    await t.drag(find.byType(SceneView), const Offset(-500, 0));
    await t.pump();
    expect(back.drawn, greaterThan(before), reason: 'la zone découverte est dessinée');

    // Un zoom étire l'image, puis la refait une fois à l'arrêt.
    final n = back.drawn;
    view.zoomBy(1.2);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 200));
    await t.pump();
    expect(back.drawn, inInclusiveRange(n + 1, n + 2));
    await t.pump(const Duration(seconds: 1));
    expect(back.drawn, lessThanOrEqualTo(n + 2), reason: 'au repos, plus rien ne se refait');

    // Le fichier compte 60 000 points : de près, on n'en trace qu'une partie.
    for (final (sx, most) in [(5.0, 45000), (30.0, 40000), (80.0, 25000), (300.0, 9000), (900.0, 6000)]) {
      final w = 1800 / sx, h = 1100 / sx;
      map.land.around(Rect.fromCenter(center: view.cam.center, width: w, height: h), sx);
      debugPrint('contours à $sx : ${map.land.points} points');
      expect(map.land.points, inInclusiveRange(1, most));
    }
  });

  testWidgets('une image exportée est tracée sans passer par le fond gardé', (t) async {
    final st = await start(t, const Size(1280, 800));
    final scene = MapScene(st);
    final n = WorldMap.instance!.backdrop.drawn;
    const s = Size(1600, 1131);
    scene.paint(Canvas(ui.PictureRecorder()), s, scene.fit(s), Moment(st, export: true));
    expect(WorldMap.instance!.backdrop.drawn, n);
  });
}
