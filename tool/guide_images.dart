// Refait les images des guides, en français et en anglais, avec la famille
// inventée de l'exemple :
//   flutter test tool/guide_images.dart && tool/guide_images.sh
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:filiation/model/deed.dart';
import 'package:filiation/model/register.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/share/sync.dart';
import 'package:filiation/ui/arrangement.dart';
import 'package:filiation/ui/customize.dart';
import 'package:filiation/ui/assistant_view.dart';
import 'package:filiation/ui/backups_view.dart';
import 'package:filiation/ui/deed_view.dart';
import 'package:filiation/ui/film_dialog.dart';
import 'package:filiation/ui/forms.dart';
import 'package:filiation/ui/home.dart';
import 'package:filiation/ui/import_view.dart';
import 'package:filiation/ui/keyboard_entry.dart';
import 'package:filiation/ui/look.dart';
import 'package:filiation/ui/proof_view.dart';
import 'package:filiation/ui/line_view.dart';
import 'package:filiation/ui/share_view.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/theme.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/screens_test.dart' as screens;

void main() {
  for (final fr in [true, false]) {
    String say(String a, String b) => fr ? a : b;
    Future<void> shoot(WidgetTester t, String name) async {
      await screens.settle(t);
      await t.runAsync(() async {
        final img = await (t.renderObject(find.byKey(const Key('shot'))) as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
        final b = await img.toByteData(format: ui.ImageByteFormat.png);
        File('docs/guide/${say('fr', 'en')}/images/$name.png').writeAsBytesSync(b!.buffer.asUint8List());
      });
    }

    Future<(AppState, BuildContext)> start(WidgetTester t, {bool open = true}) async {
      final st = await screens.start(t, const Size(1200, 780), open: open);
      st.setLanguage(fr);
      st.setLook(defaultLook);
      await screens.settle(t);
      return (st, t.element(find.byType(open ? Workspace : Home)));
    }

    Future<void> tap(WidgetTester t, Finder f) async {
      await t.ensureVisible(f.first);
      await t.tap(f.first);
      await screens.settle(t);
    }

    group(say('fr', 'en'), () {
      testWidgets('confort', (t) async {
        final (st, c) = await start(t);
        unawaited(showCustomize(c, st, Custom.text));
        await shoot(t, 'text-size');
        Navigator.pop(c);
        unawaited(enterFamily(c, st, st.root));
        await shoot(t, 'keyboard');
        drawingScale = 1;
      });

      testWidgets('dispositions', (t) async {
        final (st, _) = await start(t);
        st.setArrangement(Arrangement.onglets);
        st.show(ViewKind.wheel);
        st.openPerson(st.root.father!.father!);
        await shoot(t, 'tabs');
        st.setArrangement(Arrangement.volets);
        st.select(st.root.father!);
        await shoot(t, 'panes');
      });

      testWidgets('accueil', (t) async {
        final (st, c) = await start(t, open: false);
        await shoot(t, 'start');
        unawaited(showImport(c, st));
        await shoot(t, 'import');
      });
      testWidgets('fiche, parent, acte', (t) async {
        final (st, c) = await start(t);
        final p = st.root.father!.father!;
        st.select(p);
        await shoot(t, 'card');
        unawaited(addRelative(c, st, p, Relative.child));
        await shoot(t, 'add');
        Navigator.of(c, rootNavigator: true).pop();
        await screens.settle(t);
        final d = Deed(DeedKind.birth)..date = '${p.birthYear}';
        for (final (k, q) in [(Who.main, p), (Who.father, p.father!), (Who.mother, p.mother!)]) {
          d[k]
            ..given = q.given
            ..surname = q.surname;
        }
        unawaited(showDialog<void>(context: c, builder: (_) => DeedView(st, d, bar: ScaffoldMessenger.of(c))));
        await shoot(t, 'record');
      });
      testWidgets('époques', (t) async {
        final (st, c) = await start(t);
        st.show(ViewKind.trip);
        await screens.settle(t);
        t.state<WorkspaceState>(find.byType(Workspace)).trip.setYear(1875);
        await shoot(t, 'times');
        await tap(t, find.text(say('Croisements', 'Crossings')));
        await shoot(t, 'crossings');
        unawaited(showDialog<void>(context: c, builder: (_) => Dialog(child: FilmView(st, span: 20))));
        await shoot(t, 'video');
      });
      testWidgets('lignées', (t) async {
        final (st, c) = await start(t);
        st.show(ViewKind.wheel);
        await shoot(t, 'lines');
        unawaited(showLine(c, st, st.root.father!.father!.father!));
        await shoot(t, 'line');
      });
      testWidgets('preuves', (t) async {
        final (st, c) = await start(t);
        final child = st.root.father!, a = child.father!, b = child.mother!;
        st.edit('acte', (e) {
          final s = e.create('SOUR');
          e.rec(s).add('TITL', say('Registre des naissances', 'Birth register'));
          final n = (e.rec(child.id).child('BIRT') ?? e.rec(child.id).add('BIRT')).add('SOUR', '@$s@')
            ..add('PAGE', say('vue 48', 'image 48'))
            ..add('QUAY', '3');
          writeQuote(n, 'Ce jour est né ${child.given}, de ${a.name} et de ${b.name} son épouse');
        });
        final kid = st.tree.persons[child.id]!;
        unawaited(showProofs(c, st, [(kid, kid.father!)]));
        await shoot(t, 'proof');
        await tap(t, find.text(say('Il le prouve', 'It proves it')));
        Navigator.of(c, rootNavigator: true).pop();
        st.openJournal(JournalPart.strengthen);
        await shoot(t, 'strengthen');
        unawaited(showChain(c, st, st.kinship.rootAncestors.entries.firstWhere((e) => e.value == 3).key));
        await shoot(t, 'chain');
      });
      testWidgets('registre', (t) async {
        final (st, _) = await start(t);
        final m = Registers.of(st.tree).missing.firstWhere((m) => m.sought == Sought.birth && m.places.isNotEmpty && m.owner is Person && !(m.owner as Person).maybeLiving);
        final y = m.from.floor();
        st.edit('registre', (e) {
          final s = e.create('SOUR');
          e.rec(s).add('TITL', say('Naissances de ${m.places.first.$1.split(',').first}', 'Births, ${m.places.first.$1.split(',').first}'));
          writeRegister(e, s, places: [m.places.first.$1], acts: {}, from: y - 4, to: y + 6, images: 120);
          for (final (i, k) in [(1, -4), (40, 0), (80, 3), (118, 6)]) {
            setMark(e, s, i, '${y + k}');
          }
          addReading(e, s, 1, 22);
          setFlaw(e, s, 51, false);
        });
        st.openJournal(JournalPart.registers);
        await shoot(t, 'registers');
        await tap(t, find.text(Registers.of(st.tree).all.single.title));
        await shoot(t, 'register');
      });
      testWidgets('appareils', (t) async {
        final tmp = Directory.systemTemp.createTempSync('guide');
        addTearDown(() => tmp.deleteSync(recursive: true));
        final (st, _) = await start(t, open: false);
        final f = File('${tmp.path}/${say('Notre arbre', 'Our tree')}.ged')..writeAsBytesSync(File('assets/exemple.ged').readAsBytesSync());
        await t.runAsync(() => st.open(f.path));
        st.share.support = Directory('${tmp.path}/a')..createSync();
        await screens.settle(t);
        final c = t.element(find.byType(Workspace));
        unawaited(showShare(c, st, clouds: [(Cloud.onedrive, Directory('${tmp.path}/OneDrive')..createSync())]));
        await screens.settle(t);
        await t.enterText(find.byType(TextField).last, say('PC du salon', 'Living room PC'));
        await shoot(t, 'devices');
        Navigator.of(c, rootNavigator: true).pop();
        await screens.settle(t);
        await t.runAsync(() async {
          st.edit('ajout', (e) => e.person(given: 'Zoé', surname: 'Roy'));
          await Future<void>.delayed(const Duration(seconds: 2));
          unawaited(showBackups(c, st));
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await screens.settle(t);
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 900)));
        await shoot(t, 'backups');
      });
      testWidgets('assistant', (t) async {
        final (st, c) = await start(t);
        final p = st.tree.persons.values.firstWhere((p) => p.isDead && p.birthDate?.exact == false && p.birthPlace != null);
        unawaited(showAssistant(c, st));
        await shoot(t, 'assistant');
        Navigator.of(c, rootNavigator: true).pop();
        st.assistant.propose('fact', p.id, {
          'tag': 'BIRT', 'date': '12 March ${p.birthYear}', 'place': p.birthPlace, //
          'source': {'title': say('État civil', 'Civil registration'), 'page': say('vue 12', 'image 12'), 'reliability': 3}
        }, say('L’acte porte le jour exact et les deux parents déjà saisis.', 'The record gives the exact day and both parents already entered.'), 'Claude');
        await screens.settle(t);
        await tap(t, find.text(say('Relire', 'Review')));
        await shoot(t, 'proposal');
        await t.pumpWidget(const SizedBox());
      });
    });
  }
}
