import 'dart:io';

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/share/ledger.dart';
import 'package:filiation/share/sync.dart';
import 'package:filiation/ui/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

late Directory tmp, cloud;

/// Un ordinateur : ses réglages, ses données, et le dossier commun.
AppState computer(String n) {
  final d = Directory(p.join(tmp.path, n))..createSync(recursive: true);
  return AppState(Prefs(File(p.join(d.path, 'reglages.json'))))..share.support = d;
}

String state(FamilyTree t) => ([for (final r in t.roots) if (r.xref != null) '${r.xref} ${([for (final c in r.children) flat(c)]..sort()).join()}']..sort()).join('\n');
FamilyTree onDisk(AppState s) => FamilyTree(parseGedcom(decodeGedcom(File(s.path!).readAsBytesSync())));

Future<(AppState, AppState)> pair() async {
  final a = computer('a'), b = computer('b');
  final f = File(p.join(tmp.path, 'a', 'Roy.ged'))..writeAsBytesSync(File('assets/exemple.ged').readAsBytesSync());
  await a.open(f.path);
  await a.share.create(cloud, 'PC');
  final s = await SharedPlace.read(Directory(p.join(cloud.path, 'Roy')));
  await b.share.join(s!, Directory(p.join(tmp.path, 'b')), 'Mac');
  return (a, b);
}

Future<void> meet(List<AppState> l) async {
  for (var i = 0; i < 2; i++) {
    for (final s in l) {
      await s.share.sync();
    }
  }
  for (final s in l) {
    await s.flush();
  }
}

