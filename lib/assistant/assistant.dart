/// La connexion des assistants IA : désactivée au départ, sur cet ordinateur
/// seulement, avec une clé.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../gedcom/format.dart';
import '../i18n.dart';
import '../model/kinship.dart';
import '../model/search.dart';
import '../model/tree.dart';
import '../report/masked.dart';
import '../ui/state.dart';
import '../update.dart' show appVersion;
import 'bridge.dart';
import 'proposal.dart';
import 'server.dart';
import 'tools.dart';

/// Une demande reçue, montrée à l'utilisateur.
typedef Visit = ({DateTime at, String client, String tool, String about, bool refused});

class Assistant extends ChangeNotifier {
  final AppState st;
  Assistant(this.st);

  McpServer? _server;
  Directory? _dir;
  String? error;
  final List<Visit> visits = [];

  bool get enabled => st.prefs.data['assistant'] == true;
  bool get showLiving => st.prefs.data['assistantLiving'] == true;
  bool get running => _server?.port != null;
  String? get address => running ? 'http://127.0.0.1:${_server!.port}/mcp' : null;
  File get _file => File(p.join(_dir!.path, 'connexion-ia.json'));

  // -------------------------------------------------------------- arbre visible

  FamilyTree? _of, _view;
  bool? _with;
  SearchIndex? _index;
  Kinship? _kin;
  Map<Person, BigInt>? _sosa;

  bool hides(String id) => !showLiving && (st.tree.persons[id]?.maybeLiving ?? false);

  /// Tait le nom des vivants dans un texte, d'où qu'il vienne.
  String hush(String s) => showLiving || !st.isOpen ? s : discretion(st.tree)(s);

  /// L'arbre tel que l'assistant le voit.
  FamilyTree get view {
    if (_of == st.tree && _with == showLiving) return _view!;
    _of = st.tree;
    _with = showLiving;
    _index = null;
    return _view = showLiving ? st.tree : maskedTree(st.tree);
  }

  /// Une personne masquée n'a pas de prénom à donner.
  String? calls(Person x) => hides(x.id) ? (x.id == st.root.id ? tr('la personne centrale', 'the central person') : tr('cette personne', 'this person')) : null;

  SearchIndex get index {
    final t = view;
    return _index ??= SearchIndex(t, refs: st.tree.refs);
  }

  Kinship get kinship {
    final r = view.persons[st.root.id]!;
    if (_kin?.root != r) {
      _kin = Kinship(r, called: calls(r));
      _sosa = sosaNumbers(r);
    }
    return _kin!;
  }

  Map<Person, BigInt> get sosa {
    kinship;
    return _sosa!;
  }

  // ------------------------------------------------------------------- serveur

  static String _newToken() {
    final r = Random.secure();
    return base64Url.encode([for (var i = 0; i < 32; i++) r.nextInt(256)]).replaceAll('=', '');
  }

  Map<String, dynamic> _saved() {
    try {
      return (jsonDecode(_file.readAsStringSync()) as Map).cast<String, dynamic>();
    } catch (_) {
      return {};
    }
  }

  /// Le fichier porte la clé : lisible par ce compte seulement. Il porte aussi
  /// la liste des outils, pour l'extension quand Filiation est fermé.
  Future<void> _write(String token, int port) async {
    await _dir!.create(recursive: true);
    if (!_file.existsSync()) _file.createSync();
    if (!Platform.isWindows) await Process.run('chmod', ['600', _file.path]);
    await _file.writeAsString(jsonEncode({'url': 'http://127.0.0.1:$port/mcp', 'port': port, 'token': token, 'tools': titledTools, 'instructions': instructions}), flush: true);
  }

  /// À appeler au démarrage ; ne fait rien si la connexion n'est pas activée.
  Future<void> begin(Directory dir) async {
    _dir = dir;
    if (enabled) await _start();
  }

  Future<void> _start({bool newKey = false}) async {
    await _server?.stop();
    _server = null;
    error = null;
    try {
      final old = _saved(), token = newKey || old['token'] is! String ? _newToken() : old['token'] as String;
      final tools = Tools(this);
      final s = McpServer(token: token, instructions: instructions, tools: titledTools, call: (name, args, client) => _visit(tools, name, args, client));
      final port = await s.start(old['port'] is int ? old['port'] as int : 0);
      _server = s;
      await _write(token, port);
    } on IOException catch (e) {
      await _server?.stop();
      _server = null;
      error = '$e';
    }
    notifyListeners();
  }

  Future<void> setEnabled(bool on) async {
    st.prefs.set('assistant', on);
    if (on) return _start();
    await _server?.stop();
    _server = null;
    notifyListeners();
  }

