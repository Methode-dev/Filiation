import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../gedcom/node.dart';
import '../i18n.dart';
import '../model/checks.dart';
import '../model/compare.dart';
import '../model/gazetteer.dart';
import '../model/kinship.dart';
import '../model/search.dart';
import '../model/tree.dart';
import '../update.dart';

enum ViewKind { thread, up, down, hourglass, relations, wheel, time, map, list, frame, checks }

extension ViewInfo on ViewKind {
  String get label => switch (this) {
        ViewKind.thread => tr('Fil', 'Thread'),
        ViewKind.up => tr('Ascendance', 'Ancestors'),
        ViewKind.down => tr('Descendance', 'Descendants'),
        ViewKind.hourglass => tr('Sablier', 'Hourglass'),
        ViewKind.relations => tr('Relationnel', 'Relations'),
        ViewKind.wheel => tr('Roue', 'Wheel'),
        ViewKind.time => tr('Temporel', 'Timeline'),
        ViewKind.map => tr('Carte', 'Map'),
        ViewKind.list => tr('Liste', 'List'),
        ViewKind.frame => tr('Cadre', 'Frame'),
        ViewKind.checks => tr('Anomalies', 'Anomalies'),
      };

  /// Bornes du réglage de générations ; null quand il n'a pas de sens.
  (int, int)? get depthRange => switch (this) {
        ViewKind.up || ViewKind.down || ViewKind.hourglass || ViewKind.time => (1, 30),
        ViewKind.wheel => (2, 9),
        ViewKind.relations => (1, 4),
        ViewKind.frame => (3, 30),
        _ => null
      };
}

enum SaveStatus { saved, pending, failed, unsaved }

/// Réglages gardés entre deux ouvertures.
class Prefs {
  final File? file;
  Map<String, dynamic> data = {};
  Prefs(this.file) {
    try {
      if (file?.existsSync() ?? false) data = jsonDecode(file!.readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      data = {};
    }
  }
  List<String> get recents => [...?(data['recents'] as List?)?.cast<String>()];
  Map<String, dynamic> get _roots => (data['roots'] as Map?)?.cast<String, dynamic>() ?? {};
  String? rootFor(String path) => _roots[path] as String?;
  void setRoot(String path, String id) => set('roots', {..._roots, path: id});
  void opened(String path) => set('recents', [path, ...recents.where((r) => r != path)].take(8).toList());
  void forget(String path) => set('recents', recents.where((r) => r != path).toList());
  void set(String key, Object? value) {
    data[key] = value;
    try {
      file?.parent.createSync(recursive: true);
      file?.writeAsStringSync(jsonEncode(data));
    } on FileSystemException {
      // Des réglages perdus ne doivent pas gêner le travail.
    }
  }
}

const _mime = {
  'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'gif': 'image/gif', 'webp': 'image/webp', //
  'bmp': 'image/bmp', 'tif': 'image/tiff', 'tiff': 'image/tiff', 'pdf': 'application/pdf', 'txt': 'text/plain',
  'mp3': 'audio/mpeg', 'wav': 'audio/wav', 'mp4': 'video/mp4', 'mov': 'video/quicktime',
};

class AppState extends ChangeNotifier {
  final Prefs prefs;
  final updater = Updater();
  bool get checksUpdates => prefs.data['updates'] != false;
  void setChecksUpdates(bool v) => prefs.set('updates', v);
  AppState(this.prefs) {
    isFrench = (prefs.data['lang'] as String? ?? Platform.localeName).startsWith('fr');
  }

  FamilyTree? _tree;
  FamilyTree get tree => _tree!;
  bool get isOpen => _tree != null;
  String? path;
  bool isExample = false;

  ViewKind view = ViewKind.thread;
  final Map<ViewKind, int> depths = {
    ViewKind.up: 4, ViewKind.down: 4, ViewKind.hourglass: 4, ViewKind.relations: 2, //
    ViewKind.wheel: 6, ViewKind.time: 6, ViewKind.frame: 9,
  };

  late Person root;
  Person? selected;
  final List<String> _centers = [];

  /// Personnes mises en avant (un nom, un métier, un lieu…), avec le motif.
  Set<Person> highlight = {};
  String? highlightLabel;

  /// Le filtre commun ; ses résultats deviennent la mise en avant.
  PeopleFilter filter = PeopleFilter();

