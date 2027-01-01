/// Compare la version installée à la dernière release publiée sur GitHub.
///
/// Une seule requête, sans rien de l'arbre ni de l'utilisateur. Le programme
/// n'est remplacé qu'après deux clics : « Mettre à jour » puis « Redémarrer ».
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'i18n.dart';
import 'install.dart';

const appVersion = '1.0.0-rc.1'; // suit pubspec.yaml, un test le contrôle

/// Le numéro du dépôt ne change pas quand on le renomme, contrairement à son
/// adresse. Les versions jusqu'à 0.5.1 exigeaient l'ancien nom, GEDFI.
const _repoId = 1518045905;
const _owner = 'Methode-dev';

/// Vrai si [a] est plus récente que [b]. « 0.10.0 » passe après « 0.9.2 ».
bool newer(String a, String b) {
  // « 1.0.0-rc.2 » passe après « 1.0.0-rc.1 » et avant « 1.0.0 ».
  List<int>? n(String v) {
    final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:-rc\.(\d+))?$').firstMatch(v.trim());
    return m == null ? null : [for (var i = 1; i < 5; i++) int.parse(m[i] ?? '999999')];
  }
  final x = n(a), y = n(b);
  if (x == null || y == null) return false;
  for (var i = 0; i < 4; i++) {
    if (x[i] != y[i]) return x[i] > y[i];
  }
  return false;
}

class Release {
  final String version;
  final Uri page;
  final Uri? file;
  final String? name, sha256;

  /// La première phrase des notes de la release, en français.
  final String? summary;
  Release(this.version, this.page, this.file, this.name, this.sha256, {this.summary});

  static Release? parse(String body, String system) {
    final j = jsonDecode(body);
    if (j is! Map || j['tag_name'] is! String || j['draft'] == true || j['prerelease'] == true) return null;
    // Seules les adresses de ce compte sont suivies.
    Uri? ours(Object? u) {
      final x = Uri.tryParse('$u');
      return x != null && x.scheme == 'https' && x.host == 'github.com' && x.pathSegments.length > 2 && x.pathSegments[0] == _owner && x.pathSegments[2] == 'releases' ? x : null;
    }

    final page = ours(j['html_url']);
    if (page == null) return null;
    final a = (j['assets'] as List? ?? const []).whereType<Map>().where((a) => '${a['name']}'.startsWith('Filiation-$system.')).firstOrNull;
    final digest = '${a?['digest'] ?? ''}';
    return Release((j['tag_name'] as String).replaceFirst('v', ''), page, ours(a?['browser_download_url']), a == null ? null : p.basename('${a['name']}'),
        digest.startsWith('sha256:') ? digest.substring(7) : null, summary: _summary(j['body']));
  }
}

String? _summary(Object? body) {
  if (body is! String) return null;
  final line = body.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).firstOrNull;
  return line == null || line.length > 240 || line.startsWith(RegExp(r'[#|<*!-]')) ? null : line;
}

enum UpdateStep { none, available, downloading, preparing, ready, done, failed }

class Updater extends ChangeNotifier {
  Release? release;
  UpdateStep step = UpdateStep.none;
  double progress = 0;
  String? saved;

  /// Vrai tant que le message attend d'être montré, ou est à l'écran. Ensuite,
  /// le bandeau suit ce qui continue en arrière-plan.
  bool asking = false;

  /// Ce qui a empêché la mise à jour, montré à l'utilisateur.
  String? problem;
  Future<void>? _cleaning;
  bool _busy = false;
  final Installation? place = Installation.current();

  /// Sans empreinte publiée, rien ne s'installe : l'archive reste à ouvrir à la main.
  bool get canInstall => place != null && release?.sha256 != null;

  static String get system => Platform.isWindows ? 'windows' : Platform.isMacOS ? 'macos' : 'linux';

