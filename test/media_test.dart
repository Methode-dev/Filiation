import 'dart:io';

import 'package:filiation/ui/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('filiation medias '));
  tearDown(() => dir.deleteSync(recursive: true));
  File put(String path, [String text = 'x']) => File(p.join(dir.path, path))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  String ged(String version) => '0 HEAD\n1 GEDC\n2 VERS $version\n1 CHAR UTF-8\n'
      '0 @I1@ INDI\n1 NAME Anne /Roux/\n1 OBJE\n2 FILE C:\\Users\\ancien\\Photos\\1900\\anne.jpg\n1 OBJE @M1@\n1 OBJE\n2 FILE D:/perdu/rien.jpg\n'
      '0 @I2@ INDI\n1 NAME Paul /Roux/\n1 OBJE @M1@\n'
      '0 @M1@ OBJE\n1 FILE C:/Users/ancien/Photos/actes/acte n° 3.pdf\n0 TRLR\n';

  for (final version in ['5.5.1', '7.0']) {
    test('changement d’ordinateur, GEDCOM $version', () async {
      final file = put('arbre/famille.ged', ged(version));
      final photo = put('nouveau disque/Photos/1900/anne.jpg'), deed = put('nouveau disque/Photos/actes/acte n° 3.pdf');
      final prefs = Prefs(File(p.join(dir.path, 'reglages.json')));
      final st = AppState(prefs);
      await st.open(file.path);
      expect(st.mediaCount, (0, 3));
      expect(st.missingFolders.keys, contains(r'C:\Users\ancien\Photos\1900'));

      expect(st.addMediaRoot(p.join(dir.path, 'arbre')), 0);
      expect(st.mediaRoots, isEmpty, reason: 'un dossier inutile n’est pas gardé');
      // Le dossier des photos, son parent ou un sous-dossier conviennent.
      expect(st.addMediaRoot(p.join(dir.path, 'nouveau disque', 'Photos', 'actes')), 1);
      st.removeMediaRoot(st.mediaRoots.single);
      expect(st.addMediaRoot(p.join(dir.path, 'nouveau disque')), 2);
      expect(st.mediaCount, (2, 1));
      expect(st.portrait(st.tree.persons['I1']!), photo.path);
      expect(file.readAsStringSync(), ged(version), reason: 'le GEDCOM n’est pas touché');

      final again = AppState(Prefs(prefs.file));
      await again.open(file.path);
      expect(again.mediaCount, (2, 1), reason: 'le réglage est gardé');

      expect(again.movedMedia, 2);
      again.writeMediaPaths();
      await again.flush();
      final last = AppState(Prefs(null));
      await last.open(file.path);
      expect(last.mediaCount, (2, 1), reason: 'les adresses écrites suffisent');
      expect(last.mediaPath(last.tree.persons['I2']!.media.single), deed.path);
      again.undo();
      expect(again.tree.persons['I1']!.media.first.file, startsWith('C:'));
      await again.flush();
      for (final s in [st, again, last]) {
        s.dispose();
      }
    });
  }

  test('adresses mal codées ou en file://', () async {
    final photo = put('ailleurs/été/n° 5.jpg');
    final file = put('arbre.ged', '0 HEAD\n1 GEDC\n2 VERS 7.0\n0 @I1@ INDI\n1 OBJE\n2 FILE ${Uri.file(photo.path)}\n1 OBJE\n2 FILE photos/100% été.jpg\n1 OBJE\n2 FILE file:///C:/x/100%/a.jpg\n1 OBJE\n2 FILE file://serveur/x/b.jpg\n0 TRLR\n');
    put('photos/100% été.jpg');
    put('disque/x/b.jpg');
    final st = AppState(Prefs(null));
    await st.open(file.path);
    expect(st.mediaCount, (2, 2));
    expect(st.addMediaRoot(p.join(dir.path, 'disque')), 1);
    st.dispose();
  });

  test('thèmes personnels gardés, remplacés, retirés', () {
    final f = File(p.join(dir.path, 'reglages.json'));
    String theme(String accent) => '{"nom":"Été à la mer","fond":"#FFFFFF","panneau":"#F4F8FA","texte":"#10222B","accent":"$accent"}';
    final a = AppState(Prefs(f));
    a.importLook(theme('#006080'));
    a.importLook(theme('#804000'));
    final b = AppState(Prefs(f));
    expect(b.looks.where((l) => l.custom).map((l) => l.id), ['perso:ete-a-la-mer']);
    expect(b.looks.last.toJson(), contains('"accent": "#804000"'));
    expect(b.prefs.data['theme'], 'perso:ete-a-la-mer');
    File(p.join(dir.path, 'themes', 'abime.json')).writeAsStringSync('{');
    final c = AppState(Prefs(f));
    c.removeLook(c.looks.last);
    expect(AppState(Prefs(f)).looks.where((l) => l.custom), isEmpty);
  });
}