  /// Résultat du filtre, ou nul sans filtre. Les statistiques portent sur lui.
  Set<Person>? matching;

  /// Barre des statistiques choisie, à l'intérieur du filtre.
  String? bar;

  void _runFilter() {
    matching = filter.isEmpty ? null : index.filter(filter, lineOf: lineOf, direct: kinship.rootAncestors.containsKey);
    bar = null;
    highlight = matching ?? {};
    highlightLabel = matching == null ? null : _filterLabel;
  }

  String get _filterLabel => filter.describe([for (final l in lines) l.head.name]);

  void applyFilter() {
    _runFilter();
    notifyListeners();
  }

  /// Met une barre en avant sans perdre le filtre ; la même barre la retire.
  void toggleBar(String key, String label, Iterable<Person> who) {
    if (bar == key) return applyFilter();
    bar = key;
    highlight = who.toSet();
    highlightLabel = [if (!filter.isEmpty) _filterLabel, label].join(', ');
    notifyListeners();
  }

  void clearFilter() {
    filter = PeopleFilter();
    applyFilter();
  }

  Map<Person, BigInt> sosa = {};

  /// « 12 » ou « sosa 12 » mène droit à l'ancêtre de ce numéro.
  Person? bySosa(String q) {
    final m = RegExp(r'^(?:sosa|n°|#)?\s*(\d+)$', caseSensitive: false).firstMatch(q.trim());
    if (m == null) return null;
    var n = BigInt.parse(m[1]!);
    if (n < BigInt.one || n.bitLength > 200) return null;
    Person? p = root;
    for (var i = n.bitLength - 2; i >= 0 && p != null; i--) {
      p = (n >> i).isEven ? p.father : p.mother;
    }
    return p;
  }

  late Kinship kinship;
  late List<Lineage> lines;
  final Map<Person, int> lineOf = {};
  List<Person> threadPath = const [];
  SearchIndex? _index;
  SearchIndex get index => _index ??= SearchIndex(tree);
  List<Issue>? _issues;
  List<Issue> get issues => _issues ??= checkTree(tree);

  /// Constats que l'utilisateur a relus et acceptés, gardés par fichier.
  Set<String> get accepted => {...?((prefs.data['accepted'] as Map?)?[path ?? ''] as List?)?.cast<String>()};
  void accept(Issue i, bool yes) {
    final a = accepted;
    yes ? a.add(i.key) : a.remove(i.key);
    prefs.set('accepted', {...?(prefs.data['accepted'] as Map?)?.cast<String, dynamic>(), path ?? '': a.toList()});
    notifyListeners();
  }

  void acceptAll(Iterable<Issue> list) {
    prefs.set('accepted', {...?(prefs.data['accepted'] as Map?)?.cast<String, dynamic>(), path ?? '': {...accepted, for (final i in list) i.key}.toList()});
    notifyListeners();
  }

  int get openIssues {
    final a = accepted;
    return issues.where((i) => i.rule.serious && !a.contains(i.key)).length;
  }

  Gazetteer? gazetteer;
  int revision = 0; // change avec l'arbre ou le centre : les dessins se recalculent

  Future<void> loadGazetteer() async {
    if (gazetteer != null) return;
    gazetteer = await Gazetteer.load();
    revision++;
    notifyListeners();
  }

  // ---------------------------------------------------------------- ouverture

  void _show(FamilyTree t, {String? rootId}) {
    _tree = t;
    _undo.clear();
    _redo.clear();
    _centers.clear();
    selected = null;
    highlight = {};
    highlightLabel = null;
    matching = null;
    bar = null;
    filter = PeopleFilter();
    root = t.persons[rootId] ?? defaultRoot(t) ?? (throw GedcomFormatException(tr('Ce fichier ne contient personne.', 'This file contains nobody.')));
    view = ViewKind.thread;
    _refresh();
  }

  Future<void> open(String file) async {
    await flush();
    final bytes = await File(file).readAsBytes();
    final t = await compute(_parse, bytes);
    final keep = (path, isExample);
    path = file;
    isExample = false;
    try {
      _show(FamilyTree(t), rootId: prefs.rootFor(file));
    } catch (_) {
      path = keep.$1;
      isExample = keep.$2;
      rethrow;
    }
    _backedUp = false;
    _stamp = _modified();
    _base = _tree;
    changedOutside = false;
    status = SaveStatus.saved;
    prefs.opened(file);
    notifyListeners();
  }

