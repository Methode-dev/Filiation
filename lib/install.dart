/// Remplace l'application installée par une version téléchargée, puis la relance.
///
/// Seuls les fichiers du programme sont touchés : un arbre rangé dans le même
/// dossier reste où il est. L'ancienne version est gardée de côté jusqu'au
/// premier démarrage de la nouvelle, et revient en place si l'échange échoue.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'i18n.dart';

const _work = '.filiation-maj';

/// Demande à la version préparée de prendre la place de l'ancienne (Windows).
const replaceFlag = '--remplacer', failedFlag = '--maj-echouee';

class InstallException implements Exception {
  final String message;
  InstallException(this.message);
  @override
  String toString() => message;
}

/// Une installation : « Filiation.app » sous macOS, un dossier ailleurs.
class Installation {
  final String target, system;
  Installation(this.target, this.system);

  /// Celle qui tourne, ou nul si elle ne peut pas être remplacée.
  static Installation? current() {
    if (!kReleaseMode) return null;
    final exe = Platform.resolvedExecutable;
    if (Platform.isMacOS) {
      final app = p.dirname(p.dirname(p.dirname(exe)));
      // Lancée depuis les téléchargements, macOS la montre dans un dossier provisoire.
      return app.endsWith('.app') && !app.contains('/AppTranslocation/') ? Installation(app, 'macos') : null;
    }
    final it = Installation(p.dirname(exe), Platform.isWindows ? 'windows' : 'linux');
    return p.equals(it.executable, exe) ? it : null;
  }

  /// macOS isole une application téléchargée tant qu'elle n'a pas été déplacée.
  static bool get isolated => Platform.isMacOS && Platform.resolvedExecutable.contains('/AppTranslocation/');

  bool get _mac => system == 'macos';
  String get executable => _mac ? p.join(target, 'Contents', 'MacOS', 'Filiation') : p.join(target, system == 'windows' ? 'filiation.exe' : 'filiation');

  /// Sur le même disque que l'application, pour que l'échange soit immédiat.
  Directory get work => Directory(p.join(_mac ? p.dirname(target) : target, _work));
  String get fresh => p.join(work.path, 'nouveau', _mac ? 'Filiation.app' : 'Filiation');
  String get _backup => p.join(work.path, 'ancien');

  /// Vide l'espace de travail. Échoue si le dossier est protégé en écriture.
  void prepare() {
    if (work.existsSync()) work.deleteSync(recursive: true);
    work.createSync();
  }

  /// Décompresse l'archive, déjà contrôlée, et vérifie ce qu'elle contient.
  Future<void> unpack(File archive, String version) async {
    final out = Directory(p.join(work.path, 'nouveau'))..createSync();
    final (tool, args) = switch (system) {
      'macos' => ('/usr/bin/ditto', ['-xk', archive.path, out.path]),
      'windows' => (p.join(Platform.environment['SystemRoot'] ?? r'C:\Windows', 'System32', 'tar.exe'), ['-xf', archive.path, '-C', out.path]),
      _ => ('tar', ['-xzf', archive.path, '-C', out.path]),
    };
    final r = await Process.run(tool, args);
    if (r.exitCode != 0) throw InstallException(tr('l’archive ne s’ouvre pas', 'the archive does not open'));
    final it = Installation(fresh, system);
    if (!File(it.executable).existsSync()) throw InstallException(tr('le programme manque dans l’archive', 'the program is missing from the archive'));
    if (await it._version() != (_mac ? plistVersion(version) : version)) throw InstallException(tr('l’archive ne contient pas la version attendue', 'the archive does not hold the expected version'));
    if (_mac && (await Process.run('/usr/bin/codesign', ['--verify', '--deep', '--strict', fresh])).exitCode != 0) throw InstallException(tr('la signature de l’archive est invalide', 'the archive signature is invalid'));
    try {
      archive.deleteSync();
    } on FileSystemException {
      // Un antivirus peut encore la lire ; elle partira avec le dossier de travail.
    }
  }

  /// Le numéro que Flutter écrit dans Info.plist, qui n'accepte que des chiffres :
  /// « 1.0.0-rc.1 » y devient « 1.0.0.1 ».
  static String plistVersion(String version) => version.replaceAll(RegExp(r'[^\d.]'), '').split('.').where((s) => s.isNotEmpty).join('.');