  /// Rend null si le contrôle n'a pas pu se faire (hors connexion, par exemple).
  Future<bool?> check() async {
    if (_busy || {UpdateStep.downloading, UpdateStep.preparing, UpdateStep.ready}.contains(step)) return null;
    _busy = true;
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      return await () async {
        final q = await http.getUrl(Uri.https('api.github.com', '/repositories/$_repoId/releases/latest'));
        q.headers
          ..set(HttpHeaders.userAgentHeader, 'Filiation')
          ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
        final r = await q.close();
        final body = await utf8.decodeStream(r);
        if (r.statusCode != 200) return null;
        final found = Release.parse(body, system);
        if (found == null) return null;
        // L'archive macOS arrive après les autres : rien à annoncer avant elle.
        final fresh = found.file != null && newer(found.version, appVersion);
        if (fresh) {
          release = found;
          step = UpdateStep.available;
          asking = true;
          notifyListeners();
        }
        return fresh;
      }()
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      return null;
    } finally {
      http.close(force: true);
      _busy = false;
    }
  }

  /// L'échange a échoué hors de cette fenêtre (Windows) : le message le dit.
  void failed() {
    problem = tr('Filiation était peut-être encore ouverte dans une autre fenêtre', 'Filiation may still have been open in another window');
    step = UpdateStep.failed;
    notifyListeners();
  }

  /// Le message est fermé.
  void asked() {
    asking = false;
    notifyListeners();
  }

  void later() {
    step = UpdateStep.none;
    notifyListeners();
  }

  /// Télécharge, contrôle et prépare la nouvelle version à côté de l'actuelle.
  Future<void> install() async {
    final r = release!, it = place;
    if (it == null || !canInstall || r.file == null) return download();
    _start();
    try {
      // Le ménage d'un essai précédent ne doit pas emporter celui-ci.
      await _cleaning;
      it.prepare();
      final f = File(p.join(it.work.path, r.name!));
      await _fetch(r, f);
      step = UpdateStep.preparing;
      notifyListeners();
      await it.unpack(f, r.version);
      step = UpdateStep.ready;
    } catch (e) {
      _fail(e);
    }
    notifyListeners();
  }

  /// Échange les versions puis quitte. Ne revient qu'en cas d'échec.
  Future<void> restart() async {
    try {
      await place!.replaceAndLaunch();
      exit(0);
    } catch (e) {
      _fail(e);
      notifyListeners();
    }
  }

  void _start() {
    step = UpdateStep.downloading;
    progress = 0;
    problem = null;
    notifyListeners();
  }

  void _fail(Object e) {
    step = UpdateStep.failed;
    problem = explain(e);
    _cleaning = place?.cleanUp();
  }

  /// La raison d'un échec, en mots simples.
  static String explain(Object e) => switch (e) {
        InstallException() => e.message,
        FileSystemException() => tr('le dossier de Filiation est protégé ou un fichier est occupé', 'the Filiation folder is protected or a file is in use'),
        IOException() || TimeoutException() => tr('le téléchargement a été interrompu', 'the download was interrupted'),
        _ => '$e',
      };

  Future<void> openPage() => launchUrl(release!.page);

  Future<void> download({bool show = true}) async {
    final r = release!;
    if (r.file == null || r.name == null) return openPage();
    _start();
    try {
      final dir = await getDownloadsDirectory() ?? await getApplicationSupportDirectory();
      final ext = r.name!.endsWith('.tar.gz') ? '.tar.gz' : p.extension(r.name!);
      final stem = '${r.name!.substring(0, r.name!.length - ext.length)}-${r.version}';
      var target = File(p.join(dir.path, '$stem$ext'));
      for (var i = 2; target.existsSync(); i++) {
        target = File(p.join(dir.path, '$stem ($i)$ext'));
      }
      await _fetch(r, target);
      saved = target.path;
      step = UpdateStep.done;
      if (show) reveal();
    } catch (e) {
      step = UpdateStep.failed;
      problem = explain(e);
    }
    notifyListeners();
  }

  Future<void> _fetch(Release r, File target) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    final part = File('${target.path}.part');
    try {
      final q = await http.getUrl(r.file!);
      q.headers.set(HttpHeaders.userAgentHeader, 'Filiation');
      final a = await q.close();
      if (a.statusCode != 200) throw const HttpException('statut inattendu');
      var got = 0, shown = 0.0;
      final sink = part.openWrite();
      try {
        await sink.addStream(a.timeout(const Duration(seconds: 30)).map((chunk) {
          got += chunk.length;
          if (a.contentLength > 0) progress = got / a.contentLength;
          if (progress - shown > .02) {
            shown = progress;
            notifyListeners();
          }
          return chunk;
        }));
      } finally {
        await sink.close();
      }
      if (a.contentLength > 0 && got != a.contentLength) throw const HttpException('fichier incomplet');
      // L'empreinte publiée par GitHub écarte un fichier abîmé ou remplacé.
      if (r.sha256 != null && (await sha256.bind(part.openRead()).first).toString() != r.sha256) throw const HttpException('empreinte différente');
      for (var i = 0;; i++) {
        try {
          await part.rename(target.path);
          break;
        } on FileSystemException {
          // Sous Windows, l'antivirus lit souvent un fichier qui vient d'arriver.
          if (i == 9) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
    } catch (_) {
      if (part.existsSync()) part.deleteSync();
      rethrow;
    } finally {
      http.close(force: true);
    }
  }

  /// Montre l'archive dans le gestionnaire de fichiers, sans l'ouvrir.
  void reveal() => revealFile(saved!);
}

void revealFile(String f) {
    if (Platform.isMacOS) {
      Process.run('open', ['-R', f]);
    } else if (Platform.isWindows) {
      Process.run('explorer', ['/select,', f]);
    } else {
      launchUrl(Uri.directory(p.dirname(f)));
    }
}