  static List<GedNode> _parse(Uint8List b) => parseGedcom(decodeGedcom(b));

  Future<void> openExample() async {
    await flush();
    final t = FamilyTree(parseGedcom(await rootBundle.loadString('assets/exemple.ged')));
    path = null;
    _base = null;
    changedOutside = false;
    isExample = true;
    status = SaveStatus.unsaved;
    _show(t, rootId: 'I1');
  }

  Future<void> create(String file, void Function(TreeEdit e) first) async {
    await flush();
    path = file;
    isExample = false;
    _backedUp = true;
    _base = null;
    changedOutside = false;
    _stamp = null;
    _show(FamilyTree.empty().edit(first));
    selected = root;
    prefs.opened(file);
    await _save();
    notifyListeners();
  }

  Future<void> close() async {
    await flush();
    _tree = null;
    path = null;
    notifyListeners();
  }

  // ------------------------------------------------------------- modification

  final List<(String, FamilyTree)> _undo = [], _redo = [];
  String? get undoLabel => _undo.lastOrNull?.$1;
  String? get redoLabel => _redo.lastOrNull?.$1;

  void edit(String label, void Function(TreeEdit e) change) {
    final next = tree.edit(change);
    if (next.persons.isEmpty) return;
    _undo.add((label, tree));
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
    _swap(next);
  }

  void undo() {
    if (_undo.isEmpty) return;
    final (l, t) = _undo.removeLast();
    _redo.add((l, tree));
    _swap(t);
  }

  void redo() {
    if (_redo.isEmpty) return;
    final (l, t) = _redo.removeLast();
    _undo.add((l, tree));
    _swap(t);
  }

