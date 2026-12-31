import 'dart:io';

import 'package:filiation/i18n.dart';
import 'package:filiation/share/sync.dart';
import 'package:filiation/ui/share_view.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/ui/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'screens_test.dart' as screens;

/// La fenêtre « Plusieurs appareils », du premier partage au choix entre deux versions.
void main() {
  testWidgets('partager, recevoir, départager', (t) async {
    final tmp = Directory.systemTemp.createTempSync('partage');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final cloud = Directory(p.join(tmp.path, 'OneDrive'))..createSync();
    AppState computer(String n) => AppState(Prefs(File(p.join((Directory(p.join(tmp.path, n))..createSync()).path, 'reglages.json'))))..share.support = Directory(p.join(tmp.path, n));
    final st = await screens.start(t, const Size(1280, 900), open: false);
    st.share.support = Directory(p.join(tmp.path, 'a'))..createSync();
    BuildContext at() => t.element(find.byType(Workspace));
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pump();
      await t.tap(f);
      await screens.settle(t);
      await screens.settle(t);
    }

    final file = File(p.join(tmp.path, 'a', 'Roy.ged'))..writeAsBytesSync(File('assets/exemple.ged').readAsBytesSync());
    await t.runAsync(() => st.open(file.path));
    await screens.settle(t);

    // Sans service installé : les étapes d'installation.
    showShare(at(), st, clouds: const []);
    await screens.settle(t);
    for (final c in Cloud.values) {
      await tap(find.text(c.label));
      await screens.shoot(t, 'appareils-${c.name}');
    }
    await tap(find.text('Fermer'));

    showShare(at(), st, clouds: [(Cloud.onedrive, cloud)]);
    await screens.settle(t);
    await t.enterText(find.widgetWithText(TextField, 'Nom de cet appareil'), 'PC du salon');
    await screens.shoot(t, 'appareils-pret');
    await tap(find.textContaining('Partager « Roy »'));
    for (var i = 0; i < 12 && !st.share.on; i++) {
      await screens.settle(t);
    }
    await screens.settle(t);
    expect(st.share.on, isTrue);
    await screens.shoot(t, 'appareils-partage');

    // L'échange de cette fenêtre avance avec l'horloge simulée.
    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 15 && !ok(); i++) {
        st.share.sync();
        await screens.settle(t);
      }
      expect(ok(), isTrue);
    }

    final b = computer('b');
    isFrench = true;
    await t.runAsync(() async {
      final s = (await sharedTrees([(Cloud.onedrive, cloud)])).single.$2;
      await b.share.join(s, Directory(p.join(tmp.path, 'b')), 'Portable');
      b.edit('Naissance', (e) => e.rec('I1').child('BIRT')!.setText('DATE', '4 APR 1986'));
      await b.share.sync();
    });
    st.edit('Naissance', (e) => e.rec('I1').child('BIRT')!.setText('DATE', '3 APR 1986'));
    await until(() => st.share.state == ShareState.waiting);
    // La fenêtre est ouverte : rien ne bouge dessous.
    expect(st.share.state, ShareState.waiting);
    await tap(find.text('Fermer'));
    await until(() => st.share.disputes.length == 1);
    await screens.shoot(t, 'appareils-bandeau');

    await tap(find.text('Choisir'));
    await screens.shoot(t, 'appareils-choix');
    await tap(find.text('Garder celle-ci').first);
    await tap(find.text('Fermer'));
    await until(() => st.share.disputes.isEmpty);
    await until(() => st.status == SaveStatus.saved);
    await t.runAsync(() => b.share.sync());
    expect(b.share.disputes, isEmpty);
    expect(st.tree.persons['I1']!.events.where((e) => e.tag == 'BIRT').length, 1);
    expect(b.tree.persons['I1']!.events.single.date?.gedcom ?? b.tree.persons['I1']!.events.where((e) => e.tag == 'BIRT').single.date!.gedcom, isNotEmpty);
    await t.runAsync(() => b.share.stop());
    st.share.stop();
    await screens.settle(t);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('accueil, petite fenêtre et anglais', (t) async {
    final st = await screens.start(t, const Size(720, 560), open: false);
    showShare(t.element(find.text('Filiation')), st, clouds: const []);
    await screens.settle(t);
    await screens.shoot(t, 'appareils-accueil');
    isFrench = false;
    st.touch();
    await screens.settle(t);
    await screens.shoot(t, 'appareils-en');
  });
}
