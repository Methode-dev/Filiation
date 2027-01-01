/// Aucune panne ne doit abîmer l'arbre ni perdre une modification en silence.
import 'dart:convert';
import 'dart:io' hide Link;
import 'dart:io' as io show Link;
import 'dart:math';

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/import/foreign.dart';
import 'package:filiation/model/bond.dart';
import 'package:filiation/model/line.dart';
import 'package:filiation/model/proof.dart';
import 'package:filiation/model/register.dart';
import 'package:filiation/model/research.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/model/witness.dart';
import 'package:filiation/share/ledger.dart' show flat;
import 'package:filiation/ui/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

String all(List<GedNode> r) => r.where((n) => n.tag != 'HEAD').map((n) => '${n.xref} ${flat(n)}').join('\n');
List<GedNode> example() => parseGedcom(File('assets/exemple.ged').readAsStringSync());

/// Une modification de chaque sorte, l'une après l'autre.
List<(String, void Function(AppState))> everything() {
  Link link(FamilyTree t) {
    final c = t.persons['I1']!;
    return (c, c.father!);
  }

  String src(FamilyTree t) => t.sources.keys.first;
  void ed(AppState s, void Function(TreeEdit e) f) => s.edit('x', f);
  return [
    ('personne', (s) => ed(s, (e) => e.addChild('I1', e.person(given: 'Zoé', surname: 'Œrsted d’Aÿ', sex: 'F')))),
    ('nom', (s) => ed(s, (e) => e.rename('I1', 'Jean-Noël', 'Lavergne'))),
    ('fait et calendriers', (s) => ed(s, (e) => e.rec('I1').add('EVEN', 'Soldat')..add('DATE', '@#DFRENCH R@ 3 BRUM 12')..add('PLAC', 'Cluny, 71')..add('NOTE', 'adresse a@b.fr\n\n@seul  \nfin'))),
    ('date julienne', (s) => ed(s, (e) => e.rec('I1').add('RESI').add('DATE', '@#DJULIAN@ 12 MAR 1699/00'))),
    ('date illisible', (s) => ed(s, (e) => e.rec('I1').add('RESI').add('DATE', '(vers la Saint-Jean)'))),
    ('note très longue', (s) => ed(s, (e) => e.rec('I1').add('NOTE', '${'é😀 @ ' * 3000}\n${' ' * 500}x'))),
    ('preuve', (s) => ed(s, (e) => writeProof(e, link(s.tree), source: src(s.tree), page: 'f° 12', quality: 3, role: ProofRole.contradicts, passage: 'fils de', remark: 'relu', by: 'Ana'))),
    ('contradiction écartée', (s) => ed(s, (e) => setAside(e, Proofs.of(s.tree).proofs(link(s.tree)).last, 'homonyme'))),
    ('registre', (s) => ed(s, (e) => writeRegister(e, src(s.tree), places: ['Cluny', 'Tournus'], acts: {ActType.birth, ActType.table}, from: 1790, to: 1802, images: 240, address: 'https://exemple.fr/v?a=1'))),
    ('repère', (s) => ed(s, (e) => setMark(e, src(s.tree), 12, '3 MAY 1793'))),
    ('lecture', (s) => ed(s, (e) => addReading(e, src(s.tree), 1, 40, date: '1 JAN 2027', by: 'Ana', remark: 'pâle'))),
    ('image illisible', (s) => ed(s, (e) => setFlaw(e, src(s.tree), 41, false))),
    ('acte pour plus tard', (s) => ed(s, (e) => addLater(e, src(s.tree), 42, 'un cousin'))),
    ('recherche', (s) => ed(s, (e) => writeResearch(e.rec('I1').add(researchTag), question: 'Où est-il né ?', state: ResearchState.asked, date: '2 JAN 2027', document: 'BMS', repository: 'AD 71', callNumber: '4E 12', result: 'rien'))),
    ('fiche de lignée', (s) => ed(s, (e) => openSheet(e, null, s.tree.persons['I1'])..setText('TITL', 'Les Lavergne')..setText(LineField.arms.tag, 'D’azur'))),
    ('portrait', (s) => ed(s, (e) => e.rec('I1').add('OBJE')..add('FILE', 'médias/été.jpg')..add(portraitTag, 'Y'))),
    ('témoin', (s) => ed(s, (e) {
          final n = e.rec('I1').child('BIRT')!.add('ASSO');
          writeWho(n, name: 'Paul Petit', v7: false);
          writeRole(n, Role.witness, '', v7: false);
        })),
    ('filiation', (s) => ed(s, (e) => writeBonds(e, s.tree.persons['I1']!.parentFamilies.first.id, 'I1', {s.tree.persons['I1']!.father!.id: Bond.adopted}))),
    ('lien retiré', (s) => ed(s, (e) => e.unlink(s.tree.persons['I1']!.father!.parentFamilies.first.id, s.tree.persons['I1']!.father!.id))),
    ('fusion de fiches', (s) => ed(s, (e) => e.merge('I1', s.tree.persons.keys.last))),
    ('suppression', (s) => ed(s, (e) => e.delete(s.tree.persons['I1']!.mother!.id))),
    ('en masse', (s) => ed(s, (e) {
          for (final x in s.tree.persons.keys) {
            e.rec(x).add('NOTE', 'lot');
          }
        })),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late File f;
  late AppState st;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('sûreté');
    f = File(p.join(dir.path, 'arbre.ged'))..writeAsStringSync(writeGedcom(example()));
    st = AppState(Prefs(File(p.join(dir.path, 'reglages.json'))));
    isFrench = true;
  });
  tearDown(() {
    if (!Platform.isWindows) Process.runSync('chmod', ['-R', 'u+w', dir.path]);
    dir.deleteSync(recursive: true);
  });
  void touch() => st.edit('nom', (e) => e.rename('I1', 'Changé', 'X'));

  test('chaque type de donnée : enregistré, relu identique, annulé, rétabli', () async {
    await st.open(f.path);
    for (final (name, change) in everything()) {
      final before = all(st.tree.roots), steps = st.undoLabel;
      change(st);
      final after = all(st.tree.roots);
      expect(after, isNot(before), reason: '$name : rien n’a changé');
      await st.flush();
      expect(st.status, SaveStatus.saved, reason: name);
      expect(all(parseGedcom(decodeGedcom(f.readAsBytesSync()))), after, reason: '$name : relu');
      st.undo();
      expect(all(st.tree.roots), before, reason: '$name : annulé');
      expect(st.undoLabel, steps);
      st.redo();
      expect(all(st.tree.roots), after, reason: '$name : rétabli');
    }
    // Tout ensemble, après fermeture.
    await st.flush();
    final end = all(st.tree.roots);
    await st.close();
    await st.open(f.path);
    expect(all(st.tree.roots), end);
  });

  test('fichiers difficiles : ouverts, modifiés, sans perte ni blocage', () async {
    const h = '0 HEAD\n1 GEDC\n2 VERS 5.5.1\n1 CHAR UTF-8\n', z = '0 TRLR\n';
    for (final (name, body) in [
      ('liens cassés', '0 @I1@ INDI\n1 NAME A /X/\n1 FAMS @F9@\n1 FAMC @F1@\n1 BIRT\n2 SOUR @S404@\n0 @F1@ FAM\n1 HUSB @I77@\n1 CHIL @I1@\n1 CHIL @I88@\n'),
      ('boucle de parenté', '0 @I1@ INDI\n1 NAME A /X/\n1 FAMS @F1@\n1 FAMC @F2@\n0 @I2@ INDI\n1 NAME B /X/\n1 FAMC @F1@\n1 FAMS @F2@\n0 @F1@ FAM\n1 HUSB @I1@\n1 CHIL @I2@\n0 @F2@ FAM\n1 HUSB @I2@\n1 CHIL @I1@\n'),
      ('son propre parent', '0 @I1@ INDI\n1 NAME A /X/\n1 FAMS @F1@\n1 FAMC @F1@\n0 @F1@ FAM\n1 HUSB @I1@\n1 CHIL @I1@\n'),
      ('médias absents', '0 @I1@ INDI\n1 NAME A /X/\n1 OBJE\n2 FILE C:\\Photos\\été.jpg\n1 OBJE @M9@\n'),
      ('note coupée', '0 @I1@ INDI\n1 NAME A /X/\n1 NOTE début\nsuite sans numéro\n\n1850 mariage\n1 SEX M\n'),
      ('fiche vide', '0 @I1@ INDI\n0 @F1@ FAM\n0 @S1@ SOUR\n'),
      ('sans fin', '0 @I1@ INDI\n1 NAME A /X/'),
    ]) {
      f.writeAsStringSync('$h$body${name == 'sans fin' ? '' : z}');
      await st.open(f.path);
      final before = st.tree.roots.map(flat).toList();
      st.issues;
      st.edit('ajout', (e) => e.person(given: 'Neuve', surname: 'Y'));
      st.undo();
      await st.flush();
      final back = parseGedcom(decodeGedcom(f.readAsBytesSync()));
      expect(back.skip(1).map(flat), before.skip(1), reason: name);
    }
  });

  test('arrêt brutal pendant l’enregistrement : le fichier est toujours entier', () async {
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? p.dirname(p.dirname(p.dirname(p.dirname(p.dirname(p.dirname(Platform.resolvedExecutable))))));
    final dart = p.join(sdk, 'bin', 'cache', 'dart-sdk', 'bin', Platform.isWindows ? 'dart.exe' : 'dart');
    final r = Random(7), whole = RegExp(r'^0 HEAD (\d+)\n(?:1 NOTE .*\n)+0 TRLR \1\n$');
    f.writeAsStringSync('0 HEAD 0\n1 NOTE x\n0 TRLR 0\n');
    for (var i = 0; i < 6; i++) {
      final run = await Process.start(dart, ['run', 'test/robot_enregistre.dart', f.path]);
      await run.stdout.transform(utf8.decoder).firstWhere((l) => l.contains('pret'));
      await Future<void>.delayed(Duration(milliseconds: 30 + r.nextInt(150)));
      run.kill(ProcessSignal.sigkill);
      await run.exitCode;
      expect(whole.hasMatch(f.readAsStringSync()), isTrue, reason: 'essai $i');
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('fichier protégé : refusé, intact, puis repris', () async {
    await st.open(f.path);
    final before = f.readAsBytesSync();
    Process.runSync('chmod', ['444', f.path]);
    touch();
    await st.flush();
    expect(st.status, SaveStatus.failed);
    expect(st.saveError, contains('protégé'));
    expect(f.readAsBytesSync(), before);
    expect(File('${f.path}.tmp').existsSync(), isFalse);
    Process.runSync('chmod', ['644', f.path]);
    await st.flush();
    expect(st.status, SaveStatus.saved);
    expect(f.readAsStringSync(), contains('Changé'));
  }, skip: Platform.isWindows || Platform.environment['USER'] == 'root');

  test('dossier protégé : rien n’est perdu, et c’est dit', () async {
    await st.open(f.path);
    final before = f.readAsBytesSync();
    Process.runSync('chmod', ['555', dir.path]);
    touch();
    await st.flush();
    expect(st.status, SaveStatus.failed);
    expect(f.readAsBytesSync(), before);
    Process.runSync('chmod', ['755', dir.path]);
    await st.flush();
    expect(st.status, SaveStatus.saved);
  }, skip: Platform.isWindows || Platform.environment['USER'] == 'root');

  test('un raccourci mène toujours au vrai fichier', () async {
    final link = io.Link(p.join(dir.path, 'lien.ged'))..createSync(f.path);
    await st.open(link.path);
    touch();
    await st.flush();
    expect(FileSystemEntity.isLinkSync(link.path), isTrue);
    expect(f.readAsStringSync(), contains('Changé'));
  }, skip: Platform.isWindows);

  test('le fichier de l’arbre ouvert se reconnaît, même par un autre chemin', () async {
    await st.open(f.path);
    expect(st.owns(f.path), isTrue);
    expect(st.owns(p.join(dir.path, '.', 'arbre.ged')), isTrue);
    expect(st.owns(p.join(dir.path, 'autre.ged')), isFalse);
    if (Platform.isWindows) return;
    io.Link(p.join(dir.path, 'lien.ged')).createSync(f.path);
    expect(st.owns(p.join(dir.path, 'lien.ged')), isTrue);
  });

  test('créer ou importer par-dessus un arbre en garde une copie', () async {
    final before = f.readAsStringSync();
    await st.create(f.path, (e) => e.person(given: 'Neuve', surname: 'X'));
    expect(st.backups.single.$2.readAsStringSync(), before);
    final mid = f.readAsStringSync();
    await st.adopt(f.path, Imported(example()));
    expect(st.backups.map((b) => b.$2.readAsStringSync()).toSet(), {before, mid});
  });

  test('chaque copie de secours se rouvre et se restaure', () async {
    final states = <String>[];
    for (var i = 0; i < 3; i++) {
      await st.open(f.path);
      states.add(all(st.tree.roots));
      st.edit('n', (e) => e.rename('I1', 'Version$i', 'X'));
      await st.flush();
    }
    expect(st.backups.length, 3);
    final seen = <String>{};
    for (final (_, b) in st.backups) {
      final old = await st.readBackup(b);
      await st.restore(old);
      final now = all(parseGedcom(decodeGedcom(f.readAsBytesSync())));
      expect(now, all(old.roots));
      seen.add(now);
    }
    expect(seen, states.toSet());
  });

  test('réglages coupés en pleine écriture : mis de côté, pas écrasés', () {
    final file = File(p.join(dir.path, 'abimes.json'))..writeAsStringSync('{"partages": {"a"');
    Prefs(file).set('lang', 'fr');
    expect(File('${file.path}.abime').readAsStringSync(), '{"partages": {"a"');
    expect(Prefs(file).data['lang'], 'fr');
  });

  // Un petit volume presque plein, désigné par PETIT_DISQUE.
  final small = Platform.environment['PETIT_DISQUE'];
  test('disque plein : l’arbre reste entier, et c’est dit', () async {
    final g = File(p.join(small!, 'arbre.ged'))..writeAsBytesSync(f.readAsBytesSync());
    final before = g.readAsBytesSync();
    await st.open(g.path);
    st.edit('gros', (e) {
      for (var i = 0; i < 1500; i++) {
        e.rec('I1').add('NOTE', '$i ${'x' * 4000}');
      }
    });
    await st.flush();
    expect(st.status, SaveStatus.failed);
    expect(st.saveError, 'Le disque est plein.');
    expect(g.readAsBytesSync(), before);
    expect(File('${g.path}.tmp').existsSync(), isFalse);
    st.undo();
    touch();
    await st.flush();
    expect(st.status, SaveStatus.saved);
    expect(g.readAsStringSync(), contains('Changé'));
  }, skip: small == null);
}