  void _swap(FamilyTree t) {
    _tree = t;
    root = t.persons[root.id] ?? defaultRoot(t)!;
    selected = t.persons[selected?.id];
    highlight = {for (final p in highlight) t.persons[p.id]}.nonNulls.toSet();
    _refresh();
    if (path == null) return;
    status = SaveStatus.pending;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 900), _save);
  }

  void _refresh() {
    kinship = Kinship(root);
    lines = lineages(root);
    sosa = sosaNumbers(root);
    lineOf.clear();
    for (final l in lines) {
      for (final p in l.members) {
        lineOf[p] = l.index;
      }
    }
    _index = null;
    _issues = null;
    _thread();
    if (!filter.isEmpty) {
      if (filter.line != null && filter.line! >= lines.length) filter.line = null;
      _runFilter();
    } else if (bar != null) {
      _runFilter(); // la barre portait sur l'arbre d'avant
    }
    revision++;
    notifyListeners();
  }

  void _thread() => threadPath = selected == null || selected == root ? const [] : kinship.path(selected!);

  // -------------------------------------------------------------- navigation

  void select(Person? p) {
    if (selected == p) return;
    selected = p;
    _thread();
    notifyListeners();
  }

  void center(Person p, {bool remember = true}) {
    if (p == root) return;
    if (remember) _centers.add(root.id);
    root = p;
    if (path != null) prefs.setRoot(path!, p.id);
    _refresh();
  }

  bool get canGoBack => _centers.any(tree.persons.containsKey);
  void centerBack() {
    while (_centers.isNotEmpty) {
      final p = tree.persons[_centers.removeLast()];
      if (p != null) return center(p, remember: false);
    }
  }

  void show(ViewKind v) {
    view = v;
    notifyListeners();
  }

  int get depth => depths[view] ?? 30;
  void setDepth(int d) {
    final r = view.depthRange!;
    depths[view] = d.clamp(r.$1, r.$2);
    revision++;
    notifyListeners();
  }

  void emphasize(String? label, Iterable<Person> who) {
    filter = PeopleFilter();
    matching = null;
    bar = null;
    highlightLabel = label;
    highlight = label == null ? {} : who.toSet();
    notifyListeners();
  }

  void setLanguage(bool french) {
    isFrench = french;
    prefs.set('lang', french ? 'fr' : 'en');
    if (isOpen) {
      // Les libellés sont gardés en cache dans les fiches : on les refait.
      _swapQuietly();
    }
    notifyListeners();
  }

  void _swapQuietly() {
    final t = FamilyTree(tree.roots);
    _tree = t;
    root = t.persons[root.id]!;
    selected = t.persons[selected?.id];
    highlight = {};
    highlightLabel = null;
    matching = null;
    bar = null;
    filter = PeopleFilter();
    _refresh();
  }

  void touch() => notifyListeners();

  // ---------------------------------------------------------- enregistrement

  SaveStatus status = SaveStatus.unsaved;
  String? saveError;
  Timer? _timer;
  bool _backedUp = false;
  DateTime? _stamp;

  /// Dernière version commune avec le disque ; sert à savoir qui a changé quoi.
  FamilyTree? _base;
  FamilyTree? get base => _base;

  /// Le fichier a été modifié par un autre logiciel depuis la dernière lecture.
  bool changedOutside = false;
  Future<void>? _saving;

  DateTime? _modified() {
    final f = File(path!);
    return f.existsSync() ? f.lastModifiedSync() : null;
  }

  /// À appeler au retour dans la fenêtre.
  void checkDisk() {
    if (!isOpen || path == null || _saving != null) return;
    final now = _modified(), other = now != null && _stamp != null && now != _stamp;
    if (other == changedOutside) return;
    changedOutside = other;
    notifyListeners();
  }

  /// Relit le fichier sans changer de vue ni de personne centrale.
  Future<void> reload() async {
    final keep = (view, root.id, selected?.id);
    await open(path!);
    final r = tree.persons[keep.$2];
    if (r != null) center(r, remember: false);
    view = keep.$1;
    select(tree.persons[keep.$3]);
    notifyListeners();
  }

  DateTime? _readAt;
  Future<FamilyTree> readOther(String file) async {
    _readAt = File(file).lastModifiedSync();
    final t = FamilyTree(await compute(_parse, await File(file).readAsBytes()));
    if (t.persons.isEmpty) throw GedcomFormatException(tr('Ce fichier ne contient personne.', 'This file contains nobody.'));
    return t;
  }

  /// Fusionne [file] dans l'arbre ouvert, en une seule modification annulable.
  Future<void> mergeFrom(Comparison c, String file) async {
    final same = path != null && p.equals(file, path!);
    final from = p.dirname(file), to = path == null ? null : p.dirname(path!);
    final copies = <String, String>{};
    // Les médias désignés depuis un autre dossier sont copiés à côté de l'arbre.
    String media(String f) {
      final norm = f.replaceAll('\\', '/');
      if (to == null || p.equals(from, to) || norm.contains('://')) return f;
      final src = [if (p.isAbsolute(norm)) norm, p.join(from, norm), p.join(from, mediaFolder(file), norm.split('/').last)].where((x) => File(x).existsSync()).firstOrNull;
      if (src == null || p.isAbsolute(norm)) return f;
      final folder = mediaFolder(path!), known = copies[src];
      if (known != null) return '$folder/${p.basename(known)}';
      var name = p.basename(src);
      for (var i = 2; copies.containsValue(p.join(to, folder, name)) || File(p.join(to, folder, name)).existsSync(); i++) {
        name = '${p.basenameWithoutExtension(src)} $i${p.extension(src)}';
      }
      copies[src] = p.join(to, folder, name);
      return '$folder/$name';
    }

    if (same) {
      // La version de l'autre logiciel est mise de côté avant d'être réécrite.
      _stamp = _readAt;
      _backedUp = false;
      changedOutside = false;
    }
    edit(tr('Fusion avec ${p.basename(file)}', 'Merge with ${p.basename(file)}'), (e) => c.applyTo(e, media: media));
    for (final x in copies.entries) {
      await Directory(p.dirname(x.value)).create(recursive: true);
      await File(x.key).copy(x.value);
    }
    _found.clear();
    notifyListeners();
  }

  Future<void> flush() async {
    if ((_timer?.isActive ?? false) || (isOpen && status == SaveStatus.failed)) {
      _timer?.cancel();
      await _save();
    }
    await _saving;
  }

  Future<void> _save() async {
    await _saving;
    final job = _write();
    _saving = job;
    await job;
    if (_saving == job) _saving = null;
  }

  Future<void> _write() async {
    final target = path!;
    try {
      if (_stamp != null && _modified() != _stamp) {
        changedOutside = _modified() != null;
        throw FileSystemException(tr('Le fichier a été modifié par un autre logiciel.',
            'The file was changed by another program.'));
      }
      if (!_backedUp && File(target).existsSync()) {
        // Première modification de la séance : l'original est mis de côté.
        final d = DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ').replaceAll(':', 'h');
        final dir = Directory(p.join(p.dirname(target), '${p.basenameWithoutExtension(target)} - sauvegardes'));
        await dir.create();
        await File(target).copy(p.join(dir.path, '${p.basenameWithoutExtension(target)} $d.ged'));
        _backedUp = true;
      }
      final written = tree;
      await writeTree(written, target);
      _base = written;
      _stamp = _modified();
      status = SaveStatus.saved;
      saveError = null;
    } on FileSystemException catch (e) {
      status = SaveStatus.failed;
      saveError = e.message;
    }
    notifyListeners();
  }

  /// Écrit à côté puis remplace : une coupure ne laisse jamais un fichier tronqué.
  static Future<void> writeTree(FamilyTree t, String target) async {
    final roots = [...t.roots];
    if (!isVersion7(roots)) {
      final head = roots[0] = roots[0].clone();
      head.setText('CHAR', 'UTF-8');
    }
    final tmp = File('$target.tmp');
    await tmp.writeAsString(writeGedcom(roots), flush: true);
    await tmp.rename(target);
  }

  Future<void> saveAs(String file) async {
    _timer?.cancel();
    final from = path;
    if (from != null && p.dirname(from) != p.dirname(file)) {
      // Les médias suivent la copie.
      final src = Directory(p.join(p.dirname(from), mediaFolder(from)));
      if (src.existsSync()) {
        final dst = Directory(p.join(p.dirname(file), mediaFolder(from)));
        await dst.create(recursive: true);
        for (final f in src.listSync().whereType<File>()) {
          await f.copy(p.join(dst.path, p.basename(f.path)));
        }
      }
    }
    path = file;
    isExample = false;
    _stamp = null;
    changedOutside = false;
    _backedUp = false;
    prefs.opened(file);
    prefs.setRoot(file, root.id);
    await _save();
  }

  // ------------------------------------------------------------------ médias

  static String mediaFolder(String ged) => '${p.basenameWithoutExtension(ged)} - médias';

  /// Chemin réel d'un média ; les fichiers venus d'un autre ordinateur sont
  /// cherchés à côté du GEDCOM.
  final Map<String, String?> _found = {};
  String? mediaPath(Media m) => _found.putIfAbsent(m.file, () {
        var norm = m.file.replaceAll('\\', '/');
        if (norm.startsWith('file:')) norm = Uri.parse(norm).toFilePath().replaceAll('\\', '/');
        if (isVersion7(tree.roots)) norm = Uri.decodeFull(norm);
        if (path == null) return File(norm).existsSync() ? norm : null;
        final dir = p.dirname(path!), base = norm.split('/').last;
        for (final c in [
          if (p.isAbsolute(norm)) norm,
          p.join(dir, norm),
          p.join(dir, mediaFolder(path!), base),
          p.join(dir, 'media', base),
          p.join(dir, 'medias', base),
          p.join(dir, base),
        ]) {
          if (File(c).existsSync()) return c;
        }
        return null;
      });

  /// Portrait d'une personne : sa première image lisible.
  String? portrait(Person who) {
    for (final m in who.media) {
      if (m.isImage) {
        final f = mediaPath(m);
        if (f != null) return f;
      }
    }
    return null;
  }

  Future<void> addMedia(String ownerId, List<String> files) async {
    final folder = mediaFolder(path!);
    final dir = Directory(p.join(p.dirname(path!), folder));
    await dir.create(recursive: true);
    final names = <String>[];
    for (final f in files) {
      var name = p.basename(f);
      for (var i = 2; File(p.join(dir.path, name)).existsSync(); i++) {
        name = '${p.basenameWithoutExtension(f)} $i${p.extension(f)}';
      }
      await File(f).copy(p.join(dir.path, name));
      names.add(name);
    }
    _found.clear();
    final v7 = isVersion7(tree.roots);
    edit(tr('Ajout de médias', 'Add media'), (e) {
      for (final name in names) {
        final id = e.create('OBJE');
        final link = '$folder/$name';
        final file = e.rec(id).add('FILE', v7 ? Uri.encodeFull(link) : link);
        final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
        file.add('FORM', v7 ? _mime[ext] ?? 'application/octet-stream' : ext);
        file.add('TITL', p.basenameWithoutExtension(name));
        e.rec(ownerId).add('OBJE', '@$id@');
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    updater.dispose();
    super.dispose();
  }
}
