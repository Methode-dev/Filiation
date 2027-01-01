import 'dart:io';

import 'package:filiation/gedcom/format.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/share/ledger.dart' show flat;
import 'package:filiation/ui/state.dart';
import 'package:flutter_test/flutter_test.dart';

String ged(String head, [String body = '']) => '0 HEAD\r\n1 SOUR AUTRE\r\n1 GEDC\r\n2 VERS 5.5.1\r\n1 CHAR UTF-8\r\n$head'
    '0 @I1@ INDI\r\n1 NAME Jean /Morel/\r\n1 _FUTUR valeur\r\n2 _DEDANS 3\r\n$body'
    '0 @X1@ _NOUVEAU\r\n1 _CHAMP é\r\n0 TRLR\r\n';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late AppState st;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('format');
    st = AppState(Prefs(File('${dir.path}/prefs.json')));
  });
  tearDown(() => dir.deleteSync(recursive: true));
  Future<File> open(String text) async {
    final f = File('${dir.path}/arbre.ged')..writeAsStringSync(text);
    await st.open(f.path);
    return f;
  }

  test('un fichier d’un format plus récent n’est jamais réécrit', () async {
    final f = await open(ged('1 _FILI 2\r\n')), before = f.readAsBytesSync();
    final old = FamilyTree(parseGedcom(ged('')));
    st.edit('nom', (e) => e.rename('I1', 'Paul', 'Morel'));
    await st.flush();
    await st.restore(old);
    await st.flush();
    expect(f.readAsBytesSync(), before);
    expect(st.tree.persons['I1']!.given, 'Jean', reason: 'rien ne doit sembler modifié');
  });

  test('ouvrir ne change rien au fichier, même sans numéro', () async {
    final f = await open(ged('')), before = f.readAsBytesSync();
    await st.flush();
    await st.close();
    expect(f.readAsBytesSync(), before);
  });

  test('le numéro s’écrit à la première modification, les balises inconnues restent', () async {
    final f = await open(ged(''));
    st.edit('nom', (e) => e.rename('I1', 'Paul', 'Morel'));
    await st.flush();
    final roots = parseGedcom(f.readAsStringSync());
    expect(roots.first.all('_FILI').map((n) => n.value), ['1']);
    expect(roots.first.text('SOUR'), 'AUTRE');
    final p = roots.firstWhere((r) => r.xref == 'I1');
    expect(flat(p.child('_FUTUR')!), flat(GedNode('_FUTUR', value: 'valeur')..add('_DEDANS', '3')));
    expect(roots.firstWhere((r) => r.xref == 'X1').text('_CHAMP'), 'é');
  });

  test('tout ce qui sait écrire refuse un format plus récent', () async {
    final f = await open(ged('1 _FILI 2\r\n')), bytes = f.readAsBytesSync();
    expect(st.locked, isTrue);
    final to = File('${dir.path}/copie.ged');
    await expectLater(AppState.writeTree(st.tree, to.path), throwsA(isA<FileSystemException>()));
    expect(to.existsSync(), isFalse);
    await expectLater(st.readOther(f.path), throwsA(isA<GedcomFormatException>()));
    await expectLater(st.readBackup(f), throwsA(isA<GedcomFormatException>()));
    // Une copie reste possible, à l'octet près, et l'arbre ouvert ne change pas.
    await st.saveAs(to.path);
    expect(to.readAsBytesSync(), bytes);
    expect(st.path, f.path);
    await st.saveAs(f.path);
    expect(f.readAsBytesSync(), bytes);
  });

  test('un arbre lisible ouvert ensuite se modifie de nouveau', () async {
    await open(ged('1 _FILI 2\r\n'));
    final f = await open(ged('1 _FILI 1\r\n'));
    expect(st.locked, isFalse);
    st.edit('nom', (e) => e.rename('I1', 'Paul', 'Morel'));
    await st.flush();
    expect(f.readAsStringSync(), contains('Paul'));
  });

  test('numéro absent, connu, plus récent, illisible', () {
    int of(String h) => formatOf(parseGedcom(ged(h)));
    expect([of(''), of('1 _FILI 1\r\n'), of('1 _FILI 7\r\n')], [0, 1, 7]);
    expect(isNewer(parseGedcom(ged('1 _FILI deux\r\n'))), isTrue);
  });

  test('chaque balise propre à Filiation est décrite dans docs/FORMAT.md', () {
    final doc = File('docs/FORMAT.md').readAsStringSync(), code = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      code.addAll(RegExp(r"'(_[A-Z]{2,})'").allMatches(f.readAsStringSync()).map((m) => m[1]!));
    }
    expect(code, contains('_PROOF'));
    expect([for (final t in code) if (!doc.contains('`$t`')) t], isEmpty);
  });
}