void note(AppState s, String id, String text) => s.edit('Note', (e) => e.rec(id).add('NOTE', text));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    isFrench = true;
    tmp = Directory.systemTemp.createTempSync('partage');
    cloud = Directory(p.join(tmp.path, 'nuage'))..createSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('modifier en même temps, puis annuler ici sans défaire là-bas', () async {
    final (a, b) = await pair();
    expect(state(b.tree), state(a.tree));
    note(a, 'I1', 'du PC');
    note(b, 'I2', 'du Mac');
    await meet([a, b]);
    expect(state(a.tree), state(b.tree));
    expect(state(onDisk(a)), state(a.tree));
    expect(state(onDisk(b)), state(b.tree));
    expect(a.tree.persons['I2']!.note, contains('du Mac'));
    expect(a.share.peers.map((x) => x.name), contains('Mac'));
    a.undo();
    await meet([a, b]);
    expect(b.tree.persons['I1']!.note ?? '', isNot(contains('du PC')));
    expect(b.tree.persons['I2']!.note, contains('du Mac'));
    a.dispose();
    b.dispose();
  });

  test('hors ligne, puis fermé et rouvert : rien ne se perd', () async {
    final (a, b) = await pair();
    final away = cloud.renameSync(p.join(tmp.path, 'parti'));
    note(a, 'I1', 'sans réseau');
    await a.share.sync();
    expect(a.share.state, ShareState.away);
    final file = a.path!;
    await a.close();
    a.dispose();
    away.renameSync(cloud.path);
    note(b, 'I2', 'pendant ce temps');
    await b.share.sync();
    final again = computer('a');
    await again.open(file);
    await meet([again, b]);
    expect(state(again.tree), state(b.tree));
    expect(b.tree.persons['I1']!.note, contains('sans réseau'));
    expect(again.tree.persons['I2']!.note, contains('pendant ce temps'));
    again.dispose();
    b.dispose();
  });

  test('une saisie en cours retient ce qui arrive', () async {
    final (a, b) = await pair();
    var busy = true;
    a.share.held = () => busy;
    note(b, 'I2', 'attends');
    await b.share.sync();
    await a.share.sync();
    expect(a.share.state, ShareState.waiting);
    expect(a.tree.persons['I2']!.note ?? '', isNot(contains('attends')));
    busy = false;
    await a.share.sync();
    expect(a.tree.persons['I2']!.note, contains('attends'));
    a.dispose();
    b.dispose();
  });

  test('les images suivent, sans jamais s’effacer', () async {
    final (a, b) = await pair();
    final dir = Directory(p.join(p.dirname(a.path!), AppState.mediaFolder(a.path!)))..createSync();
    File(p.join(dir.path, 'acte.jpg')).writeAsBytesSync([1, 2, 3]);
    note(a, 'I1', 'image');
    await meet([a, b]);
    note(b, 'I1', 'reçue');
    await meet([a, b]);
    final there = File(p.join(p.dirname(b.path!), AppState.mediaFolder(b.path!), 'acte.jpg'));
    expect(there.readAsBytesSync(), [1, 2, 3]);
    a.dispose();
    b.dispose();
  });

  test('deux ordinateurs clonés se séparent sans perte', () async {
    final (a, b) = await pair();
    note(a, 'I1', 'avant la copie');
    await meet([a, b]);
    final file = a.path!;
    await a.close();
    a.dispose();
    // Copie complète du disque : même identité des deux côtés.
    Process.runSync('cp', ['-R', p.join(tmp.path, 'a'), p.join(tmp.path, 'c')]);
    final prefs = File(p.join(tmp.path, 'c', 'reglages.json'));
    prefs.writeAsStringSync(prefs.readAsStringSync().replaceAll('${tmp.path}/a/', '${tmp.path}/c/'));
    final one = computer('a'), two = computer('c');
    await one.open(file);
    await two.open(p.join(tmp.path, 'c', 'Roy.ged'));
    note(one, 'I1', 'premier');
    note(one, 'I1', 'premier encore');
    await one.share.sync();
    note(two, 'I2', 'second');
    await two.share.sync();
    await meet([one, two, b]);
    expect(two.share.device, isNot(one.share.device));
    expect(state(one.tree), state(b.tree));
    expect(state(two.tree), state(b.tree));
    for (final t in ['premier', 'premier encore']) {
      expect(b.tree.persons['I1']!.note, contains(t));
    }
    expect(b.tree.persons['I2']!.note, contains('second'));
    one.dispose();
    two.dispose();
    b.dispose();
  });

  test('un journal annoncé avant son contenu est relu', () async {
    final (a, b) = await pair();
    note(a, 'I1', 'arrive tard');
    await a.share.sync();
    final log = File(p.join(cloud.path, 'Roy', 'journal', '${a.share.device}.jsonl')), whole = log.readAsBytesSync(), at = log.lastModifiedSync();
    // OneDrive montre déjà la bonne taille et la bonne date.
    log.writeAsBytesSync(List.filled(whole.length, 0));
    log.setLastModifiedSync(at);
    await b.share.sync();
    expect(b.tree.persons['I1']!.note ?? '', isNot(contains('arrive tard')));
    log.writeAsBytesSync(whole);
    log.setLastModifiedSync(at);
    await b.share.sync();
    expect(b.tree.persons['I1']!.note, contains('arrive tard'));
    a.dispose();
    b.dispose();
  });

  test('la version de départ du dossier mène à la copie d’ici', () async {
    final (a, b) = await pair();
    final s = await SharedPlace.read(Directory(p.join(cloud.path, 'Roy')));
    expect(a.share.copyOf(s!.id), a.path);
    expect(b.share.copyOf(s.id), b.path);
    expect(computer('neuf').share.copyOf(s.id), isNull);
    a.dispose();
    b.dispose();
  });

  test('arrêter le partage garde l’arbre', () async {
    final (a, b) = await pair();
    await b.share.leave();
    note(a, 'I1', 'plus suivi');
    await meet([a, b]);
    expect(b.share.on, isFalse);
    expect(b.tree.persons['I1']!.note ?? '', isNot(contains('plus suivi')));
    expect(b.tree.persons.length, a.tree.persons.length);
    a.dispose();
    b.dispose();
  });

  test('dossiers des services', () {
    for (final d in ['Library/Mobile Documents/com~apple~CloudDocs', 'Library/CloudStorage/OneDrive-Personal', 'Library/CloudStorage/GoogleDrive-x/Mon Drive', 'Dropbox']) {
      Directory(p.join(tmp.path, d)).createSync(recursive: true);
    }
    expect(cloudFolders(env: {'HOME': tmp.path}, system: 'macos').map((c) => c.$1).toSet(), {Cloud.icloud, Cloud.onedrive, Cloud.google, Cloud.dropbox});
    expect(cloudFolders(env: {'HOME': p.join(tmp.path, 'vide')}, system: 'macos'), isEmpty);
  });
}
