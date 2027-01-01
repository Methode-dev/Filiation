import 'dart:io';

import 'package:filiation/install.dart';
import 'package:filiation/update.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('filiation maj '));
  tearDown(() {
    if (!Platform.isWindows) Process.runSync('chmod', ['-R', 'u+w', dir.path]);
    dir.deleteSync(recursive: true);
  });
  void put(String path, String text) => File(p.join(dir.path, path))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
  String read(String path) => File(p.join(dir.path, path)).readAsStringSync();
  void program(String at, String version) {
    put('$at/filiation', 'programme $version');
    put('$at/lib/libapp.so', 'code $version');
    put('$at/data/flutter_assets/version.json', '{"version":"$version"}');
  }

  Installation linux() => Installation(p.join(dir.path, 'app'), 'linux');
  Future<File> archive(String version) async {
    program('source/Filiation', version);
    final r = await Process.run('tar', ['-czf', p.join(dir.path, 'app/.filiation-maj/a.tar.gz'), '-C', p.join(dir.path, 'source'), 'Filiation']);
    expect(r.exitCode, 0);
    return File(p.join(dir.path, 'app/.filiation-maj/a.tar.gz'));
  }

  for (final copy in [false, true]) {
    test('remplace le programme, garde les fichiers personnels (copie : $copy)', () async {
      program('app', '1.0.0');
      put('app/data/perime.txt', 'reste de l’ancienne');
      put('app/mon arbre.ged', 'ma famille');
      final it = linux()..prepare();
      await it.unpack(await archive('2.0.0'), '2.0.0');
      expect(read('app/filiation'), 'programme 1.0.0', reason: 'rien ne change avant le redémarrage');
      it.swap(copy: copy);
      expect(read('app/filiation'), 'programme 2.0.0');
      expect(read('app/lib/libapp.so'), 'code 2.0.0');
      expect(File(p.join(dir.path, 'app/data/perime.txt')).existsSync(), isFalse);
      expect(read('app/mon arbre.ged'), 'ma famille');
      expect(read('app/.filiation-maj/ancien/filiation'), 'programme 1.0.0');
      await it.cleanUp();
      expect(it.work.existsSync(), isFalse);
      expect(read('app/mon arbre.ged'), 'ma famille');
    });
  }

  test('un échec en cours de route remet l’ancienne version', () async {
    program('app', '1.0.0');
    final it = linux()..prepare();
    await it.unpack(await archive('2.0.0'), '2.0.0');
    // Un fichier illisible interrompt la copie après d'autres remplacements.
    final locked = p.join(it.fresh, 'lib', 'libapp.so');
    Process.runSync('chmod', ['000', locked]);
    expect(() => it.swap(copy: true), throwsA(isA<FileSystemException>()));
    expect(read('app/filiation'), 'programme 1.0.0');
    expect(read('app/lib/libapp.so'), 'code 1.0.0');
    expect(read('app/data/flutter_assets/version.json'), contains('1.0.0'));
  }, skip: Platform.environment['USER'] == 'root');

  test('la copie échoue avant de toucher à l’ancienne version', () async {
    program('app', '1.0.0');
    final it = linux()..prepare();
    await it.unpack(await archive('2.0.0-rc.1'), '2.0.0-rc.1');
    Process.runSync('chmod', ['000', p.join(it.fresh, 'data', 'flutter_assets', 'version.json')]);
    final before = Directory(p.join(dir.path, 'app')).statSync().modified;
    expect(() => it.swap(copy: true), throwsA(isA<FileSystemException>()));
    expect(Directory(p.join(dir.path, 'app')).statSync().modified, before, reason: 'rien n’a bougé dans le dossier');
    expect(read('app/filiation'), 'programme 1.0.0');
  }, skip: Platform.environment['USER'] == 'root');

  test('archives refusées', () async {
    program('app', '1.0.0');
    final it = linux()..prepare();
    await expectLater(it.unpack(await archive('1.5.0'), '2.0.0'), throwsA(isA<InstallException>()));
    it.prepare();
    final broken = File(p.join(it.work.path, 'b.tar.gz'))..writeAsStringSync('pas une archive');
    await expectLater(it.unpack(broken, '2.0.0'), throwsA(isA<InstallException>()));
    expect(() => it.swap(), throwsA(isA<InstallException>()));
    expect(read('app/filiation'), 'programme 1.0.0');
  });

  test('dossier protégé en écriture', () {
    program('app', '1.0.0');
    Process.runSync('chmod', ['555', p.join(dir.path, 'app')]);
    expect(() => linux().prepare(), throwsA(isA<FileSystemException>()));
  });

  // Prépare la mise à jour d'une vraie application avec le code de Filiation.
  // La compilation Windows s'en sert, puis ferme et relance le programme.
  final real = Platform.environment['MAJ_ARCHIVE'], app = Platform.environment['MAJ_APP'];
  test('prépare une vraie archive', () async {
    final it = Installation(app!, Platform.isWindows ? 'windows' : 'linux')..prepare();
    await it.unpack(File(real!).copySync(p.join(it.work.path, p.basename(real))), appVersion);
    expect(File(Installation(it.fresh, it.system).executable).existsSync(), isTrue);
  }, skip: real == null || app == null);
}
