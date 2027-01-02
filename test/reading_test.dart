import 'dart:io';

import 'package:filiation/ui/customize.dart';
import 'package:filiation/ui/reading.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/theme.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' as screens;

void main() {
  tearDown(() => drawingScale = 1);

  test('les deux réglages s’ajoutent sans dépasser 200 %', () {
    double at(double system, double own) => ownScaler(TextScaler.linear(system), own).scale(10) / 10;
    expect(at(1, 1), 1);
    expect(at(1, 1.5), 1.5);
    expect(at(1.5, 1.75), 2);
    expect(at(2.25, 1.5), 2.25, reason: 'l’ordinateur demande déjà plus');
    expect(at(1, .9), closeTo(.9, 1e-9));
  });

  testWidgets('au clavier et dans la fenêtre', (t) async {
    final st = await screens.start(t, const Size(1280, 800));
    final held = Platform.isMacOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
    Future<void> cmd(LogicalKeyboardKey k) async {
      await t.sendKeyDownEvent(held);
      await t.sendKeyEvent(k);
      await t.sendKeyUpEvent(held);
      await screens.settle(t);
    }

    double shown() => textGrowth(t.element(find.byType(Workspace)));
    expect(shown(), 1);
    await cmd(LogicalKeyboardKey.equal);
    expect(shown(), closeTo(1.15, .01));
    expect(drawingScale, 1.15, reason: 'les dessins suivent');
    await cmd(LogicalKeyboardKey.minus);
    await cmd(LogicalKeyboardKey.minus);
    expect(st.textSize, .9);
    await cmd(LogicalKeyboardKey.digit0);
    expect(st.textSize, 1);
    showCustomize(t.element(find.byType(Workspace)), st, Custom.text);
    await screens.settle(t);
    await t.tap(find.text('200 %').last);
    await screens.settle(t);
    expect((st.textSize, drawingScale), (1.0, 2.0));
    await screens.shoot(t, 'taille');
    await t.tap(find.text('Comme le texte'));
    await screens.settle(t);
    expect(drawingScale, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  for (final k in [1.5, 2.0]) {
    testWidgets('dessins avec des noms à ${(k * 100).round()} %', (t) async {
      final st = await screens.start(t, const Size(1280, 800));
      st.setNameSize(k);
      for (final v in ViewKind.values) {
        st.show(v);
        await screens.settle(t);
        await screens.shoot(t, 'noms-${(k * 100).round()}-${v.name}');
      }
    });
  }
}
