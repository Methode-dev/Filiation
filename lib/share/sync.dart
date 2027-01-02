/// L'échange entre appareils, par un dossier que le service de stockage copie.
///
/// Filiation n'a ni compte ni mot de passe à connaître : il lit et écrit des
/// fichiers. Une copie des journaux reste ici, pour travailler hors ligne et
/// pour réparer un dossier abîmé.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../gedcom/format.dart';
import '../gedcom/node.dart';
import '../gedcom/store.dart';
import '../i18n.dart';
import '../model/tree.dart';
import '../ui/state.dart';
import 'ledger.dart';

enum ShareState { off, ready, away, waiting, broken }

class ShareError implements Exception {
  final String message;
  ShareError(this.message);
}

const _card = 'partage.json', _origin = 'origine.ged', _logs = 'journal', _pictures = 'médias';

/// Un arbre partagé trouvé dans un dossier.
class SharedPlace {
  final Directory dir;
  final String id, title, file;
  SharedPlace(this.dir, this.id, this.title, this.file);

  static Future<SharedPlace?> read(Directory dir) async {
    try {
      final j = jsonDecode(await File(p.join(dir.path, _card)).readAsString()) as Map;
      if (j['format'] != 1) return null;
      return SharedPlace(dir, j['id'] as String, j['titre'] as String, p.basename(j['fichier'] as String));
    } catch (_) {
      return null;
    }
  }
}

/// [old] : sa dernière modification vient d'une version antérieure à la 1.0.
typedef Peer = ({String device, String name, DateTime at, int count, bool old});

class Share extends ChangeNotifier {
  final AppState st;
  Share(this.st);

  Directory? support;

  /// Vrai pendant une saisie : l'arbre ne doit pas changer sous les doigts.
  bool Function() held = () => false;

  ShareState state = ShareState.off;
  String? problem;

  /// Ce qui vient d'arriver, à dire une fois.
  final ValueNotifier<String?> arrived = ValueNotifier(null);

  String? _path;
  Map<String, dynamic> _set = {};
  Directory? _remote, _cache;
  List<GedNode> _base = const [], _common = const [];
  final Map<String, List<Entry>> _known = {};
  final Map<String, (int, DateTime)> _stamps = {};
  List<Dispute> disputes = const [];
  Timer? _timer;
  Future<void>? _running;

  bool get on => state != ShareState.off;
  String get device => _set['appareil'] as String? ?? '';
  String get name => _set['nom'] as String? ?? '';
  String? get folder => _remote?.path;
  List<Peer> get peers => [
        for (final l in _known.entries)
          if (l.value.isNotEmpty) (device: l.key, name: l.value.last.by, at: l.value.last.at.toLocal(), count: l.value.length, old: l.value.last.rules == 0)
      ]..sort((a, b) => b.at.compareTo(a.at));

  Map<String, dynamic> get _all => {...?(st.prefs.data['partages'] as Map?)?.cast<String, dynamic>()};
  void _keep() => st.prefs.set('partages', {..._all, _path!: _set});

  static String _word(int n) {
    const s = 'abcdefghijkmnpqrstuvwxyz23456789';
    final r = Random.secure();
    return [for (var i = 0; i < n; i++) s[r.nextInt(s.length)]].join();
  }

  Directory _cacheOf(String id, String device) => Directory(p.join(support!.path, 'partages', '$id-$device'));

  // ----------------------------------------------------------- commencer, rejoindre