  void setLiving(bool on) {
    st.prefs.set('assistantLiving', on);
    notifyListeners();
  }

  /// Coupe tous les assistants déjà réglés.
  Future<void> renewKey() => _start(newKey: true);

  Future<Object> _visit(Tools tools, String name, Map<String, dynamic> args, String client) async {
    var refused = true;
    try {
      final r = await tools.run(name, args, client);
      refused = false;
      return r;
    } finally {
      final said = '${args['person_id'] ?? args['family_id'] ?? args['keep_id'] ?? ''}'.replaceAll('@', '');
      final id = st.isOpen ? st.tree.refs.owner[said] ?? said : said;
      final Rec? r = st.isOpen ? st.tree.persons[id] ?? st.tree.families[id] : null;
      final about = switch (r) { Person x => x.name, Family f => f.partners.map((x) => x.name).join(', '), _ => '${args['query'] ?? [args['given'], args['surname']].nonNulls.join(' ')}' };
      visits.insert(0, (at: DateTime.now(), client: client, tool: titleOf(toolList.firstWhere((t) => t['name'] == name)), about: about, refused: refused));
      if (visits.length > 60) visits.removeLast();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    unawaited(_server?.stop());
    super.dispose();
  }

  // --------------------------------------------------------------- propositions

  String? _path;
  bool _loaded = false;
  final List<Proposal> _all = [];

  /// Dernier numéro donné pour chaque lettre : une référence ne sert qu'une fois.
  final Map<String, int> _last = {};
  String _number(String letter) => 'P_${letter}_${'${_last[letter] = (_last[letter] ?? 0) + 1}'.padLeft(3, '0')}';

  /// Gardées par fichier, pour y revenir plus tard. Celles de l'exemple ne durent pas.
  List<Proposal> get proposals {
    if (!_loaded || _path != st.path) {
      _loaded = true;
      _path = st.path;
      _all.clear();
      final l = _path == null ? null : (st.prefs.data['propositions'] as Map?)?[_path];
      final n = (st.prefs.data['propositionsNumeros'] as Map?)?[_path];
      _last
        ..clear()
        ..addAll({if (n is Map) for (final e in n.entries) if (e.value is int) '${e.key}': e.value as int});
      if (l is List) {
        final read = l.map(Proposal.fromJson).nonNulls.toList();
        for (final x in read.where((x) => Proposal.isRef(x.id))) {
          final i = int.parse(x.id.substring(4));
          if (i > (_last[x.letter] ?? 0)) _last[x.letter] = i;
        }
        // « P12 » dans un lien peut aussi être une fiche de l'arbre : elle garde son nom.
        final to = {for (final x in read) if (!Proposal.isRef(x.id)) x.id: _number(x.letter)};
        final links = {...to}..removeWhere((k, _) => st.tree.persons.containsKey(k));
        _all.addAll([for (final x in read) x.renamed({...links, if (to[x.id] != null) x.id: to[x.id]!})]);
      }
      for (final x in _all) {
        x.peers = _all;
      }
    }
    return _all;
  }

  List<Proposal> get waiting => [for (final x in proposals) if (x.verdict == Verdict.pending) x];

  void _keep() {
    // Les anciennes réponses servent à l'assistant, mais pas indéfiniment.
    final done = [for (final x in _all) if (x.verdict != Verdict.pending) x];
    final used = {for (final x in waiting) ...x.refs};
    if (done.length > 100) _all.removeWhere([for (final x in done.take(done.length - 100)) if (!used.contains(x.id)) x].contains);
    if (_path != null) st.prefs.set('propositionsNumeros', {...?(st.prefs.data['propositionsNumeros'] as Map?)?.cast<String, dynamic>(), _path!: {..._last}});
    if (_path != null) st.prefs.set('propositions', {...?(st.prefs.data['propositions'] as Map?)?.cast<String, dynamic>(), _path!: [for (final x in _all) x.toJson()]});
    notifyListeners();
    st.touch();
  }

  Proposal propose(String kind, String owner, Map<String, dynamic> data, String reason, String client, {String? image}) {
    if (waiting.length >= 200) throw ToolError('200 proposals are already waiting. The user must review them first.');
    final same = waiting.where((x) => x.kind == kind && x.owner == owner && jsonEncode(x.data) == jsonEncode(data)).firstOrNull;
    if (same != null) {
      if (image != null && same.image != image) {
        same.image = image;
        _keep();
      }
      return same;
    }
    final id = _number(Proposal(id: '', kind: kind, owner: owner, data: data, reason: '', client: '', at: DateTime.now()).letter);
    final x = Proposal(id: id, kind: kind, owner: owner, data: data, reason: reason, client: client, at: DateTime.now(), image: image)..peers = _all;
    _all.add(x);
    _keep();
    return x;
  }

  final Set<Proposal> _copying = {};

  Future<void> accept(Proposal x) async {
    if (x.verdict != Verdict.pending || x.kind == 'record' || _copying.contains(x) || x.problem(st.tree) != null) return;
    if (st.locked) {
      x.failed = newerText;
      notifyListeners();
      return;
    }
    x.failed = null;
    String? link;
    if (x.change?.op == Op.image) {
      final at = st.path;
      if (at == null) return;
      _copying.add(x);
      try {
        link = (await st.copyMedia([x.image!]))[x.image!];
      } on FileSystemException catch (e) {
        x.failed = tr('L’image n’a pas pu être copiée : ${e.message}', 'The image could not be copied: ${e.message}');
        notifyListeners();
        return;
      } finally {
        _copying.remove(x);
      }
      // Pendant la copie, l'arbre a pu changer ou se fermer.
      if (st.path != at || x.verdict != Verdict.pending || x.problem(st.tree) != null) return;
    }
    final before = st.tree;
    x.by = st.share.name;
    st.edit('${x.title(before)}, ${x.subject(before)}', (e) => x.apply(e, before, image: link == null ? null : st.newMedia(e, link)));
    x.verdict = Verdict.accepted;
    _keep();
  }

  /// L'image que l'utilisateur donne à lire, le temps de sa saisie.
  ImageAnswer? shared;
  void share(ImageAnswer? image) {
    if (shared == image) return;
    shared = image;
    notifyListeners();
  }

  /// La dernière image lue, et par qui : l'acte proposé ensuite en vient.
  (String, String, DateTime)? _lastRead;
  ImageAnswer? read(String client) {
    final f = shared?.file;
    if (f != null) _lastRead = (f, client, DateTime.now());
    return shared;
  }

  String? readBy(String client) {
    final l = _lastRead;
    return l != null && l.$2 == client && DateTime.now().difference(l.$3).inMinutes < 15 ? l.$1 : null;
  }

  /// Un acte relu puis enregistré depuis sa fenêtre.
  void settle(Proposal x) {
    x.verdict = Verdict.accepted;
    _keep();
  }

  /// Reprises par l'assistant qui les a faites.
  void withdraw(Iterable<Proposal> l) {
    _all.removeWhere(l.toSet().contains);
    _keep();
  }

  /// Une proposition et celles dont elle dépend, dans l'ordre.
  Future<void> acceptWith(Proposal x) async {
    for (final y in [...x.waitsFor, x]) {
      await accept(y);
      if (y.verdict != Verdict.accepted) return;
    }
  }

  void refuse(Iterable<Proposal> l) {
    for (final x in l.toList()) {
      if (x.verdict == Verdict.pending) x.verdict = Verdict.refused;
    }
    _keep();
  }

  // --------------------------------------------------------- réglage des clients

  /// Pour les assistants qui acceptent une adresse.
  String get httpConfig => const JsonEncoder.withIndent('  ').convert({
        'mcpServers': {
          'filiation': {
            'type': 'http',
            'url': address,
            'headers': {'Authorization': 'Bearer ${_server?.token}'}
          }
        }
      });
  String get claudeCodeCommand => 'claude mcp add --transport http filiation $address --header "Authorization: Bearer ${_server?.token}"';

  /// L'extension que Claude installe d'un double-clic. Elle ne contient pas la
  /// clé : elle la lit dans le fichier de connexion, sur cet ordinateur.
  List<int> extension() {
    final js = utf8.encode(bridgeScript(_file.path, tools: titledTools, instructions: instructions));
    final manifest = utf8.encode(const JsonEncoder.withIndent('  ').convert({
      'manifest_version': '0.3', 'name': 'filiation', 'display_name': 'Filiation', 'version': appVersion, //
      'description': 'Read the family tree open in Filiation, and propose people, links, facts and research for you to review.',
      'author': {'name': 'Filiation', 'url': 'https://github.com/Methode-dev/Filiation'},
      'license': 'MIT',
      'server': {
        'type': 'node',
        'entry_point': 'server/index.js',
        'mcp_config': {'command': 'node', 'args': [r'${__dirname}/server/index.js']}
      },
      'tools': [for (final t in toolList) {'name': t['name'], 'description': t['description']}],
      'compatibility': {
        'platforms': ['darwin', 'win32', 'linux'],
        'runtimes': {'node': '>=16.0.0'}
      }
    }));
    final zip = Archive()
      ..addFile(ArchiveFile('manifest.json', manifest.length, manifest))
      ..addFile(ArchiveFile('server/index.js', js.length, js));
    return ZipEncoder().encode(zip);
  }
}
