import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:filiation/assistant/bridge.dart';
import 'package:filiation/assistant/assistant.dart';
import 'package:filiation/assistant/proposal.dart';
import 'package:filiation/assistant/server.dart';
import 'package:filiation/assistant/tools.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/bond.dart';
import 'package:filiation/model/research.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/ui/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Avec GED=fichier, le masquage des vivants est aussi contrôlé sur ce fichier.
void main() {
  late Directory dir;
  late AppState st;
  Assistant a() => st.assistant;
  setUp(() async {
    isFrench = true;
    dir = Directory.systemTemp.createTempSync('filiation-ia');
    final f = File('${dir.path}/arbre.ged')..writeAsBytesSync(File('assets/exemple.ged').readAsBytesSync());
    st = AppState(Prefs(File('${dir.path}/reglages.json')));
    isFrench = true;
    await st.open(f.path);
    await a().begin(dir);
  });
  tearDown(() async {
    await st.flush();
    await a().setEnabled(false);
    dir.deleteSync(recursive: true);
  });

  Map<String, dynamic> door() => (jsonDecode(File('${dir.path}/connexion-ia.json').readAsStringSync()) as Map).cast();
  Future<(int, dynamic)> post(Object body, {Map<String, String> headers = const {}, String method = 'POST', String path = '/mcp', String? token}) async {
    final http = HttpClient();
    try {
      final q = await http.open(method, '127.0.0.1', door()['port'] as int, path);
      q.headers.set('Authorization', 'Bearer ${token ?? door()['token']}');
      q.headers.contentType = ContentType.json;
      headers.forEach(q.headers.set);
      if (method == 'POST') q.write(body is String ? body : jsonEncode(body));
      final r = await q.close(), text = await utf8.decodeStream(r);
      return (r.statusCode, text.isEmpty ? null : jsonDecode(text));
    } finally {
      http.close(force: true);
    }
  }

  Map<String, dynamic> msg(String method, [Map<String, dynamic>? params]) => {'jsonrpc': '2.0', 'id': 1, 'method': method, if (params != null) 'params': params};
  Future<dynamic> ask(String tool, [Map<String, dynamic> args = const {}]) async {
    final (_, r) = await post(msg('tools/call', {'name': tool, 'arguments': args}));
    final text = r['result']['content'][0]['text'] as String;
    return r['result']['isError'] == true ? 'ERREUR $text' : jsonDecode(text);
  }

  test('acte entier : proposé, contrôlé, jamais appliqué seul', () async {
    await a().setEnabled(true);
    expect(await ask('get_record_image'), startsWith('ERREUR No image'));
    a().share(ImageAnswer(Uint8List.fromList([0xFF, 0xD8, 1]), 'texte'));
    final (_, r) = await post(msg('tools/call', {'name': 'get_record_image', 'arguments': <String, dynamic>{}}));
    expect(r['result']['content'][0], {'type': 'image', 'data': base64Encode([0xFF, 0xD8, 1]), 'mimeType': 'image/jpeg'});
    final deed = {
      'type': 'marriage', 'date': '12 February 1874', 'place': 'Cluny, 71', 'reason': 'Lu.', 'source': {'title': 'Mariages', 'url': 'https://example.org/9'},
      'people': {'person': {'given': 'Louis', 'surname': 'Garnier', 'born': '26 years'}, 'spouse': {'given': 'Rose', 'surname': 'Roy'}},
      'present': [{'name': 'Luc Roy', 'role': 'witness'}]
    };
    final before = writeGedcom(st.tree.roots), ok = await ask('propose_record', deed);
    expect(ok, isA<Map<String, dynamic>>());
    expect(ok['state'], 'pending');
    final x = a().waiting.single;
    expect(x.deed!.page, 'https://example.org/9');
    expect(x.subject(st.tree), 'Louis Garnier et Rose Roy');
    await a().accept(x);
    expect(x.verdict, Verdict.pending, reason: 'un acte se relit dans sa fenêtre');
    expect(writeGedcom(st.tree.roots), before);
    expect(Proposal.fromJson(jsonDecode(jsonEncode(x.toJson())))!.deed!.toJson(), x.deed!.toJson());
    Map<String, dynamic> but(Map<String, dynamic> m) => {...deed, ...m};
    expect(await ask('propose_record', but({'people': {'person': {'given': 'Louis'}}})), contains('needs "person" and "spouse"'));
    expect(await ask('propose_record', but({'type': 'birth', 'people': {'person': {'given': 'A', 'person_id': 'I99999'}}})), contains('No person has the id'));
    expect(await ask('propose_record', but({'type': 'birth', 'people': {'person': {'given': 'A', 'born': 'jadis'}}})), contains('neither an age nor a date'));
    expect(await ask('propose_record', but({'type': 'birth', 'people': {'person': {'given': 'A', 'person_id': 'I1'}}})), contains('may be living'));
    expect(await ask('propose_record', but({'type': 'birth', 'people': {'person': {'given': 'A', 'hat': 'x'}}})), startsWith('ERREUR'));
    expect(await ask('propose_record', but({'people': 'x'})), startsWith('ERREUR'));
    expect(await ask('propose_record', but({'present': [{'name': 3}]})), startsWith('ERREUR'));
    expect((await ask('list_proposals'))['proposals'], hasLength(1));

    // L'image suit la proposition, et l'assistant sait s'il n'y en a pas.
    expect(ok['image'], startsWith('None'));
    final pic = File('${dir.path}/page.jpg')..writeAsBytesSync([1]);
    expect((await ask('propose_record', but({'image_path': pic.path})))['image'], startsWith('The user will see'));
    expect(a().waiting.single.image, pic.path, reason: 'la même proposition, complétée');
    expect(Proposal.fromJson(jsonDecode(jsonEncode(x.toJson())))!.image, pic.path);
    for (final bad in ['page.jpg', '//serveur/part/page.jpg', '${dir.path}/absent.jpg', '${dir.path}/connexion-ia.json']) {
      expect(await ask('propose_record', but({'image_path': bad})), startsWith('ERREUR'), reason: bad);
    }
    a().share(ImageAnswer(Uint8List.fromList([0xFF, 0xD8, 1]), 'texte', file: pic.path));
    await post(msg('tools/call', {'name': 'get_record_image', 'arguments': <String, dynamic>{}}));
    a().share(null);
    expect((await ask('propose_record', but({'date': '13 February 1874'})))['image'], startsWith('The user will see'));
    expect(a().waiting.last.image, pic.path, reason: 'la fenêtre fermée ne fait pas oublier l’image');
  });

  test('désactivée au départ, puis fermée à qui n’a pas la clé', () async {
    expect(a().running, isFalse);
    expect(File('${dir.path}/connexion-ia.json').existsSync(), isFalse);
    await a().setEnabled(true);
    if (!Platform.isWindows) expect(File('${dir.path}/connexion-ia.json').statSync().modeString(), 'rw-------');
    expect((await post(msg('ping'))).$1, 200);
    expect((await post(msg('ping'), token: 'faux')).$1, 401);
    expect((await post(msg('ping'), headers: {'Origin': 'https://exemple.fr'})).$1, 403);
    expect((await post(msg('ping'), headers: {'Host': 'exemple.fr'})).$1, 403);
    expect((await post('', method: 'GET')).$1, 405);
    expect((await post(msg('ping'), path: '/autre')).$1, 404);
    expect((await post('pas du json')).$1, 400);
    // Coupée avant la fin de l'envoi : le client voit le refus, ou la coupure.
    final big = await post('"${'x' * 1100000}"').then((r) => r.$1, onError: (Object _) => 413);
    expect(big, 413);
    expect((await post(msg('ping'))).$1, 200);
    final port = door()['port'], old = door()['token'] as String;
    await a().renewKey();
    expect(door()['port'], port);
    expect((await post(msg('ping'), token: old)).$1, 401);
    await a().setEnabled(false);
    await expectLater(post(msg('ping')), throwsA(isA<SocketException>()));
  });

  test('protocole ancien', () async {
    await a().setEnabled(true);
    final (_, r) = await post(msg('initialize', {'protocolVersion': '2025-06-18', 'clientInfo': {'name': 'essai'}, 'capabilities': {}}));
    expect((r['result']['protocolVersion'], r['result']['serverInfo']['name']), ('2025-06-18', 'filiation'));
    expect(await post({'jsonrpc': '2.0', 'method': 'notifications/initialized'}), (202, null));
    final (_, l) = await post(msg('tools/list'), headers: {'MCP-Protocol-Version': '2025-06-18'});
    expect((l['result']['tools'] as List).length, toolList.length);
    expect((await post(msg('inconnu'))).$2['error']['code'], -32601);
    expect((await post(msg('ping'), headers: {'MCP-Protocol-Version': '1999-01-01'})).$1, 400);
  });

  test('protocole sans session', () async {
    await a().setEnabled(true);
    Map<String, dynamic> meta([String v = '2026-07-28']) => {'_meta': {'io.modelcontextprotocol/protocolVersion': v, 'io.modelcontextprotocol/clientCapabilities': {}, 'io.modelcontextprotocol/clientInfo': {'name': 'moderne'}}};
    Map<String, String> h(String m, [String v = '2026-07-28']) => {'MCP-Protocol-Version': v, 'Mcp-Method': m};
    final (s, d) = await post(msg('server/discover', meta()), headers: h('server/discover'));
    expect((s, d['result']['resultType'], d['result']['supportedVersions'][0]), (200, 'complete', '2026-07-28'));
    final (_, l) = await post(msg('tools/list', meta()), headers: h('tools/list'));
    expect(l['result']['cacheScope'], 'private');
    expect(l['result']['ttlMs'], isA<int>());
    final call = msg('tools/call', {...meta(), 'name': 'tree_overview', 'arguments': {}});
    expect((await post(call, headers: {...h('tools/call'), 'Mcp-Name': 'tree_overview'})).$2['result']['isError'], false);
    expect((await post(call, headers: h('tools/call'))).$2['error']['code'], -32020);
    final (bad, e) = await post(msg('tools/list', meta('2030-01-01')), headers: h('tools/list', '2030-01-01'));
    expect((bad, e['error']['code']), (400, -32022));
    expect((await post(msg('nouveau', meta()), headers: h('nouveau'))).$1, 404);
    expect(a().visits.first.client, 'moderne');
  });

  /// Tout ce qu'un assistant peut lire, en un seul texte.
  String everything() {
    final t = Tools(a()), out = StringBuffer();
    void add(String name, [Map<String, dynamic> args = const {}]) => out.writeln(jsonEncode(t.run(name, {...args}, '')));
    add('tree_overview');
    add('list_anomalies', {'limit': 200});
    add('list_research', {'limit': 200});
    add('list_sources', {'limit': 200});
    for (final g in ['birth', 'death', 'parents', 'source', 'proof', 'marriage']) {
      add('search_people', {'missing': [g], 'limit': 200});
    }
    for (final id in st.tree.persons.keys) {
      add('get_person', {'person_id': id});
    }
    for (final p in [st.root, ...st.tree.persons.values.where((p) => p.maybeLiving).take(15)]) {
      for (final d in ['ancestors', 'descendants']) {
        add('get_family_tree', {'person_id': p.id, 'direction': d});
      }
      add('get_relationship', {'person_id': st.root.father?.id ?? st.root.id, 'other_id': p.id});
      add('get_relationship', {'person_id': p.id});
    }
    return out.toString();
  }

  test('les vivants restent masqués partout', () async {
    Future<void> check() async {
      final living = st.tree.persons.values.where((p) => p.maybeLiving && p.given.isNotEmpty).toList();
      expect(living, isNotEmpty);
      final dead = {for (final p in st.tree.persons.values) if (!p.maybeLiving) p.name};
      final all = everything();
      // Le nombre seulement : un échec ne doit pas afficher de vrais noms.
      expect(living.where((p) => !dead.contains(p.name) && all.contains(p.name)).length, 0);
      expect(all.contains(st.root.firstName) && st.root.maybeLiving && !st.tree.persons.values.any((p) => !p.maybeLiving && '${p.name} ${p.note} ${p.events.map((e) => flatNode(e.node))}'.contains(st.root.firstName)), isFalse);
      for (final p in living) {
        final m = Tools(a()).run('get_person', {'person_id': p.id}, '') as Map;
        expect(m['living'] == true && !m.containsKey('born') && !m.containsKey('events'), isTrue);
      }
    }

    await check();
    a().setLiving(true);
    expect(everything(), contains(st.root.name));
    a().setLiving(false);
    final ged = Platform.environment['GED'];
    if (ged != null) {
      await st.open((await File(ged).copy('${dir.path}/reel.ged')).path);
      await check();
    }
  });

  test('chaque outil répond, et explique ses refus', () async {
    await a().setEnabled(true);
    final o = await ask('tree_overview');
    expect((o['people'], o['people_who_may_be_living']['hidden']), (355, true));
    final old = st.tree.persons.values.firstWhere((p) => p.families.isNotEmpty && !p.maybeLiving && p.parents.isNotEmpty && p.birthDate != null);
    final hits = await ask('search_people', {'query': '${old.name} ${old.birthYear}'});
    expect(hits['people'][0]['id'], old.id);
    final one = await ask('get_person', {'person_id': '@${old.id}@'});
    expect(one['events'][0]['fact_id'], 'BIRT#1');
    expect(one['couples'][0]['family_id'], old.families.first.id);
    expect((await ask('get_family_tree', {'person_id': old.id, 'direction': 'ancestors', 'generations': 2}))['people'].length, greaterThan(1));
    expect((await ask('get_relationship', {'person_id': old.id}))['relation'], contains('la personne centrale'));
    expect((await ask('list_research', {'state': 'nothing'}))['total'], 2);
    expect(await ask('get_person', {'person_id': 'I9999'}), contains('search_people'));
    expect(await ask('get_person'), contains('Missing "person_id"'));
    expect(await ask('search_people', {'limit': 'beaucoup'}), contains('integer'));
    expect(await ask('search_people', {'couleur': 'bleu'}), contains('Allowed'));
    final page = await ask('search_people', {'surname': 'a', 'limit': 10});
    expect((page['people'].length, page['next_offset']), (10, 10));
    await st.close();
    expect(await ask('tree_overview'), contains('No tree is open'));
  });

  test('proposer, relire, accepter, annuler', () async {
    await a().setEnabled(true);
    final p = st.tree.persons.values.firstWhere((p) => !p.maybeLiving && p.birth?.place != null && p.occupations.isNotEmpty && p.families.any((f) => f.marriage != null));
    final before = writeGedcom(st.tree.roots), id = p.id;
    const src = {'title': 'Registre d’essai', 'page': 'vue 12', 'url': 'https://exemple.fr/acte', 'repository': 'AD 71', 'call_number': '5 E 9', 'transcription': 'L’an mil…', 'reliability': 3};
    final r = await ask('propose_fact', {'person_id': id, 'type': 'BIRT', 'date': '12 March 1874', 'place': 'Cluny, 71', 'source': src, 'reason': 'Acte lu.'});
    expect(r['state'], 'pending');
    await ask('propose_fact', {'person_id': id, 'type': 'BIRT', 'date': '12 March 1874', 'place': 'Cluny, 71', 'source': src, 'reason': 'Acte lu.'});
    expect(a().waiting.length, 1, reason: 'la même proposition ne s’ajoute pas deux fois');
    expect(writeGedcom(st.tree.roots), before, reason: 'proposer ne change rien');
    final x = a().waiting.single;
    expect(x.lines(st.tree).map((l) => l.$3), contains('12 mars 1874'));
    await a().accept(x);
    final b = st.tree.persons[id]!.birth!;
    expect((b.date!.gedcom, b.place), ('12 MAR 1874', 'Cluny, 71'));
    final c = b.citations.last, s = st.tree.sources[c.sourceId]!;
    expect((s.title, s.where, c.page, c.quote, c.quality), ('Registre d’essai', 'AD 71, 5 E 9', 'vue 12, https://exemple.fr/acte', 'L’an mil…', 3));
    expect(st.tree.persons[id]!.events.where((e) => e.tag == 'BIRT').length, 1);
    expect((await ask('list_proposals', {'state': 'accepted'}))['proposals'].length, 1);
    st.undo();
    expect(writeGedcom(st.tree.roots), before);

    // Un fait précis qui a changé entre-temps bloque la proposition.
    await ask('propose_fact', {'person_id': id, 'fact_id': 'OCCU#1', 'note': 'Vu aussi en 1880', 'source': {'title': 'Recensement'}, 'reason': 'r'});
    final y = a().waiting.single;
    expect(y.problem(st.tree), isNull);
    st.edit('x', (e) => e.rec(id).child('OCCU')!.value = 'Autre');
    expect(y.problem(st.tree), isNotNull);
    await a().accept(y);
    expect(y.verdict, Verdict.pending);
    a().refuse([y]);

    final f = st.tree.persons[id]!.families.firstWhere((f) => f.marriage != null);
    await ask('propose_fact', {'family_id': f.id, 'type': 'MARC', 'date': 'about 1880', 'source': {'title': 'Minutes'}, 'reason': 'r'});
    await a().accept(a().waiting.single);
    expect(st.tree.families[f.id]!.event('MARC')!.date!.gedcom, 'ABT 1880');
  });

  test('journal proposé et avancé', () async {
    await a().setEnabled(true);
    final p = st.tree.persons.values.firstWhere((p) => !p.maybeLiving && p.research.isEmpty);
    await ask('propose_research', {'person_id': p.id, 'question': 'Acte de mariage', 'repository': 'AD 59', 'reason': 'Date inconnue.'});
    await a().accept(a().waiting.single);
    expect(st.tree.persons[p.id]!.research.single.state, ResearchState.todo);
    expect(await ask('propose_research', {'person_id': p.id, 'question': 'acte de mariage', 'reason': 'r'}), contains('already in the journal'));
    await ask('propose_research_progress', {'person_id': p.id, 'question': 'Acte de mariage', 'state': 'nothing', 'date': '2026-12-30', 'result': '1870 à 1880 lus.', 'reason': 'r'});
    await a().accept(a().waiting.single);
    final r = st.tree.persons[p.id]!.research.single;
    expect((r.state, r.result, r.repository, r.date!.gedcom), (ResearchState.nothing, '1870 à 1880 lus.', 'AD 59', '30 DEC 2026'));
  });

  test('propositions refusées d’emblée', () async {
    await a().setEnabled(true);
    final p = st.tree.persons.values.firstWhere((p) => !p.maybeLiving);
    Future<dynamic> fact(Map<String, dynamic> m) => ask('propose_fact', {'person_id': p.id, 'type': 'BIRT', 'source': {'title': 'S'}, 'reason': 'r', ...m});
    expect(await fact({'date': 'quand il faisait beau'}), contains('Date not understood'));
    expect(await fact({'type': 'MARR'}), contains('family_id'));
    expect(await fact({'source': {'page': '3'}}), contains('source.title'));
    expect(await fact({'source': {'title': 'S', 'url': 'javascript:alert(1)'}}), contains('http'));
    expect(await fact({'person_id': st.root.id}), contains('may be living'));
    expect(await fact({'fact_id': 'OCCU#42'}), contains('fact_id'));
    expect(a().waiting, isEmpty);
    // Un lien déguisé en texte reste du texte.
    await fact({'type': 'OCCU', 'detail': '@I1@'});
    await a().accept(a().waiting.single);
    expect(st.tree.persons[p.id]!.events.where((e) => e.tag == 'OCCU').last.detail, 'I1');
  });

  const deed = {'title': 'Registre d’essai', 'page': 'vue 3'};
  Future<dynamic> person(Map<String, dynamic> m) => ask('propose_person', {'source': deed, 'reason': 'r', ...m});
  Future<dynamic> link(Map<String, dynamic> m) => ask('propose_link', {'source': deed, 'reason': 'r', ...m});

  test('une famille entière se propose sans attendre, puis s’accepte', () async {
    await a().setEnabled(true);
    final top = st.tree.persons.values.firstWhere((p) => !p.maybeLiving && p.parents.isEmpty && p.birthYear != null && p.isMale), id = top.id;
    final before = writeGedcom(st.tree.roots), n = st.tree.persons.length;
    final f = await person({'given': 'Anselme', 'surname': top.surname, 'sex': 'M', 'birth_date': 'about ${top.birthYear! - 30}', 'birth_place': 'Cluny, 71', 'occupation': 'Meunier', 'relation': 'parent', 'relative_id': id});
    final pf = f['proposal_id'] as String;
    final m = await person({'given': 'Ursule', 'surname': 'Pommerol', 'sex': 'F', 'relation': 'partner', 'relative_id': pf, 'marriage_date': 'before ${top.birthYear}'});
    final pm = m['proposal_id'] as String;
    await link({'person_id': pm, 'relation': 'parent', 'relative_id': id});
    await person({'given': 'Barnabé', 'surname': top.surname, 'sex': 'M', 'relation': 'child', 'relative_id': pf, 'other_parent_id': pm});
    expect(writeGedcom(st.tree.roots), before, reason: 'proposer ne change rien');
    expect(a().waiting.length, 4);
    final [x1, x2, x3, x4] = a().waiting;
    expect(x1.lines(st.tree).map((l) => l.$3), contains('Père de ${top.name}'));
    expect(x1.problem(st.tree), isNull);
    expect(x2.problem(st.tree), contains('Acceptez d’abord'));
    await a().accept(x2);
    expect(x2.verdict, Verdict.pending, reason: 'pas avant le père');
    expect(x4.waitsFor.map((x) => x.id), [pf, pm]);
    await a().acceptWith(x4);
    expect([x1, x2, x4].map((x) => x.verdict).toSet(), {Verdict.accepted});
    await a().accept(x3);
    final son = st.tree.persons[id]!;
    expect((son.father!.name, son.mother!.name), ('Anselme ${top.surname}', 'Ursule Pommerol'));
    expect(son.siblings.map((p) => p.firstName), ['Barnabé']);
    expect(son.father!.families.length, 1, reason: 'le couple ne se dédouble pas');
    expect(son.father!.families.single.marriage!.date!.gedcom, 'BEF ${top.birthYear}');
    expect(son.father!.birth!.citations.length, 1);
    expect(st.tree.persons.length, n + 3);
    expect(st.tree.sources.values.where((s) => s.title == deed['title']).length, 1);
    final done = await ask('list_proposals', {'state': 'accepted'});
    expect(done['proposals'].map((p) => p['person_id']), contains(son.father!.id));
    for (var i = 0; i < 4; i++) {
      st.undo();
    }
    expect(writeGedcom(st.tree.roots), before);
  });

  test('un lien proposé n’affirme rien d’autre', () async {
    await a().setEnabled(true);
    // Un père seul avec deux enfants : la mère de l'un n'est pas celle de l'autre.
    late String dad, one, two, wife;
    st.edit('x', (e) {
      dad = e.person(given: 'Paul', surname: 'Essai', sex: 'M');
      one = e.person(given: 'Un', surname: 'Essai');
      two = e.person(given: 'Deux', surname: 'Essai');
      wife = e.person(given: 'Rose', surname: 'Autre', sex: 'F');
      for (final p in [dad, one, two, wife]) {
        e.dead(p);
      }
      e.family(partners: [dad], children: [one, two]);
    });
    Person p(String id) => st.tree.persons[id]!;
    await link({'person_id': wife, 'relation': 'partner', 'relative_id': dad, 'marriage_date': '1850'});
    await a().accept(a().waiting.single);
    expect(p(dad).partners, [p(wife)]);
    expect((p(one).mother, p(two).mother), (null, null));
    await link({'person_id': wife, 'relation': 'parent', 'relative_id': one});
    await a().accept(a().waiting.single);
    expect((p(one).mother, p(one).father, p(two).mother, p(two).father), (p(wife), p(dad), null, p(dad)));
    expect(p(one).citations.length, 1);
    expect(p(dad).families.length, 2);

    // Refus immédiats.
    expect(await link({'person_id': wife, 'relation': 'parent', 'relative_id': one}), contains('existe déjà'));
    expect(await link({'person_id': wife, 'relation': 'partner', 'relative_id': dad}), contains('existe déjà'));
    expect(await link({'person_id': one, 'relation': 'parent', 'relative_id': dad, 'other_parent_id': 'unknown'}), contains('propre ancêtre'));
    expect(await link({'person_id': one, 'relation': 'sibling', 'relative_id': one}), contains('themselves'));
    expect(await person({'given': 'Trop', 'surname': 'Tard', 'relation': 'parent', 'relative_id': one}), contains('deux parents'));
    expect(await person({'given': 'Trois', 'surname': 'Essai', 'relation': 'child', 'relative_id': dad}), contains('other_parent_id'));
    expect(await person({'given': 'Trois', 'surname': 'Essai', 'relation': 'child', 'relative_id': st.root.id}), contains('may be living'));
    expect(await person({'given': 'Trois', 'surname': 'Essai', 'relation': 'child'}), contains('together'));
    expect(await person({'given': 'Trois', 'surname': 'Essai', 'birth_date': 'jadis'}), contains('birth_date'));
    expect(await link({'person_id': 'P99', 'relation': 'child', 'relative_id': dad}), contains('P99'));
    expect(a().waiting, isEmpty);

    // Une adoption garde les parents de naissance.
    await person({'given': 'Tuteur', 'surname': 'Bon', 'sex': 'M', 'relation': 'parent', 'relative_id': one, 'nature': 'adopted'});
    await a().accept(a().waiting.single);
    final t = p(one).parents.firstWhere((x) => x.firstName == 'Tuteur');
    expect((p(one).bondWith(t), p(one).bondWith(p(dad)), p(one).parents.length), (Bond.adopted, Bond.birth, 3));
    await person({'given': 'Quatre', 'surname': 'Essai', 'relation': 'child', 'relative_id': dad, 'other_parent_id': 'unknown'});
    await a().accept(a().waiting.single);
    final four = st.tree.persons.values.firstWhere((x) => x.firstName == 'Quatre');
    expect((four.father, four.mother), (p(dad), null));
    await person({'given': 'Cinq', 'surname': 'Essai', 'relation': 'sibling', 'relative_id': one});
    await a().accept(a().waiting.single);
    expect(st.tree.persons.values.firstWhere((x) => x.firstName == 'Cinq').parents.toSet(), {p(dad), p(wife)});
  });

  test('doublons, refus en chaîne et annulation', () async {
    await a().setEnabled(true);
    final p = st.tree.persons.values.firstWhere((p) => !p.maybeLiving && p.birthYear != null && p.parents.isEmpty);
    final same = {'given': p.firstName, 'surname': p.surname, 'birth_date': '${p.birthYear}'};
    expect(await person(same), allOf(contains(p.id), contains('distinct_from')));
    final like = RegExp(r'"(I\d+)"').allMatches(await person(same) as String).map((m) => m[1]!).toList();
    expect((await person({...same, 'distinct_from': like}))['state'], 'pending');
    expect(a().waiting.single.lookalikes(st.tree).map((x) => x.id), contains(p.id), reason: 'l’utilisateur le voit aussi');
    a().refuse(a().waiting);

    // Un vivant masqué ne doit pas se deviner par un refus.
    final alive = st.tree.persons.values.firstWhere((x) => x.maybeLiving && x.birthYear != null && Tools(a()).run('search_people', {'query': '${x.firstName} ${x.surname}'}, '') is Map);
    expect((await person({'given': alive.firstName, 'surname': alive.surname, 'birth_date': '${alive.birthYear}'})).toString(), isNot(contains(alive.id)));
    a().refuse(a().waiting);

    final f = (await person({'given': 'Anselme', 'surname': 'Zut', 'relation': 'parent', 'relative_id': p.id}))['proposal_id'];
    expect(await person({'given': 'Anselme', 'surname': 'Zut', 'relation': 'parent', 'relative_id': p.id, 'sex': 'M'}), contains('already proposed as $f'));
    await person({'given': 'Ode', 'surname': 'Zut', 'relation': 'parent', 'relative_id': f});
    final [x, y] = a().waiting;
    await a().accept(x);
    expect(y.problem(st.tree), isNull);
    st.undo();
    expect(y.problem(st.tree), isNotNull);
    // Le numéro libéré est repris par quelqu'un d'autre : aucun lien avec lui.
    st.edit('x', (e) => e.person(given: 'Intrus', surname: 'Autre'));
    expect(st.tree.persons[x.made]?.firstName, 'Intrus');
    expect(y.problem(st.tree), isNotNull);
    a().refuse([y]);
    final z = (await person({'given': 'Luc', 'surname': 'Zut'}))['proposal_id'];
    await person({'given': 'Eve', 'surname': 'Zut', 'relation': 'partner', 'relative_id': z});
    a().refuse([a().waiting.first]);
    expect(a().waiting.single.problem(st.tree), contains('refusé'));
    await a().acceptWith(a().waiting.single);
    expect(a().waiting.length, 1);
    expect(await person({'given': 'Bis', 'surname': 'Zut', 'relation': 'sibling', 'relative_id': z}), contains('refused'));
  });

  test('les propositions survivent à la fermeture', () async {
    final p = st.tree.persons.values.firstWhere((p) => !p.maybeLiving);
    a().propose('research', p.id, {'question': 'Q', 'state': 'todo'}, 'r', 'c');
    final next = AppState(Prefs(File('${dir.path}/reglages.json')));
    await next.open(st.path!);
    expect(next.assistant.waiting.single.data['question'], 'Q');
    final other = await File(st.path!).copy('${dir.path}/autre.ged');
    await next.open(other.path);
    expect(next.assistant.waiting, isEmpty, reason: 'un autre arbre a les siennes');
  });

  test('une vieille extension donne les outils du dernier Filiation ouvert', () async {
    if (Process.runSync('which', ['node']).exitCode != 0) return;
    await a().setEnabled(true);
    final file = RegExp(r'const FILE = (".*?");');
    final js = utf8.decode(ZipDecoder().decodeBytes(a().extension()).findFile('server/index.js')!.content as List<int>);
    final connection = jsonDecode(file.firstMatch(js)![1]!) as String;
    final old = bridgeScript(connection, tools: [{'name': 'ancien'}], instructions: 'vieux');
    final f = File('${dir.path}/index.js')..writeAsStringSync(old);
    await a().setEnabled(false);
    Future<List<dynamic>> ask() async {
      final node = await Process.start('node', [f.path]);
      final lines = node.stdout.transform(utf8.decoder).transform(const LineSplitter()).take(2).toList();
      node.stdin
        ..writeln(jsonEncode(msg('initialize', {'protocolVersion': '2025-11-25', 'capabilities': {}, 'clientInfo': {'name': 'pont'}})))
        ..writeln(jsonEncode(msg('tools/list')));
      final r = [for (final l in await lines.timeout(const Duration(seconds: 10))) jsonDecode(l)['result']];
      node.kill();
      await node.exitCode;
      return r;
    }

    final r = await ask();
    final list = r.firstWhere((x) => x['tools'] != null)['tools'] as List;
    expect(r.firstWhere((x) => x['instructions'] != null)['instructions'], isNot('vieux'));
    expect((list.firstWhere((t) => t['name'] == 'propose_record')['inputSchema']['properties'] as Map).keys, contains('image_path'));
    File(connection).writeAsStringSync('{}');
    expect(((await ask()).firstWhere((x) => x['tools'] != null)['tools'] as List).single['name'], 'ancien', reason: 'dernier recours');
  });

  test('l’extension Claude relaie, même quand Filiation est fermé', () async {
    await a().setEnabled(true);
    final zip = ZipDecoder().decodeBytes(a().extension());
    final manifest = jsonDecode(utf8.decode(zip.findFile('manifest.json')!.content as List<int>));
    expect(manifest['server']['entry_point'], 'server/index.js');
    final js = utf8.decode(zip.findFile('server/index.js')!.content as List<int>);
    expect(js.contains(door()['token'] as String), isFalse, reason: 'l’extension ne porte pas la clé');
    final f = File('${dir.path}/index.js')..writeAsStringSync(js);
    if (Process.runSync('which', ['node']).exitCode != 0) return;
    final node = await Process.start('node', [f.path]);
    final lines = node.stdout.transform(utf8.decoder).transform(const LineSplitter()).asBroadcastStream();
    Future<dynamic> say(Object m) {
      final next = lines.first;
      node.stdin.writeln(jsonEncode(m));
      return next.then(jsonDecode).timeout(const Duration(seconds: 10));
    }

    final hello = await say(msg('initialize', {'protocolVersion': '2025-11-25', 'capabilities': {}, 'clientInfo': {'name': 'pont'}}));
    expect(hello['result']['protocolVersion'], '2025-11-25');
    node.stdin.writeln(jsonEncode({'jsonrpc': '2.0', 'method': 'notifications/initialized'}));
    final over = msg('tools/call', {'name': 'tree_overview', 'arguments': {}});
    expect((await say(over))['result']['isError'], false);
    final modern = {'_meta': {'io.modelcontextprotocol/protocolVersion': '2026-07-28', 'io.modelcontextprotocol/clientCapabilities': {}}};
    expect((await say(msg('tools/call', {...modern, 'name': 'tree_overview', 'arguments': {}})))['result']['resultType'], 'complete');
    await a().setEnabled(false);
    expect((await say(msg('tools/list')))['result']['tools'].length, toolList.length);
    final shut = await say(over);
    expect(shut['result']['isError'], true);
    expect(shut['result']['content'][0]['text'], contains('open Filiation'));
    await a().setEnabled(true);
    expect((await say(over))['result']['isError'], false, reason: 'le relais retrouve Filiation');
    node.kill();
    await node.exitCode;
  });
}