  /// Met l'arbre ouvert dans [parent], et le partage aussitôt.
  Future<void> create(Directory parent, String called) async {
    final path = st.path!;
    if (st.locked) throw ShareError(newerText);
    await st.flush();
    if (st.status != SaveStatus.saved) throw ShareError(tr('Enregistrez d’abord l’arbre.', 'Save the tree first.'));
    final title = p.basenameWithoutExtension(path);
    var dir = Directory(p.join(parent.path, title));
    for (var i = 2; dir.existsSync(); i++) {
      dir = Directory(p.join(parent.path, '$title $i'));
    }
    final id = _word(12), bytes = await File(path).readAsBytes();
    await Directory(p.join(dir.path, _logs)).create(recursive: true);
    await Directory(p.join(dir.path, _pictures)).create();
    await File(p.join(dir.path, _origin)).writeAsBytes(bytes, flush: true);
    await File(p.join(dir.path, tr('NE PAS MODIFIER.txt', 'DO NOT EDIT.txt'))).writeAsString(tr(
        'Ce dossier relie vos appareils à l’arbre « $title ».\nN’y changez rien à la main : ouvrez Filiation, puis « Plusieurs appareils » dans le menu.\n',
        'This folder links your devices to the tree “$title”.\nDo not change anything here: open Filiation, then “Several devices” in the menu.\n'));
    // Écrit en dernier : un dossier sans cette carte n'est pas encore prêt.
    await File(p.join(dir.path, _card)).writeAsString(jsonEncode({'format': 1, 'id': id, 'titre': title, 'fichier': p.basename(path)}), flush: true);
    await _join(path, dir, id, called, bytes);
    await sync();
  }

  /// Installe l'arbre de [s] sur cet appareil et l'ouvre. [home] : où le ranger.
  Future<void> join(SharedPlace s, Directory home, String called) async {
    final from = File(p.join(s.dir.path, _origin));
    if (!from.existsSync()) throw ShareError(tr('Le dossier n’est pas encore entièrement arrivé sur cet appareil. Attendez la fin de la synchronisation, puis réessayez.', 'The folder has not fully arrived on this device yet. Wait for syncing to finish, then try again.'));
    final bytes = await from.readAsBytes();
    final origin = parseGedcom(decodeGedcom(bytes));
    if (isNewer(origin)) throw ShareError(newerText);
    if (FamilyTree(origin).persons.isEmpty || origin.last.tag != 'TRLR') throw ShareError(tr('L’arbre n’est pas encore entièrement arrivé sur cet appareil.', 'The tree has not fully arrived on this device yet.'));
    var dir = Directory(p.join(home.path, s.title));
    for (var i = 2; dir.existsSync(); i++) {
      dir = Directory(p.join(home.path, '${s.title} $i'));
    }
    await dir.create(recursive: true);
    final path = p.join(dir.path, s.file);
    await File(path).writeAsBytes(bytes, flush: true);
    await _join(path, s.dir, s.id, called, bytes);
    await st.open(path);
    await sync();
  }

  Future<void> _join(String path, Directory remote, String id, String called, List<int> origin) async {
    final device = _word(4), cache = _cacheOf(id, device);
    await Directory(p.join(cache.path, _logs)).create(recursive: true);
    await File(p.join(cache.path, _origin)).writeAsBytes(origin, flush: true);
    st.prefs.set('partages', {..._all, path: {'dossier': remote.path, 'id': id, 'appareil': device, 'nom': called.trim().nonEmpty ?? device, 'vu': <String, int>{}, 'regles': mergeRules}});
    if (st.path == path) await attach();
  }

  /// La copie de cet appareil, s'il a déjà rejoint l'arbre [id].
  String? copyOf(String id) => _all.entries.where((e) => (e.value as Map)['id'] == id && File(e.key).existsSync()).firstOrNull?.key;

  /// Le partage continue ailleurs ; cet appareil garde son arbre tel quel.
  Future<void> leave() async {
    await sync();
    final path = _path;
    await stop();
    st.prefs.set('partages', _all..remove(path));
    notifyListeners();
  }

  Future<void> rename(String called) async {
    if (!on || called.trim().isEmpty) return;
    _set['nom'] = called.trim();
    _keep();
    notifyListeners();
  }

  /// Le dossier a changé de place sur cet appareil.
  Future<void> relocate(Directory dir) async {
    final s = await SharedPlace.read(dir);
    if (s == null || s.id != _set['id']) throw ShareError(tr('Ce dossier n’est pas celui de cet arbre.', 'This is not the folder for this tree.'));
    _set['dossier'] = dir.path;
    _keep();
    _remote = dir;
    _stamps.clear();
    await sync();
  }

