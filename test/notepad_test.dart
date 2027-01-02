import 'dart:io';

import 'package:filiation/i18n.dart';
import 'package:filiation/ui/notepad.dart';
import 'package:filiation/ui/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' as screens;

void main() {
  late Directory dir;
  setUp(() {
    isFrench = true;
    dir = Directory.systemTemp.createTempSync('filiation');
  });
  tearDown(() => dir.deleteSync(recursive: true));
  String ged(String n) => '${dir.path}/$n.ged';

  testWidgets('chaque arbre garde ses notes', (t) async {
    final pad = Notepad()..follow(ged('a'));
    expect(pad.file!.path, endsWith('a - bloc-notes.txt'));
    expect(pad.file!.existsSync(), isFalse, reason: 'rien n’est créé sans note');
    pad.text.text = 'Voir 3 E 12';
    pad.follow(ged('b'));
    expect(pad.text.text, isEmpty);
    expect(Notepad.fileFor(ged('b')).existsSync(), isFalse);
    pad.follow(ged('a'));
    expect(pad.text.text, 'Voir 3 E 12');
    pad.text.text = 'Voir 3 E 13';
    await t.pump(const Duration(seconds: 1));
    expect(pad.file!.readAsStringSync(), 'Voir 3 E 13', reason: 'enregistré sans rien faire');
    pad.copyTo(ged('c'));
    expect(Notepad.fileFor(ged('c')).readAsStringSync(), 'Voir 3 E 13');
    pad.dispose();
  });

  testWidgets('un texte écrit ailleurs n’est jamais perdu', (t) async {
    final pad = Notepad()..follow(ged('a'));
    pad.text.text = 'ici';
    pad.save();
    pad.file!.writeAsStringSync('ailleurs');
    pad.refresh();
    expect(pad.text.text, 'ailleurs');
    pad.file!.writeAsStringSync('là-bas');
    pad.text.text = 'ici encore';
    pad.save();
    expect(pad.file!.readAsStringSync(), allOf(contains('ici encore'), contains('là-bas')));
    pad.dispose();
  });

  testWidgets('un dossier qui refuse l’écriture se voit', (t) async {
    final pad = Notepad()..follow('${dir.path}/absent/a.ged');
    pad.text.text = 'perdu ?';
    pad.save();
    expect(pad.failed, isTrue);
    expect(pad.text.text, 'perdu ?');
    Directory('${dir.path}/absent').createSync();
    pad.save();
    expect(pad.failed, isFalse);
    pad.dispose();
  });

  testWidgets('un clic ouvre le bloc-notes dans chaque vue, Échap le ferme', (t) async {
    final st = await screens.start(t, const Size(1280, 800));
    for (final v in ViewKind.values) {
      st.show(v);
      await screens.settle(t);
      expect(find.byTooltip('Bloc-notes'), findsOneWidget, reason: '$v');
      await t.tap(find.byTooltip('Bloc-notes'));
      await screens.settle(t);
      expect(find.byType(NotepadPanel), findsOneWidget, reason: '$v');
      await screens.shoot(t, 'notes-${v.name}');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await screens.settle(t);
      expect(find.byType(NotepadPanel), findsNothing, reason: '$v');
    }
    // Écrire ne déclenche aucun raccourci de l'arbre.
    final was = st.view;
    await t.tap(find.byTooltip('Bloc-notes'));
    await screens.settle(t);
    await t.enterText(find.descendant(of: find.byType(NotepadPanel), matching: find.byType(EditableText)), 'c h 1');
    await screens.settle(t);
    expect(st.view, was);
    expect(st.notepad.text.text, 'c h 1');
  });
}
