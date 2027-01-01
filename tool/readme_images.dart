// Refait les images du README avec la famille inventée de l'exemple :
//   flutter test tool/readme_images.dart
// puis, dans docs/images, chaque PNG devient un JPEG :
//   sips -s format jpeg -s formatOptions 85 thread.png --out thread.jpg
// Les trois theme-*.jpg sont réduits avec --resampleWidth 1100 ; theme-lin.jpg
// est aussi images/roue.jpg sur le site (branche gh-pages).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:filiation/model/search.dart';
import 'package:filiation/ui/look.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/screens_test.dart' as screens;

void main() {
  testWidgets('images du README', (t) async {
    final st = await screens.start(t, const Size(1280, 800));
    st.setLanguage(false);
    st.setLook(defaultLook);
    Future<void> shoot(String name) async {
      await screens.settle(t);
      await t.runAsync(() async {
        final img = await (t.renderObject(find.byKey(const Key('shot'))) as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
        final b = await img.toByteData(format: ui.ImageByteFormat.png);
        File('docs/images/$name.png').writeAsBytesSync(b!.buffer.asUint8List());
      });
    }

    final someone = st.root.father!.father!.father!;
    st.show(ViewKind.thread);
    st.select(someone);
    await shoot('thread');
    st.show(ViewKind.up);
    await shoot('ancestors');
    st.select(null);
    st.show(ViewKind.checks);
    await shoot('checks');
    st.show(ViewKind.frame);
    await shoot('frame');
    st.show(ViewKind.map);
    st.filter = PeopleFilter()..job = 'pêcheur';
    st.applyFilter();
    await shoot('map');
    st.clearFilter();
    st.show(ViewKind.trip);
    await screens.settle(t);
    t.state<WorkspaceState>(find.byType(Workspace)).trip.setYear(1875);
    await shoot('times');
    st.show(ViewKind.wheel);
    for (final id in ['lin', 'nuit', 'bordeaux']) {
      st.setLook(builtInLooks.firstWhere((l) => l.id == id));
      await shoot('theme-$id');
    }
  });
}