  // --------------------------------------------------------------------- séance

  /// Arrête l'échange en cours avant de changer d'arbre.
  Future<void> stop() async {
    _timer?.cancel();
    await _running;
    _detach();
  }

  void _detach() {
    _timer?.cancel();
    _fresh = _moving = false;
    _pictured = null;
    arriving = {};
    checked = null;
    _from.clear();
    _path = null;
    _set = {};
    _remote = _cache = null;
    _base = _common = const [];
    _known.clear();
    _stamps.clear();
    disputes = const [];
    problem = null;
    state = ShareState.off;
    TreeEdit.suffix = '';
  }

  /// À l'ouverture d'un arbre : reprend le partage s'il en a un.
  Future<void> attach() async {
    await stop();
    final path = st.path, set = path == null ? null : _all[path];
    // Un arbre d'une version plus récente ne s'échange pas : il serait réécrit.
    if (set is! Map || support == null || st.locked) return notifyListeners();
    _path = path;
    _set = set.cast<String, dynamic>();
    _remote = Directory(_set['dossier'] as String);
    _cache = _cacheOf(_set['id'] as String, _set['coffre'] as String? ?? device);
    TreeEdit.suffix = device;
    try {
      _base = parseGedcom(decodeGedcom(await File(p.join(_cache!.path, _origin)).readAsBytes()));
      for (final f in Directory(p.join(_cache!.path, _logs)).listSync().whereType<File>()) {
        final d = _deviceOf(f.path);
        if (d == null) continue;
        final text = utf8.decode(await f.readAsBytes(), allowMalformed: true), l = _known[d] = readLog(d, text);
        // Une coupure a laissé une ligne incomplète : la suivante s'y collerait.
        final whole = [for (final e in l) '${e.toLine()}\n'].join();
        if (text.isNotEmpty && (!text.endsWith('\n') || '\n'.allMatches(text).length != l.length)) await writeTextSafely(f.path, whole);
      }
      // Ce que contenait l'arbre à son dernier enregistrement. Tout écart vient
      // d'ici : une fermeture brusque, ou un autre logiciel.
      final seen = ((_set['vu'] as Map?) ?? const {}).cast<String, int>();
      if (seen.entries.any((e) => (_known[e.key]?.length ?? 0) < e.value)) throw const FormatException();
      final had = [for (final l in _known.entries) ...l.value.take(seen[l.key] ?? 0)];
      _common = replay(_base, had).roots;
      if (_set['regles'] != mergeRules) {
        // L'arbre vient peut-être d'une version qui réunissait autrement. Sans
        // cela, l'écart passerait pour un choix fait ici et s'imposerait aux autres.
        final before = replay(_base, had, rules: 1).roots, now = st.tree.roots;
        if (changesBetween(before, now).length < changesBetween(_common, now).length) {
          _common = before;
          _fresh = _moving = true;
        }
      }
      state = ShareState.ready;
    } catch (_) {
      state = ShareState.broken;
      problem = tr('Les données de partage de cet appareil sont abîmées. Votre arbre est intact : arrêtez le partage ici, puis rejoignez-le de nouveau.', 'The sharing data on this device is damaged. Your tree is intact: stop sharing here, then join again.');
    }
    _timer = Timer.periodic(const Duration(seconds: 6), (_) => sync());
    notifyListeners();
  }

  static String? _deviceOf(String path) => RegExp(r'^([a-z0-9]{4})\.jsonl$').firstMatch(p.basename(path))?[1];
  Map<String, int> get _vector => {for (final l in _known.entries) l.key: l.value.length};

  /// À appeler une fois l'arbre écrit sur le disque, avec ce qui était connu avant.
  Map<String, int> get mark => _vector;
  void saved(Map<String, int> mark) {
    if (state == ShareState.off || state == ShareState.broken) return;
    final ruled = _moving || _set['regles'] == mergeRules;
    if (ruled && mapEquals(mark, (_set['vu'] as Map?)?.cast<String, int>())) return;
    _set['vu'] = mark;
    if (!_moving) _set['regles'] = mergeRules;
    _keep();
  }

