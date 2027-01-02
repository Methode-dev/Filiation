import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../gedcom/format.dart';
import '../gedcom/node.dart';
import '../gedcom/store.dart';
import '../i18n.dart';
import '../import/foreign.dart';
import '../model/checks.dart';
import '../model/compare.dart';
import '../model/conditions.dart';
import '../model/gazetteer.dart';
import '../model/kinship.dart';
import '../model/search.dart';
import '../model/tree.dart';
import '../share/ledger.dart' show RecordChange, patched;
import '../share/sync.dart';
import '../assistant/assistant.dart';
import '../update.dart';
import 'arrangement.dart';
import 'context_book.dart';
import 'look.dart';
import 'notepad.dart';
import 'theme.dart';

/// Les volets du journal.
enum JournalPart { searches, strengthen, registers }

extension JournalPartInfo on JournalPart {
  String get label => switch (this) { JournalPart.searches => tr('Recherches', 'Research'), JournalPart.strengthen => tr('À consolider', 'To strengthen'), JournalPart.registers => tr('Registres', 'Registers') };
}

enum ViewKind { thread, up, down, hourglass, relations, wheel, time, map, list, frame, checks, journal, trip }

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
        ViewKind.journal => tr('Journal', 'Journal'),
        ViewKind.trip => tr('Époques', 'Through time'),
      };

  /// Le dessin part de la personne centrale.
  bool get centred => !const {ViewKind.list, ViewKind.checks, ViewKind.journal}.contains(this);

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
      try {
        file!.copySync('${file!.path}.abime'); // la prochaine écriture l'effacerait
      } on FileSystemException {
        // Illisible jusqu'au bout : rien à garder.
      }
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
      if (file != null) writeTextSafelySync(file!, jsonEncode(data));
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
  final notepad = Notepad();

  /// Les premiers gestes restent à montrer, dès qu'un arbre s'ouvre.
  bool greet = false;
  late final assistant = Assistant(this);
  late final share = Share(this);
  late final book = ContextBook(prefs.file);
  bool get checksUpdates => prefs.data['updates'] != false;
  /// Change la liste de l'accueil. Les fichiers eux-mêmes ne sont pas touchés.
  void setRecents(List<String> l) {
    prefs.set('recents', l);
    notifyListeners();
  }

  void setChecksUpdates(bool v) => prefs.set('updates', v);
  AppState(this.prefs) {
    _loadLooks();
    readSizes();
    isFrench = (prefs.data['lang'] as String? ?? Platform.localeName).startsWith('fr');
    addListener(() => notepad.follow(path));
  }

  // ------------------------------------------------------------------ thèmes

  final List<Look> _own = [];
  /// Celui par défaut d'abord.
  List<Look> get looks => [defaultLook, ...builtInLooks.where((l) => l != defaultLook), ..._own];

  /// Au tout premier lancement, le thème se choisit avant le reste. Fermer
  /// Filiation sans choisir repose la question la fois suivante.
  bool get mustChooseLook => prefs.data['theme'] == _toChoose;
  static const _toChoose = 'a-choisir';
  Directory? get _lookFolder => prefs.file == null ? null : Directory(p.join(prefs.file!.parent.path, 'themes'));

  void _loadLooks() {
    // Avant la 0.9.2, « Laine » s'appliquait sans être noté : ceux qui l'ont le gardent.
    if (prefs.file != null && prefs.data['theme'] == null) prefs.set('theme', prefs.data.isEmpty ? _toChoose : 'fil');
    try {
      for (final f in _lookFolder?.listSync().whereType<File>() ?? const <File>[]) {
        if (!f.path.endsWith('.json')) continue;
        try {
          _own.add(Look.parse(f.readAsStringSync(), 'perso:${p.basenameWithoutExtension(f.path)}'));
        } on FormatException {
          // Un fichier abîmé ne doit pas empêcher l'ouverture.
        }
      }
    } on FileSystemException {
      // Pas encore de thème personnel.
    }
    _own.sort((a, b) => fold(a.name).compareTo(fold(b.name)));
    C.look = _chosen;
  }

  // ------------------------------------------------ clair ou sombre, selon l'ordinateur

  /// Le réglage de l'ordinateur, suivi seulement si l'utilisateur le demande.
  bool systemDark = PlatformDispatcher.instance.platformBrightness == Brightness.dark;
  bool get autoLook => prefs.data['themeAuto'] == true;
  static String _slot(bool dark) => dark ? 'themeSombre' : 'themeClair';
  Look? _look(Object? id) => looks.where((l) => l.id == id).firstOrNull;

  /// Le thème choisi pour le mode clair ou pour le mode sombre.
  Look lookFor({required bool dark}) => _look(prefs.data[_slot(dark)]) ?? _look(dark ? 'nuit' : 'lin')!;
  Look get _chosen => autoLook ? lookFor(dark: systemDark) : _look(prefs.data['theme']) ?? defaultLook;

  /// L'ordinateur vient de changer de mode. [quiet] : avant le premier affichage.
  void followSystem(bool dark, {bool quiet = false}) {
    systemDark = dark;
    if (!autoLook || C.look.id == _chosen.id) return;
    quiet ? C.look = _chosen : tryLook(_chosen);
  }

  /// Le thème affiché ne saute pas : il prend la place qui lui va en entrant
  /// dans le mode automatique, et reste en place en le quittant.
  void setAutoLook(bool on) {
    if (on && prefs.data[_slot(C.look.dark)] == null) prefs.set(_slot(C.look.dark), C.look.id);
    prefs.set('theme', C.look.id);
    prefs.set('themeAuto', on);
    tryLook(_chosen);
  }

  void setLookFor(Look l, {required bool dark}) {
    prefs.set(_slot(dark), l.id);
    tryLook(_chosen);
  }

  /// Montre un thème sans le retenir.
  void tryLook(Look l) {
    C.look = l;
    _redraw();
    notifyListeners();
    repaintEverything();
  }

  // ---------------------------------------------------------- taille du texte

  /// Propre à Filiation : sur un Mac, l'ordinateur ne transmet pas la sienne.
  double get textSize => ((prefs.data['texte'] as num?)?.toDouble() ?? 1).clamp(.9, 2);

  /// Celle des noms dans les dessins ; nulle, elle suit le texte.
  double? get ownNameSize => (prefs.data['noms'] as num?)?.toDouble().clamp(.9, 2);

  void setTextSize(double v) => _resize('texte', v);
  void setNameSize(double? v) => _resize('noms', v);
  void _resize(String key, double? v) {
    prefs.set(key, v);
    readSizes();
    _redraw();
    notifyListeners();
  }

  void readSizes() => drawingScale = ownNameSize ?? textSize;

  void setLook(Look l) {
    prefs.set('themeAuto', false);
    prefs.set('theme', l.id);
    tryLook(l);
  }

  /// Ajoute un thème et l'applique. Un thème du même nom est remplacé.
  Look importLook(String source) {
    final name = Look.parse(source, '').name;
    final key = fold(name).replaceAll(RegExp('[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
    final l = Look.parse(source, 'perso:${key.isEmpty ? 'theme' : key}');
    final dir = _lookFolder;
    if (dir != null) {
      dir.createSync(recursive: true);
      File(p.join(dir.path, '${l.id.substring(6)}.json')).writeAsStringSync(source);
    }
    _own
      ..removeWhere((x) => x.id == l.id)
      ..add(l)
      ..sort((a, b) => fold(a.name).compareTo(fold(b.name)));
    autoLook ? setLookFor(l, dark: l.dark) : setLook(l);
    return l;
  }

  void removeLook(Look l) {
    final f = _lookFolder == null ? null : File(p.join(_lookFolder!.path, '${l.id.substring(6)}.json'));
    if (f != null && f.existsSync()) f.deleteSync();
    _own.remove(l);
    for (final dark in [false, true]) {
      if (prefs.data[_slot(dark)] == l.id) prefs.set(_slot(dark), null);
    }
    if (C.look.id != l.id) return notifyListeners();
    autoLook ? tryLook(_chosen) : setLook(defaultLook);
  }

  // ------------------------------------------------------------- disposition

  Arrangement get arrangement => Arrangement.values.where((a) => a.name == prefs.data['disposition']).firstOrNull ?? Arrangement.fil;

  bool get _tabbed => arrangement == Arrangement.onglets;

  void setArrangement(Arrangement a) {
    if (a == arrangement) return;
    final seen = view, center = isOpen ? root : null, chosen = selected;
    prefs.set('disposition', a.name);
    cover = _home;
    if (center != null && a == Arrangement.onglets) {
      // La vue en cours reste devant ; les onglets gardés reviennent autour.
      _readTabs();
      root = center;
      selected = chosen;
      tab = _viewTab = tabs.first;
      cover = null;
      show(seen);
    } else if (center != null && path != null) {
      prefs.setRoot(path!, center.id); // le centre de l'onglet quitté devient celui de l'arbre
    }
    notifyListeners();
  }

  /// Ce qui recouvre les dessins : les proches, ou une fiche ; nul devant une vue.
  late Cover? cover = _home;

  /// Ce que la disposition montre d'abord.
  Cover? get _home => arrangement == Arrangement.volets ? Cover.near : null;

  void showCover(Cover c) {
    if (_tabbed) return c == Cover.data ? openPerson(shown) : _openNear();
    cover = c;
    notifyListeners();
  }

  /// Revient aux dessins ; la personne reste choisie.
  void uncover() {
    if (_tabbed) return leavePerson();
    cover = null;
    notifyListeners();
  }

  /// Une fiche, ou les proches, prend la place des dessins.
  bool get covered => cover != null;

  /// La vue affichée, nulle quand elle est recouverte.
  ViewKind? get front => covered ? null : view;

  /// La personne que montrent les volets : la choisie, sinon la centrale.
  Person get shown => selected ?? root;

  /// Retire le choix, là où il cache autre chose : la fiche du panneau. Les
  /// trois volets et une fiche en grand ont leur place, ils la gardent.
  void unpick() => arrangement == Arrangement.volets || arrangement == Arrangement.fil && cover == Cover.data ? null : select(null);

  // Onglets. Chacun a sa personne centrale, son choix et ses générations. Le
  // premier, « Fil », ne se ferme pas ; son centre est celui de l'arbre.

  List<WorkTab> tabs = [WorkTab.view(ViewKind.thread)];
  late WorkTab tab = tabs.first;

  /// La dernière vue, où l'on revient en quittant une fiche.
  late WorkTab _viewTab = tabs.first;

  /// La personne au centre de l'onglet [t].
  Person centerOf(WorkTab t) => t == tab ? root : tree.persons[t.root] ?? root;

  /// Les onglets n'ont pas tous le même centre : il faut dire lequel.
  bool get severalCenters => tabs.any((t) => t.centred && centerOf(t) != centerOf(tabs.first));

  Person get _mainRoot => _tabbed ? centerOf(tabs.first) : root;

  void _readTabs() {
    final all = (prefs.data['onglets'] as Map?)?[_treeKey];
    final read = all is Map && all['tous'] is List ? [for (final t in all['tous'] as List) WorkTab.read(t, tree)] : const <WorkTab?>[];
    final at = all is Map && all['devant'] is int ? all['devant'] as int : 0;
    final now = at >= 0 && at < read.length ? read[at] : null;
    final first = WorkTab.view(ViewKind.thread), seen = <String>{};
    tabs = [first, for (final t in read.nonNulls.skip(read.firstOrNull?.view == ViewKind.thread ? 1 : 0)) t];
    for (final t in tabs) {
      if (t == first || !tree.persons.containsKey(t.root)) t.root = root.id;
      final r = t.view?.depthRange;
      if (r != null) t.depth = (t.depth ?? depths[t.view] ?? r.$1).clamp(r.$1, r.$2);
    }
    if (read.firstOrNull?.view == ViewKind.thread) first.depth = read.first!.depth ?? first.depth;
    tabs.retainWhere((t) => seen.add(t.key));
    _past.clear();
    _enter(now != null && tabs.contains(now) ? now : first);
  }

  void _keepTabs() => prefs.set('onglets', {
        ...?(prefs.data['onglets'] as Map?)?.cast<String, dynamic>(),
        _treeKey: {'tous': [for (final t in tabs) t.toJson()], 'devant': tabs.indexOf(tab)}
      });

  /// Met [t] devant, sans refaire les calculs du centre. Vrai s'il a changé.
  bool _enter(WorkTab t) {
    tab = t;
    cover = t.cover;
    if (t.person == null) _viewTab = t;
    final v = t.view, d = t.depth;
    if (v != null) view = v;
    if (v != null && d != null && depths[v] != d) {
      depths[v] = d;
      revision++;
    }
    selected = tree.persons[t.person ?? t.picked];
    if (t.person != null && selected != null) _remember(selected!);
    final c = tree.persons[t.root]!, moved = c != root;
    root = c;
    return moved;
  }

  void goTab(WorkTab t) {
    if (tab.person == null) tab.picked = selected?.id;
    final before = root;
    if (_enter(t)) {
      _refresh(from: before);
    } else {
      _thread();
      notifyListeners();
    }
    _keepTabs();
  }

  void _openTab(WorkTab t, {Person? center}) {
    t.root = (center ?? root).id;
    t.depth = depths[t.view];
    tabs.insert(tabs.indexOf(tab) + 1, t);
    goTab(t);
  }

  /// La fiche dans son onglet : celui qu'elle a déjà, sinon un nouveau. Elle
  /// dit la parenté avec la personne centrale d'où l'on vient.
  void openPerson(Person p) {
    final t = tabs.where((t) => t.person == p.id).firstOrNull;
    if (t == null) return _openTab(WorkTab.person(p.id));
    t.root = root.id;
    goTab(t);
  }

  /// Le dessin en cours, dans un onglet dont [p] est le centre.
  void openTree(Person p) {
    final v = _viewTab.view, kind = v != null && v.centred ? v : ViewKind.thread;
    final t = tabs.where((t) => t.view == kind && centerOf(t) == p).firstOrNull;
    t != null ? goTab(t) : _openTab(WorkTab.view(kind), center: p);
  }

  void _openNear() {
    final who = shown.id, t = tabs.where((t) => t.near && centerOf(t) == root).firstOrNull;
    if (t != null && t == tab) return;
    if (t == null) return _openTab(WorkTab.near()..picked = who);
    t.picked = who;
    goTab(t);
  }

  void closeTab(WorkTab t) {
    final i = tabs.indexOf(t);
    if (i < 1) return;
    final next = tabs[i - 1];
    if (t == tab) goTab(next);
    tabs.remove(t);
    if (_viewTab == t) _viewTab = tabs.take(i).lastWhere((t) => t.person == null);
    _keepTabs();
    notifyListeners();
  }

  /// L'onglet voisin, en boucle : 1 pour le suivant, -1 pour le précédent.
  void turnTab(int by) => goTab(tabs[(tabs.indexOf(tab) + by) % tabs.length]);

  /// D'une fiche, revient à la dernière vue sans fermer l'onglet.
  void leavePerson() => tab.person == null ? null : goTab(_viewTab);

  /// L'arbre a changé : les fiches supprimées emportent leur onglet, et un
  /// onglet qui perd son centre reprend celui de « Fil ».
  void _pruneTabs() {
    final main = tree.persons[tabs.first.root] ?? defaultRoot(tree)!;
    for (final t in tabs) {
      if (!tree.persons.containsKey(t.root)) t.root = main.id;
    }
    root = tree.persons[tab.root]!;
    bool gone(WorkTab t) => t.person != null && !tree.persons.containsKey(t.person);
    if (tabs.any(gone)) {
      final before = tabs.take(tabs.indexOf(tab)).where((t) => !gone(t)).lastOrNull ?? tabs.first, lost = gone(tab);
      tabs.removeWhere(gone);
      if (lost) _enter(before);
    }
    _keepTabs();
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
  final List<String> _past = [];
  List<String> get _centers => _tabbed ? tab.past : _past;

  /// Personnes mises en avant (un nom, un métier, un lieu…), avec le motif.
  Set<Person> highlight = {};
  String? highlightLabel;

  /// Le filtre commun ; ses résultats deviennent la mise en avant.
  PeopleFilter filter = PeopleFilter();

  /// Résultat du filtre, ou nul sans filtre. Les statistiques portent sur lui.
  Set<Person>? matching;

  /// Barre des statistiques choisie, à l'intérieur du filtre.
  String? bar;

  Set<Person> _match(PeopleFilter f) => index.filter(f, lineOf: lineOf, direct: kinship.rootAncestors.containsKey, lineHead: (p) => lineOf[p] == null ? null : lines[lineOf[p]!].head.id);

  /// Combien de personnes resteraient avec ces conditions, sans les appliquer.
  int countWith(Conditions c) {
    final now = filter.more;
    filter.more = c;
    final n = filter.isEmpty ? tree.persons.length : _match(filter).length;
    filter.more = now;
    return n;
  }

  void setConditions(Conditions c) {
    filter.more = c;
    applyFilter();
  }

  // Filtres enregistrés, propres à chaque arbre.

  String get _treeKey => path ?? 'exemple';
  List<(String, Map<String, dynamic>)> get savedFilters => [
        for (final f in (prefs.data['filters'] as Map?)?[_treeKey] as List? ?? const [])
          if (f is Map && f['name'] is String && f['filter'] is Map) (f['name'] as String, (f['filter'] as Map).cast<String, dynamic>())
      ];
  void keepFilters(List<(String, Map<String, dynamic>)> l) {
    prefs.set('filters', {...?(prefs.data['filters'] as Map?)?.cast<String, dynamic>(), _treeKey: [for (final (n, f) in l) {'name': n, 'filter': f}]});
    notifyListeners();
  }

  void saveFilter(String name) => keepFilters([for (final f in savedFilters) if (f.$1 != name) f, (name, filter.toJson(filter.line == null ? null : lines[filter.line!].head.id))]);

  /// Faux si le filtre porte sur une lignée absente autour du centre actuel.
  bool applySaved(Map<String, dynamic> json) {
    final id = json['line'], line = lines.where((l) => l.head.id == id).firstOrNull?.index;
    final f = PeopleFilter.fromJson(json, line);
    final heads = {for (final l in lines) l.head.id};
    if ((id != null && line == null) || [...f.more.all, ...f.more.any, ...f.more.none].any((c) => c.field == Field.line && !heads.contains(c.value))) return false;
    filter = f;
    applyFilter();
    return true;
  }

  String get filterText => _filterLabel;

  void _runFilter() {
    matching = filter.isEmpty ? null : _match(filter);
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
  int _edition = 0; // de même, sans compter le centre ni les générations
  void _redraw() {
    revision++;
    _edition++;
  }

  /// Ce que montre le dessin : pareil au retour dans un onglet, rien n'a bougé.
  Object get drawn => (_edition, root.id, depths[view]);

  Future<void> loadGazetteer() async {
    if (gazetteer != null) return;
    gazetteer = await Gazetteer.load();
    _redraw();
    notifyListeners();
  }

  // ---------------------------------------------------------------- ouverture

  void _show(FamilyTree t, {String? rootId}) {
    _tree = t;
    _locked = isNewer(t.roots);
    _found.clear();
    _undo.clear();
    _redo.clear();
    _past.clear();
    _seen.clear();
    selected = null;
    highlight = {};
    highlightLabel = null;
    matching = null;
    bar = null;
    filter = PeopleFilter();
    root = t.persons[rootId] ?? defaultRoot(t) ?? (throw GedcomFormatException(tr('Ce fichier ne contient personne.', 'This file contains nobody.')));
    view = ViewKind.thread;
    cover = _home;
    _trail.clear();
    _step = -1;
    if (_tabbed) _readTabs();
    _refresh();
  }

  Future<void> open(String file) async {
    await flush();
    final bytes = await File(file).readAsBytes();
    final (t, twins) = await compute(_read, bytes);
    await share.sync();
    await share.stop();
    final keep = (path, isExample);
    path = file;
    isExample = false;
    try {
      _show(FamilyTree(t), rootId: prefs.rootFor(file));
    } catch (_) {
      path = keep.$1;
      isExample = keep.$2;
      await share.attach();
      rethrow;
    }
    _backedUp = false;
    _stamp = _modified();
    _base = _tree;
    changedOutside = false;
    status = SaveStatus.saved;
    prefs.opened(file);
    await share.attach();
    notifyListeners();
    if (twins > 0) {
      notice.value = tr('${count(twins, 'fiche portait', 'fiches portaient')} le même numéro qu’une autre dans ce fichier. Elles ont reçu un nouveau numéro pour rester visibles. Vérifiez leurs liens de famille.',
          '${count(twins, 'record', 'records')} had the same number as another in this file. They were given a new number so that they stay visible. Check their family links.');
    }
    unawaited(share.sync());
  }

  /// Ce qu'il faut dire une fois à l'utilisateur après l'ouverture.
  final notice = ValueNotifier<String?>(null);

  /// Enregistre dans [file] un arbre repris d'un autre logiciel, puis l'ouvre.
  Future<void> adopt(String file, Imported from) async {
    await flush();
    if (File(file).existsSync()) await _setAside(file);
    await writeTree(FamilyTree(from.roots), file);
    if (from.rootId != null) prefs.setRoot(file, from.rootId!);
    if (from.mediaFolder != null) prefs.set('medias', {...?(prefs.data['medias'] as Map?)?.cast<String, dynamic>(), file: [from.mediaFolder]});
    await open(file);
    _found.clear();
  }

  static List<GedNode> _parse(Uint8List b) => parseGedcom(decodeGedcom(b));
  static (List<GedNode>, int) _read(Uint8List b) {
    final twins = <String>[];
    return (parseGedcom(decodeGedcom(b), renamed: twins), twins.length);
  }

  /// Vrai si [file] est le fichier de l'arbre ouvert, même écrit autrement.
  bool owns(String file) {
    final mine = path;
    if (mine == null) return false;
    if (p.equals(file, mine)) return true;
    try {
      return FileSystemEntity.identicalSync(File(file).resolveSymbolicLinksSync(), File(mine).resolveSymbolicLinksSync());
    } on FileSystemException {
      return false; // l'un des deux n'existe pas encore
    }
  }

  Future<void> openExample() async {
    await flush();
    final t = FamilyTree(parseGedcom(await rootBundle.loadString('assets/exemple.ged')));
    await share.sync();
    await share.stop();
    path = null;
    _base = null;
    changedOutside = false;
    isExample = true;
    status = SaveStatus.unsaved;
    _show(t, rootId: 'I1');
  }

  Future<void> create(String file, void Function(TreeEdit e) first) async {
    await flush();
    await share.sync();
    await share.stop();
    path = file;
    isExample = false;
    _backedUp = false; // le fichier choisi pouvait déjà contenir un arbre
    _base = null;
    changedOutside = false;
    _stamp = null;
    // Le fichier remplacé pouvait avoir ses onglets.
    prefs.set('onglets', {...?(prefs.data['onglets'] as Map?)?.cast<String, dynamic>()}..remove(file));
    _show(FamilyTree.empty().edit(first));
    selected = root;
    prefs.opened(file);
    await _save();
    notifyListeners();
  }

  Future<void> close() async {
    await flush();
    await share.sync();
    await share.stop();
    _tree = null;
    path = null;
    notifyListeners();
  }

  // ------------------------------------------------------------- modification

  /// Le fichier vient d'une version plus récente : il se lit, sans jamais être réécrit.
  bool get locked => isOpen && _locked;
  bool _locked = false;

  /// Change chaque fois qu'une modification est refusée pour cette raison.
  final refused = ValueNotifier(0);

  /// Nombre de modifications que l'on peut annuler.
  static const undoSteps = 100;
  List<(String, List<GedNode>)> _undo = [], _redo = [];
  String? get undoLabel => _undo.lastOrNull?.$1;
  String? get redoLabel => _redo.lastOrNull?.$1;

  void edit(String label, void Function(TreeEdit e) change) {
    if (locked) {
      refused.value++;
      return;
    }
    // Les références déjà montrées s'écrivent d'abord : un nom corrigé ou une
    // fiche retirée ne les change plus.
    var next = tree.edit((e) {
      tree.refs.write(e);
      change(e);
    });
    if (next.persons.isEmpty) return;
    if (next.refs.unwritten.isNotEmpty) next = next.edit(next.refs.write);
    _undo.add((label, tree.roots));
    if (_undo.length > undoSteps) _undo.removeAt(0);
    _redo.clear();
    _swap(next);
  }

  void undo() {
    if (_undo.isEmpty) return;
    final (l, t) = _undo.removeLast();
    _redo.add((l, tree.roots));
    _swap(FamilyTree(t));
  }

  void redo() {
    if (_redo.isEmpty) return;
    final (l, t) = _redo.removeLast();
    _undo.add((l, tree.roots));
    _swap(FamilyTree(t));
  }

  /// Reçoit l'arbre d'un autre appareil. L'annulation ne défera que ce qui a été
  /// fait ici : les étapes gardées reçoivent les mêmes changements.
  bool receive(List<GedNode> roots, List<RecordChange> changes) {
    if (locked) return false;
    final next = FamilyTree(roots);
    if (next.persons.isEmpty) return false;
    List<(String, List<GedNode>)> carry(List<(String, List<GedNode>)> l) => [for (final (label, r) in l) (label, patched(r, changes))];
    _undo = carry(_undo);
    _redo = carry(_redo);
    final label = highlightLabel, keep = bar;
    _found.clear();
    _swap(next);
    if (!filter.isEmpty && keep == null && label != null) applyFilter();
    return true;
  }

  /// Des images attendues sont arrivées.
  void picturesCame() {
    _found.clear();
    notifyListeners();
  }

  /// Rien n'a changé dans l'arbre, mais il contient maintenant ce qui est connu.
  void keepSaved() {
    if (status == SaveStatus.saved) share.saved(share.mark);
  }

  void _swap(FamilyTree t) {
    _tree = t;
    if (!_tabbed) root = t.persons[root.id] ?? defaultRoot(t)!;
    selected = t.persons[selected?.id];
    if (_tabbed) _pruneTabs();
    highlight = {for (final p in highlight) t.persons[p.id]}.nonNulls.toSet();
    _refresh();
    if (path == null) return;
    status = SaveStatus.pending;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 900), _save);
  }

  /// [from] : la personne centrale d'avant, quand elle seule a changé.
  void _refresh({Person? from}) {
    // Une lignée du filtre se reconnaît à son ancêtre, pas à son rang.
    final filtered = !filter.isEmpty, head = from != null && filter.line != null ? lines[filter.line!].head.id : null;
    kinship = Kinship(root);
    lines = lineages(root);
    sosa = sosaNumbers(root);
    lineOf.clear();
    for (final l in lines) {
      for (final p in l.members) {
        lineOf[p] = l.index;
      }
    }
    if (from == null) {
      _index = null;
      _issues = null;
      _edition++;
    }
    _thread();
    if (filtered) {
      if (head != null) filter.line = lines.where((l) => l.head.id == head).firstOrNull?.index;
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
    // Une fiche en grand se ferme d'abord ; la personne reste choisie.
    if (p == null && cover == Cover.data && arrangement == Arrangement.fil) return uncover();
    if (selected == p) return;
    // Dans un onglet de fiche, on passe à l'autre fiche comme d'une page à l'autre.
    if (_tabbed && tab.person != null) {
      if (p == null) return leavePerson();
      if (tabs.any((t) => t.person == p.id)) return openPerson(p);
      tab.person = p.id;
      _keepTabs();
    }
    if (_step < 0) _trail.add(shown.id);
    selected = p;
    if (p != null) _remember(p);
    _trail
      ..length = max(_step, 0) + 1
      ..add(shown.id);
    if (_trail.length > 100) _trail.removeAt(0);
    _step = _trail.length - 1;
    _thread();
    notifyListeners();
  }

  void _remember(Person p) {
    _seen
      ..remove(p.id)
      ..insert(0, p.id);
    if (_seen.length > 40) _seen.removeLast();
  }

  // Précédent et suivant, d'une personne affichée à l'autre.

  final List<String> _trail = [];
  int _step = -1;
  int? _stepTo(int by) {
    for (var i = _step + by; i >= 0 && i < _trail.length; i += by) {
      if (tree.persons.containsKey(_trail[i]) && _trail[i] != shown.id) return i;
    }
    return null;
  }

  bool canStep(int by) => _stepTo(by) != null;
  void step(int by) {
    final i = _stepTo(by);
    if (i == null) return;
    _step = i;
    selected = tree.persons[_trail[i]];
    _remember(selected!);
    _thread();
    notifyListeners();
  }

  void center(Person p, {bool remember = true}) {
    if (p == root) return;
    if (remember) _centers.add(root.id);
    final before = root;
    root = p;
    if (_tabbed) {
      tab.root = p.id;
      _keepTabs();
    }
    if (path != null && (!_tabbed || tab == tabs.first)) prefs.setRoot(path!, p.id);
    _refresh(from: before);
  }

  bool get canGoBack => lastCenter != null;
  Person? get lastCenter => _centers.map((id) => tree.persons[id]).nonNulls.lastOrNull;

  // Fiches vues pendant la séance, la dernière d'abord ; favoris gardés par arbre.

  final List<String> _seen = [];
  List<Person> get seen => _seen.map((id) => tree.persons[id]).nonNulls.toList();
  List<String> get _stars => [...?((prefs.data['favorites'] as Map?)?[_treeKey] as List?)?.whereType<String>()];
  List<Person> get favorites => _stars.map((id) => tree.persons[id]).nonNulls.toList();
  bool isFavorite(Person p) => _stars.contains(p.id);
  void toggleFavorite(Person p) {
    final l = _stars;
    if (!l.remove(p.id)) l.add(p.id);
    prefs.set('favorites', {...?(prefs.data['favorites'] as Map?)?.cast<String, dynamic>(), _treeKey: l});
    notifyListeners();
  }
  void centerBack() {
    while (_centers.isNotEmpty) {
      final p = tree.persons[_centers.removeLast()];
      if (p != null) return center(p, remember: false);
    }
  }

  void show(ViewKind v) {
    if (_tabbed) {
      // Une vue de tout l'arbre, comme la liste, n'a qu'un onglet.
      final here = [for (final t in tabs) if (t.view == v && (!v.centred || centerOf(t) == root)) t];
      if (here.isEmpty) return _openTab(WorkTab.view(v)..picked = selected?.id);
      final t = here.contains(tab) ? tab : here.first;
      if (!v.centred) t.root = root.id;
      return goTab(t);
    }
    cover = null;
    view = v;
    notifyListeners();
  }

  JournalPart journalPart = JournalPart.searches;
  void openJournal(JournalPart p) {
    journalPart = p;
    show(ViewKind.journal);
  }

  /// Les traits de l'arbre disent-ils ce qui est prouvé ?
  bool get showsProofs => prefs.data['proofs'] == true;
  void showProofLines(bool on) {
    prefs.set('proofs', on);
    notifyListeners();
  }

  int get depth => depths[view] ?? 30;
  void setDepth(int d) {
    final r = view.depthRange!;
    depths[view] = d.clamp(r.$1, r.$2);
    if (_tabbed) {
      tab.depth = depths[view];
      _keepTabs();
    }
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
    if (isNewer(t.roots)) throw GedcomFormatException(newerText);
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
      await copyPlain(File(x.key), x.value);
    }
    _found.clear();
    notifyListeners();
  }

  static Directory _backupsOf(String file) => Directory(p.join(p.dirname(file), '${p.basenameWithoutExtension(file)} - sauvegardes'));
  Directory? get _backupFolder => path == null ? null : _backupsOf(path!);

  /// Les copies de l'arbre ouvert, la plus récente d'abord. La date est celle
  /// du nom : une copie peut garder la date du fichier d'origine.
  List<(DateTime, File)> get backups {
    final dir = _backupFolder;
    if (dir == null || !dir.existsSync()) return const [];
    final out = <(DateTime, File)>[];
    for (final f in dir.listSync().whereType<File>()) {
      if (p.extension(f.path).toLowerCase() != '.ged') continue;
      final m = RegExp(r'(\d{4}-\d\d-\d\d) (\d\d)h(\d\d)(?: \(\d+\))?\.ged$').firstMatch(f.path);
      out.add((m == null ? f.lastModifiedSync() : DateTime.parse('${m[1]} ${m[2]}:${m[3]}'), f));
    }
    return out..sort((a, b) => a.$1 == b.$1 ? b.$2.path.compareTo(a.$2.path) : b.$1.compareTo(a.$1));
  }

  Future<FamilyTree> readBackup(File f) async {
    final t = FamilyTree(await compute(_parse, await f.readAsBytes()));
    if (isNewer(t.roots)) throw GedcomFormatException(newerText);
    if (t.persons.isEmpty) throw GedcomFormatException(tr('Cette copie ne contient personne.', 'This copy contains nobody.'));
    return t;
  }

  /// Reprend une copie. L'état actuel est lui-même copié avant d'être remplacé,
  /// et le retour s'annule comme toute modification.
  Future<void> restore(FamilyTree old) async {
    if (locked) {
      refused.value++;
      return;
    }
    await flush();
    _backedUp = false;
    _undo.add((tr('Retour à une sauvegarde', 'Back to a backup'), tree.roots));
    if (_undo.length > undoSteps) _undo.removeAt(0);
    _redo.clear();
    _swap(old);
    await flush();
  }

  Future<void> flush() async {
    notepad.save();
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

  /// Copie [target] dans le dossier des sauvegardes, sous la date du moment.
  static Future<void> _setAside(String target) async {
    final d = DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ').replaceAll(':', 'h');
    final dir = _backupsOf(target), name = p.join(dir.path, '${p.basenameWithoutExtension(target)} $d');
    await dir.create();
    var copy = '$name.ged';
    for (var i = 2; File(copy).existsSync(); i++) {
      copy = '$name ($i).ged'; // deux copies dans la même minute
    }
    await copyPlain(File(target), copy);
  }

  Future<void> _write() async {
    if (locked) return;
    final target = path!;
    try {
      if (_stamp != null && _modified() != _stamp) {
        changedOutside = _modified() != null;
        throw FileSystemException(tr('Le fichier a été modifié par un autre logiciel.',
            'The file was changed by another program.'));
      }
      if (!_backedUp && File(target).existsSync()) {
        // Première modification de la séance : l'original est mis de côté.
        await _setAside(target);
        _backedUp = true;
      }
      final written = tree, mark = share.mark;
      await writeTree(written, target);
      share.saved(mark);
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
    if (isNewer(t.roots)) throw FileSystemException(newerText);
    final roots = [...t.roots], head = roots[0] = roots[0].clone();
    if (!isVersion7(roots)) head.setText('CHAR', 'UTF-8');
    head.setText(formatTag, '$treeFormat');
    await writeTextSafely(target, writeGedcom(roots));
  }

  Future<void> saveAs(String file) async {
    _timer?.cancel();
    final from = path;
    if (locked) {
      // Octet pour octet : rien n'est relu ni réécrit.
      if (from != null && !p.equals(from, file)) await copyPlain(File(from), file);
      return;
    }
    if (from != null && p.dirname(from) != p.dirname(file)) {
      // Les médias suivent la copie.
      final src = Directory(p.join(p.dirname(from), mediaFolder(from)));
      if (src.existsSync()) {
        final dst = Directory(p.join(p.dirname(file), mediaFolder(from)));
        await dst.create(recursive: true);
        for (final f in src.listSync().whereType<File>()) {
          await copyPlain(f, p.join(dst.path, p.basename(f.path)));
        }
      }
    }
    await share.sync();
    await share.stop();
    notepad.copyTo(file);
    path = file;
    isExample = false;
    _stamp = null;
    changedOutside = false;
    _backedUp = false;
    prefs.opened(file);
    prefs.setRoot(file, _mainRoot.id);
    if (_tabbed) _keepTabs();
    await _save();
    await share.attach();
  }

  // ------------------------------------------------------------------ médias

  static String mediaFolder(String ged) => '${p.basenameWithoutExtension(ged)} - médias';

  /// Chemin réel d'un média ; les fichiers venus d'un autre ordinateur sont
  /// cherchés à côté du GEDCOM.
  final Map<String, String?> _found = {};

  /// L'adresse écrite, en chemin simple. Beaucoup de logiciels écrivent des
  /// adresses mal codées : elles sont alors prises telles quelles.
  String _plain(String file) {
    final norm = file.replaceAll('\\', '/');
    try {
      if (norm.startsWith('file:')) return Uri.parse(norm).toFilePath(windows: false).replaceFirst(RegExp(r'^/(?=[A-Za-z]:)'), '');
      if (isVersion7(tree.roots) && norm.contains('%')) return Uri.decodeFull(norm);
    } catch (_) {
      return norm.replaceFirst(RegExp('^file:/*'), '/');
    }
    return norm;
  }

  String? mediaPath(Media m) => _found.putIfAbsent(m.file, () {
        final norm = _plain(m.file);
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
        for (final root in mediaRoots) {
          final f = _under(root, norm);
          if (f != null) return f;
        }
        return null;
      });

  /// « C:/Photos/1900/a.jpg » cherché dans [root] : Photos/1900/a.jpg, puis
  /// 1900/a.jpg, puis a.jpg. Le dossier choisi peut donc être à tout niveau.
  static String? _under(String root, String norm) {
    final parts = norm.split('/').where((x) => x.isNotEmpty && x != '.' && x != '..' && !RegExp(r'^[A-Za-z]:$').hasMatch(x)).toList();
    for (var i = 0; i < parts.length; i++) {
      final f = p.joinAll([root, ...parts.sublist(i)]);
      if (File(f).existsSync()) return f;
    }
    return null;
  }

  /// Dossiers où chercher les médias déplacés, propres à cet ordinateur.
  List<String> get mediaRoots => [...?((prefs.data['medias'] as Map?)?[path ?? ''] as List?)?.cast<String>()];
  void _setRoots(List<String> l) {
    prefs.set('medias', {...?(prefs.data['medias'] as Map?)?.cast<String, dynamic>(), path ?? '': l});
    _found.clear();
    _redraw();
    notifyListeners();
  }

  Iterable<Media> get _allMedia => [...tree.persons.values, ...tree.families.values, ...tree.sources.values, ...tree.lineSheets]
      .expand((r) => [...r.media, for (final c in [...r.citations, for (final e in r.events) ...e.citations]) ...tree.mediaOf(c)])
      .where((m) => !m.file.contains('://') || m.file.startsWith('file:'));

  /// Fichiers retrouvés et introuvables, chacun compté une fois.
  (int, int) get mediaCount {
    final all = {for (final m in _allMedia) m.file: mediaPath(m)};
    final ok = all.values.nonNulls.length;
    return (ok, all.length - ok);
  }

  Map<String, int> get missingFolders {
    final out = <String, int>{};
    for (final f in {for (final m in _allMedia) if (mediaPath(m) == null) m.file}) {
      final cut = f.lastIndexOf(RegExp(r'[/\\]'));
      final dir = cut < 0 ? tr('à côté de l’arbre', 'next to the tree') : f.substring(0, cut);
      out[dir] = (out[dir] ?? 0) + 1;
    }
    return out;
  }

  /// Rend le nombre de fichiers retrouvés grâce à ce dossier, gardé s'il sert.
  int addMediaRoot(String dir) {
    final before = mediaCount.$1, old = mediaRoots;
    _setRoots([...old.where((r) => r != dir), dir]);
    final n = mediaCount.$1 - before;
    if (n == 0) _setRoots(old);
    return n;
  }

  void removeMediaRoot(String dir) => _setRoots(mediaRoots.where((r) => r != dir).toList());

  /// Médias dont l'adresse écrite n'est pas celle où le fichier se trouve ici.
  Map<String, String> get _moves {
    if (path == null) return const {};
    final dir = p.dirname(path!), v7 = isVersion7(tree.roots), roots = mediaRoots, out = <String, String>{};
    for (final m in _allMedia) {
      final f = mediaPath(m);
      if (f == null || !roots.any((r) => p.isWithin(r, f))) continue;
      final near = p.isWithin(dir, f);
      final link = near ? p.relative(f, from: dir).replaceAll('\\', '/') : f;
      final value = !v7 ? link : near ? Uri.encodeFull(link) : Uri.file(f).toString();
      if (value != m.file) out[m.file] = value;
    }
    return out;
  }

  int get movedMedia => _moves.length;

  void writeMediaPaths() {
    final moves = _moves;
    if (moves.isEmpty) return;
    bool concerns(GedNode n) => (n.tag == 'FILE' && moves.containsKey(n.value.trim())) || n.children.any(concerns);
    void write(GedNode n) {
      if (n.tag == 'FILE') n.value = moves[n.value.trim()] ?? n.value;
      n.children.forEach(write);
    }

    edit(tr('Emplacement des médias', 'Media location'), (e) {
      for (final r in tree.roots) {
        if (r.xref != null && concerns(r)) write(e.rec(r.xref!));
      }
    });
    _found.clear();
  }

  /// Portrait d'une personne : sa première image lisible, actes exclus.
  String? portrait(Person who) {
    for (final m in tree.portraits(who)) {
      final f = mediaPath(m);
      if (f != null) return f;
    }
    return null;
  }

  /// Copie des fichiers à côté de l'arbre ; rend l'adresse à écrire pour chacun.
  Future<Map<String, String>> copyMedia(Iterable<String> files) async {
    final folder = mediaFolder(path!);
    final dir = Directory(p.join(p.dirname(path!), folder));
    await dir.create(recursive: true);
    final links = <String, String>{};
    for (final f in files) {
      // Deux appareils peuvent ranger en même temps une image du même nom.
      var name = share.on ? '${p.basenameWithoutExtension(f)} ${share.device}${p.extension(f)}' : p.basename(f);
      for (var i = 2; File(p.join(dir.path, name)).existsSync(); i++) {
        name = '${p.basenameWithoutExtension(f)} $i${p.extension(f)}';
      }
      await copyPlain(File(f), p.join(dir.path, name));
      links[f] = '$folder/$name';
    }
    _found.clear();
    return links;
  }

  String newMedia(TreeEdit e, String link) {
    final v7 = isVersion7(tree.roots), id = e.create('OBJE');
    final file = e.rec(id).add('FILE', v7 ? Uri.encodeFull(link) : link);
    final ext = p.extension(link).replaceFirst('.', '').toLowerCase();
    file.add('FORM', v7 ? _mime[ext] ?? 'application/octet-stream' : ext);
    file.add('TITL', p.basenameWithoutExtension(link));
    return id;
  }

  Future<void> addMedia(String ownerId, List<String> files) async {
    if (locked) {
      refused.value++;
      return;
    }
    final links = await copyMedia(files);
    edit(tr('Ajout de médias', 'Add media'), (e) {
      for (final link in links.values) {
        final id = newMedia(e, link);
        e.rec(ownerId).add('OBJE', '@$id@');
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    updater.dispose();
    assistant.dispose();
    share.dispose();
    book.dispose();
    super.dispose();
  }
}

/// Arrête une saisie avant qu'elle commence, si l'arbre ne peut pas la recevoir.
bool refuses(AppState st) {
  if (st.locked) st.refused.value++;
  return st.locked;
}
