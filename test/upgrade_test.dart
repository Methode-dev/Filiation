/// Ouvre ce qu'une ancienne version de Filiation a réellement écrit : un arbre
/// partagé entre deux appareils, avec leurs réglages. Le dossier est préparé par
/// cette ancienne version, puis désigné par ANCIEN.
import 'dart:io';

import 'package:filiation/gedcom/format.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/share/ledger.dart' show flat;
import 'package:filiation/ui/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

String all(List<GedNode> r) => ([for (final n in r) if (n.xref != null) '${n.xref} ${([for (final c in n.children) flat(c)]..sort()).join()}']..sort()).join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final from = Platform.environment['ANCIEN'];
  test('un arbre d’une ancienne version garde tout', () async {
    final paths = File(p.join(from!, 'chemins.txt')).readAsLinesSync();
    final devices = <AppState>[];
    for (final (i, n) in ['a', 'b'].indexed) {
      final f = File(paths[i]), before = f.readAsStringSync(), old = parseGedcom(before);
      final s = AppState(Prefs(File(p.join(from, n, 'reglages.json'))))..share.support = Directory(p.join(from, n));
      await s.open(f.path);
      int tags(List<GedNode> r, String tag) => r.fold(0, (t, x) => t + (x.tag == tag ? 1 : 0) + tags(x.children, tag));
      for (final tag in ['INDI', 'FAM', 'SOUR', 'OBJE', 'HUSB', 'WIFE', 'CHIL', 'FAMC', 'FAMS', '_LINE', '_TODO', '_REGI', '_READ']) {
        expect(tags(s.tree.roots, tag), tags(old, tag), reason: '$n : $tag');
      }
      expect(s.locked, isFalse);
      expect(f.readAsStringSync(), before, reason: 'ouvrir n’écrit rien');
      final copies = s.backups.length;
      s.edit('première', (e) => e.rec('I4').add('NOTE', 'depuis la nouvelle version, $n'));
      await s.flush();
      expect(s.backups.length, copies + 1);
      expect(s.backups.map((b) => b.$2.readAsStringSync()), contains(before), reason: 'copie avant la première écriture');
      expect(formatOf(parseGedcom(f.readAsStringSync())), treeFormat);
      devices.add(s);
    }
    // Un échange déjà en cours au moment de l'appel compte pour un tour.
    for (var i = 0; i < 4; i++) {
      for (final s in devices) {
        await s.share.sync();
      }
    }
    final [a, b] = devices;
    expect(all(a.tree.roots), all(b.tree.roots));
    expect(a.tree.persons['I3']!.note, contains('juste avant la mise à jour'));
    expect(a.tree.persons['I4']!.note, allOf(contains('version, a'), contains('version, b')));
    final proofs = a.tree.persons['I1']!.node.all('FAMC').expand((f) => f.all('_PROOF')).expand((n) => n.all('_ASIDE')).map((n) => n.value).toSet();
    expect(proofs, {'un', 'deux'}, reason: 'les deux avis sont gardés');
    expect((a.share.disputes.length, b.share.disputes.length), (1, 1));
    for (final s in devices) {
      await s.flush();
      s.dispose();
    }
  }, skip: from == null);
}