  /// Flutter n'écrit pas version.json sous Windows : la compilation l'ajoute
  /// à l'archive (voir compilation.yml).
  Future<String?> _version() async {
    if (_mac) {
      final r = await Process.run('/usr/bin/plutil', ['-extract', 'CFBundleShortVersionString', 'raw', p.join(target, 'Contents', 'Info.plist')]);
      return r.exitCode == 0 ? '${r.stdout}'.trim() : null;
    }
    final f = File(p.join(target, 'data', 'flutter_assets', 'version.json'));
    return f.existsSync() ? (jsonDecode(f.readAsStringSync()) as Map)['version'] as String? : null;
  }

  /// Met la nouvelle version en place. [copy] quand elle est en train de tourner.
  void swap({bool copy = false}) {
    if (!File(Installation(fresh, system).executable).existsSync()) throw InstallException('nouvelle version absente');
    // La copie, longue, se fait avant de toucher à l'ancienne version : un disque
    // plein ou une coupure la laissent entière. Il ne reste ensuite que des renommages.
    var ready = fresh;
    if (copy) {
      ready = p.join(work.path, 'pret');
      _delete(ready);
      _copy(fresh, ready);
    }
    Directory(_backup).createSync();
    final pairs = _mac
        ? [(ready, target)]
        : [for (final e in Directory(ready).listSync(followLinks: false)) (e.path, p.join(target, p.basename(e.path)))];
    final aside = <(String, String)>[], placed = <String>[];
    try {
      for (final (from, to) in pairs) {
        if (FileSystemEntity.typeSync(to, followLinks: false) != FileSystemEntityType.notFound) {
          final old = p.join(_backup, p.basename(to));
          _rename(to, old);
          aside.add((old, to));
        }
        placed.add(to);
        _rename(from, to);
      }
    } catch (_) {
      for (final to in placed) {
        _delete(to);
      }
      for (final (old, to) in aside) {
        _rename(old, to);
      }
      rethrow;
    }
  }

  static void _rename(String a, String b) => FileSystemEntity.isDirectorySync(a) ? Directory(a).renameSync(b) : File(a).renameSync(b);
  static void _delete(String a) {
    if (FileSystemEntity.isDirectorySync(a)) {
      Directory(a).deleteSync(recursive: true);
    } else if (File(a).existsSync()) {
      File(a).deleteSync();
    }
  }

  static void _copy(String a, String b) {
    if (!FileSystemEntity.isDirectorySync(a)) {
      File(a).copySync(b);
      return;
    }
    Directory(b).createSync();
    for (final e in Directory(a).listSync(followLinks: false)) {
      _copy(e.path, p.join(b, p.basename(e.path)));
    }
  }

  Future<void> launch([List<String> args = const []]) async {
    if (_mac) {
      final r = await Process.run('/usr/bin/open', ['-n', target]);
      if (r.exitCode != 0) throw InstallException('redémarrage impossible');
    } else {
      await Process.start(executable, args, mode: ProcessStartMode.detached, workingDirectory: Directory.systemTemp.path);
    }
  }

  /// Échange les versions et lance la nouvelle. L'appelant quitte ensuite.
  Future<void> replaceAndLaunch() async {
    if (system == 'windows') {
      // Windows verrouille un programme en marche : la nouvelle version attend
      // la fermeture de celle-ci, puis s'installe à sa place.
      if (!File(Installation(fresh, system).executable).existsSync()) throw InstallException('nouvelle version absente');
      await Installation(fresh, system).launch([replaceFlag, target]);
      return;
    }
    swap();
    try {
      await launch();
    } catch (_) {
      // La nouvelle version est en place : il suffira de l'ouvrir à la main.
    }
  }

  /// Côté nouvelle version, sous Windows : attend, remplace, relance.
  Future<void> takeOver({Duration limit = const Duration(minutes: 1)}) async {
    final end = DateTime.now().add(limit);
    while (true) {
      try {
        // Refusé tant que l'ancien programme tourne.
        File(executable).openSync(mode: FileMode.append).closeSync();
        swap(copy: true);
        return launch();
      } catch (_) {
        if (DateTime.now().isAfter(end)) return launch([failedFlag]);
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }
  }

  /// Au démarrage : la nouvelle version tourne, l'ancienne peut partir.
  Future<void> cleanUp() async {
    for (var i = 0; i < 10 && work.existsSync(); i++) {
      try {
        await work.delete(recursive: true);
      } on FileSystemException {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  }
}