  Future<void> sync() {
    final now = _running;
    if (now != null) return now;
    return _running = _sync().whenComplete(() => _running = null);
  }

  Future<void> _sync() async {
    if (!st.isOpen || _path == null || st.path != _path || state == ShareState.broken) return;
    final before = (state, disputes.length, _vector.length, arriving.length);
    try {
      await _note();
      if (!File(p.join(_remote!.path, _card)).existsSync()) {
        state = ShareState.away;
      } else {
        await _send();
        final news = await _fetch();
        if (news) _fresh = true;
        if (_fresh) held() ? state = ShareState.waiting : await _receive();
        if (!_fresh) state = ShareState.ready;
        checked = DateTime.now();
        // Lister un gros dossier d'images toutes les six secondes ne sert à rien.
        final last = _pictured;
        if (last == null || !identical(last.$1, st.tree) || DateTime.now().difference(last.$2).inSeconds > 45) {
          final of = st.tree;
          await _swapPictures();
          _pictured = (of, DateTime.now());
        }
      }
      problem = null;
    } on FileSystemException catch (e) {
      state = ShareState.away;
      problem = e.osError?.message ?? e.message;
    }
    if (before != (state, disputes.length, _vector.length, arriving.length)) notifyListeners();
  }

  bool _fresh = false;

  /// L'arbre d'ici n'est pas encore passé aux règles actuelles.
  bool _moving = false;
  (FamilyTree, DateTime)? _pictured;
  final Set<String> _from = {};

  /// Écrit ici ce qui a changé depuis la dernière fois.
  Future<void> _note() async {
    final now = st.tree.roots;
    if (identical(now, _common)) return;
    final changes = changesBetween(_common, now);
    if (changes.isEmpty) {
      _common = now;
      return;
    }
    final mine = _known[device] ??= [];
    final e = Entry(
        device: device, n: mine.length + 1, turn: _known.values.expand((l) => l).fold(0, (m, x) => max(m, x.turn)) + 1, //
        seen: {..._vector}..remove(device), at: DateTime.now(), by: name, label: st.undoLabel ?? '', changes: changes);
    // Relu tel que les autres le liront, pour ne jamais diverger d'eux.
    final line = e.toLine(), again = Entry.fromLine(device, line)!;
    await File(p.join(_cache!.path, _logs, '$device.jsonl')).writeAsString('$line\n', mode: FileMode.append, flush: true);
    mine.add(again);
    _common = now;
    disputes = [for (final d in disputes) if (_still(d)) d];
  }

  bool _still(Dispute d) {
    final r = st.tree.record(d.id);
    bool has(GedNode n) => r?.children.any((c) => flat(c) == flat(n)) ?? false;
    return has(d.first) && has(d.second);
  }

  /// Le journal d'ici, entier, chaque fois que le dossier en a moins.
  Future<void> _send() async {
    final here = File(p.join(_cache!.path, _logs, '$device.jsonl')), there = File(p.join(_remote!.path, _logs, '$device.jsonl'));
    if (!here.existsSync()) return;
    final want = await here.length();
    final has = there.existsSync() ? await there.length() : 0;
    if (has == want) return;
    if (has > want) return _part(await there.readAsString());
    await there.parent.create(recursive: true);
    await there.writeAsBytes(await here.readAsBytes(), flush: true);
  }

