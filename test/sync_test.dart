import 'dart:io';

import 'package:filiation/gedcom/format.dart';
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
List<GedNode> example() => parseGedcom(File('assets/exemple.ged').readAsStringSync());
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

  // macOS note sur un fichier la date où on l'a ouvert, et `File.copy` l'emporte :
  // le Finder rangeait alors chaque image de l'arbre dans ses « Récents ».
  test('une image copiée n’entre pas dans les « Récents » du Finder', () async {
    const mark = 'com.apple.lastuseddate#PS';
    List<String> marks(File f) => (Process.runSync('xattr', [f.path]).stdout as String).split('\n');
    final (a, b) = await pair();
    final from = File(p.join(tmp.path, 'acte.jpg'))..writeAsBytesSync([1, 2, 3]);
    final at = DateTime(2020, 5, 17, 10);
    from.setLastModifiedSync(at);
    Process.runSync('xattr', ['-wx', mark, '00e1f505000000000000000000000000', from.path]);
    expect(marks(from), contains(mark));
    await a.copyMedia([from.path]);
    note(a, 'I1', 'image');
    await meet([a, b]);
    note(b, 'I1', 'reçue');
    await meet([a, b]);
    final copies = [
      for (final d in [p.join(p.dirname(a.path!), AppState.mediaFolder(a.path!)), p.join(cloud.path, 'Roy', 'médias'), p.join(p.dirname(b.path!), AppState.mediaFolder(b.path!))]) ...Directory(d).listSync().whereType<File>()
    ];
    expect(copies, hasLength(3));
    for (final f in copies) {
      expect(f.readAsBytesSync(), [1, 2, 3]);
      expect(marks(f), isNot(contains(mark)), reason: f.path);
      expect(f.lastModifiedSync(), at, reason: 'la photo garde sa date');
    }
    a.dispose();
    b.dispose();
  }, skip: !Platform.isMacOS);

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

  // ------------------------------------------------ versions mélangées, dossiers abîmés

  String journal(String device) => p.join(cloud.path, 'Roy', 'journal', '$device.jsonl');
  Map<String, dynamic> settings(AppState s) => ((s.prefs.data['partages'] as Map)[s.path] as Map).cast<String, dynamic>();

  /// Réécrit un journal comme le ferait une version d'avant la 1.0.
  void aged(File f) => f.writeAsStringSync(f.readAsStringSync().replaceAll(RegExp(r',"regles":\d+'), ''));

  test('un arbre réuni par la 0.10 ne défait pas le travail des autres', () async {
    final (a, b) = await pair();
    a.edit('preuve', (e) => e.rec('I1').child('FAMC')!.add('_PROOF', '@S1@').add('_PARE', '@I2@'));
    await meet([a, b]);
    a.edit('écartée', (e) => e.rec('I1').child('FAMC')!.child('_PROOF')!.add('_ASIDE', 'homonyme'));
    b.edit('écartée', (e) => e.rec('I1').child('FAMC')!.child('_PROOF')!.add('_ASIDE', 'autre acte'));
    await meet([a, b]);
    final good = state(a.tree), sent = {for (final x in b.share.peers) x.device: x.count};
    expect(a.share.disputes, hasLength(1));
    expect(state(b.tree), good);
    // Le même appareil, resté en 0.10 : autres règles, et aucun réglage « regles ».
    final file = b.path!, device = b.share.device, origin = parseGedcom(File(p.join(cloud.path, 'Roy', 'origine.ged')).readAsStringSync());
    await b.close();
    final logs = [for (final f in Directory(p.join(cloud.path, 'Roy', 'journal')).listSync().whereType<File>()) ...readLog(p.basenameWithoutExtension(f.path), f.readAsStringSync())];
    final old = replay(origin, logs, rules: 1).roots;
    expect(state(FamilyTree(old)), isNot(good));
    File(file).writeAsStringSync(writeGedcom(old));
    final all = (b.prefs.data['partages'] as Map).cast<String, dynamic>();
    b.prefs.set('partages', {...all, file: {...(all[file] as Map)}..remove('regles')});
    b.dispose();
    // Mis à jour, il rejoint les autres sans rien leur imposer.
    final again = computer('b');
    await again.open(file);
    await meet([again, a]);
    expect(state(again.tree), good);
    expect(state(a.tree), good);
    expect(state(onDisk(again)), good);
    expect(again.share.disputes, hasLength(1), reason: 'la contradiction est enfin signalée');
    expect({for (final x in again.share.peers) x.device: x.count}, sent, reason: 'aucune modification inventée par $device');
    expect(settings(again)['regles'], mergeRules);
    // Une vraie modification faite juste avant la mise à jour part quand même.
    note(again, 'I3', 'après');
    await meet([again, a]);
    expect(a.tree.persons['I3']!.note, contains('après'));
    a.dispose();
    again.dispose();
  });

  test('une modification faite en 0.10 sans réseau survit à la mise à jour', () async {
    final (a, b) = await pair();
    a.edit('preuve', (e) => e.rec('I1').child('FAMC')!.add('_PROOF', '@S1@').add('_PARE', '@I2@'));
    await meet([a, b]);
    a.edit('x', (e) => e.rec('I1').child('FAMC')!.child('_PROOF')!.add('_ASIDE', 'un'));
    b.edit('x', (e) => e.rec('I1').child('FAMC')!.child('_PROOF')!.add('_ASIDE', 'deux'));
    await meet([a, b]);
    final file = b.path!, origin = parseGedcom(File(p.join(cloud.path, 'Roy', 'origine.ged')).readAsStringSync());
    await b.close();
    final logs = [for (final f in Directory(p.join(cloud.path, 'Roy', 'journal')).listSync().whereType<File>()) ...readLog(p.basenameWithoutExtension(f.path), f.readAsStringSync())];
    File(file).writeAsStringSync(writeGedcom(FamilyTree(replay(origin, logs, rules: 1).roots).edit((e) => e.rec('I2').add('NOTE', 'dans le train')).roots));
    final all = (b.prefs.data['partages'] as Map).cast<String, dynamic>();
    b.prefs.set('partages', {...all, file: {...(all[file] as Map)}..remove('regles')});
    b.dispose();
    final again = computer('b');
    await again.open(file);
    await meet([again, a]);
    expect(a.tree.persons['I2']!.note, contains('dans le train'));
    expect(state(again.tree), state(a.tree));
    expect(a.share.disputes, hasLength(1));
    a.dispose();
    again.dispose();
  });

  test('un appareil resté à une ancienne version est signalé', () async {
    final (a, b) = await pair();
    note(b, 'I1', 'mot');
    await b.share.sync();
    final device = b.share.device;
    aged(File(journal(device)));
    await a.share.sync();
    expect(a.share.peers.singleWhere((x) => x.device == device).old, isTrue);
    expect(a.tree.persons['I1']!.note, contains('mot'));
    a.dispose();
    b.dispose();
  });

  test('un journal écrit avec des règles plus récentes attend la mise à jour', () async {
    final (a, b) = await pair();
    note(b, 'I1', 'du futur');
    await b.share.sync();
    final f = File(journal(b.share.device));
    f.writeAsStringSync(f.readAsStringSync().replaceAll('"regles":$mergeRules', '"regles":${mergeRules + 1}'));
    final before = state(a.tree);
    await a.share.sync();
    expect(a.share.state, ShareState.away);
    expect(a.share.problem, newerText);
    expect(state(a.tree), before);
    a.dispose();
    b.dispose();
  });

  test('doublons créés par OneDrive, dossier incomplet : rien ne se perd', () async {
    final (a, b) = await pair();
    note(a, 'I1', 'un');
    note(b, 'I2', 'deux');
    await meet([a, b]);
    final da = a.share.device, log = File(journal(da));
    // OneDrive garde l'ancienne version sous le vrai nom et la bonne à côté.
    final full = log.readAsStringSync();
    log.copySync(journal('$da-PC-SALON'));
    log.writeAsStringSync('');
    File(p.join(cloud.path, 'Roy', 'partage-PC-SALON.json')).writeAsStringSync('{}');
    File(p.join(cloud.path, 'Roy', 'journal', 'desktop.ini')).writeAsStringSync('[x]');
    final want = state(b.tree);
    await b.share.sync();
    expect(state(b.tree), want, reason: 'un journal devenu vide ne retire rien');
    await meet([a, b]);
    expect(log.readAsStringSync(), full, reason: 'l’appareil remet son journal entier');
    // Le dossier des journaux disparaît tout entier.
    Directory(p.join(cloud.path, 'Roy', 'journal')).deleteSync(recursive: true);
    note(b, 'I3', 'trois');
    await meet([a, b]);
    expect(state(a.tree), state(b.tree));
    expect(a.tree.persons['I3']!.note, contains('trois'));
    // La carte manque : on attend, sans rien écrire d'autre.
    final card = File(p.join(cloud.path, 'Roy', 'partage.json')), kept = card.readAsStringSync();
    card.deleteSync();
    note(a, 'I4', 'quatre');
    await a.share.sync();
    expect(a.share.state, ShareState.away);
    card.writeAsStringSync(kept);
    await meet([a, b]);
    expect(b.tree.persons['I4']!.note, contains('quatre'));
    a.dispose();
    b.dispose();
  });

  test('horloges fausses : l’ordre ne dépend pas de l’heure', () {
    final o = example();
    Entry e(String d, int n, int turn, DateTime at, String text, Map<String, int> seen) => Entry(
        device: d, n: n, turn: turn, seen: seen, at: at, by: d, label: '', changes: changesBetween(o, FamilyTree(o).edit((x) => x.rec('I1').add('NOTE', text)).roots));
    String run(DateTime x, DateTime y) => state(FamilyTree(replay(o, [e('aaaa', 1, 1, x, 'un', {}), e('bbbb', 1, 2, y, 'deux', {'aaaa': 1})]).roots));
    expect(run(DateTime(1999), DateTime(2040)), run(DateTime(2040), DateTime(1999)));
  });

  test('coupure pendant l’écriture du journal : la suite reste lisible', () async {
    final (a, b) = await pair();
    note(a, 'I1', 'entier');
    await a.share.sync();
    final file = a.path!, mine = Directory(p.join(tmp.path, 'a', 'partages')).listSync(recursive: true).whereType<File>().firstWhere((f) => f.path.endsWith('${a.share.device}.jsonl'));
    await a.close();
    a.dispose();
    mine.writeAsStringSync('{"n":2,"t":5,"see', mode: FileMode.append);
    final again = computer('a');
    await again.open(file);
    expect(again.share.state, ShareState.ready);
    note(again, 'I2', 'ensuite');
    await meet([again, b]);
    expect(b.tree.persons['I2']!.note, contains('ensuite'));
    expect(state(again.tree), state(b.tree));
    again.dispose();
    b.dispose();
  });
}