  /// Un autre ordinateur écrit sous le même nom que celui-ci, par exemple après
  /// une copie complète du disque : celui-ci prend une nouvelle identité.
  Future<void> _part(String text) async {
    final old = device, theirs = readLog(old, text), mine = _known[old]!;
    if (theirs.length < mine.length) return;
    var same = 0;
    while (same < mine.length && mine[same].toLine() == theirs[same].toLine()) {
      same++;
    }
    _known[old] = mine.sublist(0, same);
    await writeTextSafely(p.join(_cache!.path, _logs, '$old.jsonl'), [for (final e in _known[old]!) '${e.toLine()}\n'].join());
    _set
      ..['coffre'] ??= old
      ..['appareil'] = _word(4)
      ..['vu'] = _vector;
    TreeEdit.suffix = device;
    _keep();
    _common = replay(_base, _known.values.expand((l) => l)).roots;
    await _note();
    await _send();
  }

  Future<bool> _fetch() async {
    var news = false;
    final late = <String>{};
    final dir = Directory(p.join(_remote!.path, _logs));
    if (!dir.existsSync()) return false;
    await for (final f in dir.list()) {
      final d = f is File ? _deviceOf(f.path) : null;
      if (d == null || d == device) continue;
      final s = await f.stat(), stamp = (s.size, s.modified);
      if (_stamps[d] == stamp) continue;
      final String text;
      try {
        text = utf8.decode(await (f as File).readAsBytes(), allowMalformed: true);
      } on FileSystemException {
        // Annoncé par le service, mais pas encore téléchargé : on y reviendra.
        late.add(d);
        continue;
      }
      final l = readLog(d, text), old = _known[d] ?? const <Entry>[];
      if (l.any((e) => e.rules > mergeRules)) throw FileSystemException(newerText);
      // La taille et la date arrivent parfois avant le contenu. Un journal
      // incomplet n'est donc pas tenu pour lu : il le sera au prochain passage.
      final whole = l.isNotEmpty && l.length >= old.length && text.split('\n').where((x) => x.trim().isNotEmpty).length == l.length;
      whole ? _stamps[d] = stamp : late.add(d);
      // Un journal ne fait que s'allonger : plus court, il est en cours d'arrivée.
      if (l.length <= old.length || (old.isNotEmpty && l[old.length - 1].toLine() != old.last.toLine())) continue;
      await writeTextSafely(p.join(_cache!.path, _logs, '$d.jsonl'), [for (final e in l) '${e.toLine()}\n'].join());
      _known[d] = l;
      _from.add(l.last.by);
      news = true;
    }
    arriving = late;
    return news;
  }

  /// Appareils dont le journal est annoncé mais pas encore arrivé en entier.
  Set<String> arriving = {};

  /// Dernier passage réussi dans le dossier commun.
  DateTime? checked;

  Set<String> _told = {};
  Future<void> _receive() async {
    // Une modification faite pendant la lecture est notée avant de recevoir.
    await _note();
    if (held()) {
      state = ShareState.waiting;
      return;
    }
    final r = replay(_base, _known.values.expand((l) => l));
    final changes = changesBetween(st.tree.roots, r.roots);
    _fresh = _moving = false;
    disputes = r.disputes;
    if (changes.isEmpty) {
      _common = st.tree.roots;
      return st.keepSaved();
    }
    if (!st.receive(r.roots, changes)) return;
    _common = st.tree.roots;
    final from = _from.join(', ');
    _from.clear();
    final spared = {for (final e in r.spared) '${e.device}${e.n}'}.difference(_told);
    _told = {..._told, ...spared};
    arrived.value = null;
    arrived.value = [
      tr('${count(changes.length, 'fiche mise à jour', 'fiches mises à jour')} depuis $from.', '${count(changes.length, 'record', 'records')} updated from $from.'),
      if (spared.isNotEmpty) tr('Une suppression a été annulée : la fiche venait d’être modifiée sur un autre appareil.', 'A deletion was undone: the record had just been changed on another device.'),
    ].join(' ');
  }

  // --------------------------------------------------------------------- images

  /// Copie des deux côtés les images qui y manquent. Aucune n'est jamais effacée.
  Future<void> _swapPictures() async {
    final here = Directory(p.join(p.dirname(_path!), AppState.mediaFolder(_path!))), there = Directory(p.join(_remote!.path, _pictures));
    Future<Map<String, int>> list(Directory d) async => {
          if (d.existsSync())
            await for (final f in d.list())
              if (f is File && !p.basename(f.path).startsWith('.') && !f.path.endsWith('.part')) p.basename(f.path): (await f.stat()).size
        };
    final a = await list(here), b = await list(there);
    var came = false;
    Future<void> bring(String name, Directory from, Directory to) async {
      await to.create(recursive: true);
      final part = File(p.join(to.path, '$name.part'));
      await copyPlain(File(p.join(from.path, name)), part.path);
      await part.rename(p.join(to.path, name));
    }

    for (final n in a.keys) {
      if (!b.containsKey(n)) await bring(n, here, there);
    }
    for (final e in b.entries) {
      // Vide : le service n'a pas encore fini de l'apporter.
      if (a.containsKey(e.key) || e.value == 0) continue;
      await bring(e.key, there, here);
      came = true;
    }
    if (came) st.picturesCame();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

// ------------------------------------------------------------- services de stockage

enum Cloud { icloud, onedrive, google, dropbox, other }

extension CloudInfo on Cloud {
  String get label => switch (this) { Cloud.icloud => 'iCloud Drive', Cloud.onedrive => 'OneDrive', Cloud.google => 'Google Drive', Cloud.dropbox => 'Dropbox', Cloud.other => tr('Autre service', 'Another service') };
}

/// Les dossiers de stockage installés sur cet ordinateur.
List<(Cloud, Directory)> cloudFolders({Map<String, String>? env, String? system}) {
  final e = env ?? Platform.environment, os = system ?? Platform.operatingSystem, home = e['HOME'] ?? e['USERPROFILE'] ?? '';
  final out = <(Cloud, Directory)>[];
  void add(Cloud c, String? path) {
    if (path == null || path.isEmpty) return;
    final d = Directory(path);
    try {
      if (d.existsSync() && !out.any((o) => p.equals(o.$2.path, path))) out.add((c, d));
    } on FileSystemException {
      // Un disque débranché ne se compte pas.
    }
  }

  if (home.isEmpty) return out;
  void drive(String root) {
    for (final n in ['Mon Drive', 'My Drive']) {
      add(Cloud.google, p.join(root, n));
    }
  }

  if (os == 'macos') {
    add(Cloud.icloud, p.join(home, 'Library', 'Mobile Documents', 'com~apple~CloudDocs'));
    try {
      for (final d in Directory(p.join(home, 'Library', 'CloudStorage')).listSync().whereType<Directory>()) {
        final n = p.basename(d.path);
        if (n.startsWith('OneDrive') && !n.contains('SharedLibraries')) add(Cloud.onedrive, d.path);
        if (n.startsWith('GoogleDrive')) drive(d.path);
        if (n.startsWith('Dropbox')) add(Cloud.dropbox, d.path);
      }
    } on FileSystemException {
      // Aucun service installé.
    }
  }
  if (os == 'windows') {
    add(Cloud.onedrive, e['OneDrive'] ?? e['OneDriveConsumer']);
    add(Cloud.icloud, p.join(home, 'iCloudDrive'));
    for (final l in ['G', 'H', 'I']) {
      drive('$l:\\');
    }
    drive(home);
  }
  if (os == 'linux') add(Cloud.other, p.join(home, 'Nextcloud'));
  add(Cloud.dropbox, p.join(home, 'Dropbox'));
  return out;
}

/// Les arbres déjà partagés dans ces dossiers.
Future<List<(Cloud, SharedPlace)>> sharedTrees(List<(Cloud, Directory)> clouds) async {
  final out = <(Cloud, SharedPlace)>[];
  for (final (c, d) in clouds) {
    final box = Directory(p.join(d.path, 'Filiation'));
    try {
      if (!box.existsSync()) continue;
      for (final x in box.listSync().whereType<Directory>()) {
        final s = await SharedPlace.read(x);
        if (s != null) out.add((c, s));
      }
    } on FileSystemException {
      continue;
    }
  }
  return out;
}
