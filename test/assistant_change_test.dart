import 'dart:convert';
import 'dart:io';

import 'package:filiation/assistant/assistant.dart';
import 'package:filiation/assistant/proposal.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/bond.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/ui/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

const _tree = '''0 HEAD
1 GEDC
2 VERS 5.5.1
1 CHAR UTF-8
0 @I1@ INDI
1 NAME Jean /Morel/
1 NAME Jehan /Moreau/
1 SEX M
1 BIRT
2 DATE 12 MAR 1812
2 PLAC Cluny, 71
3 MAP
4 LATI N46.4
4 LONG E4.6
2 SOUR @S1@
3 PAGE vue 3
2 ASSO @I6@
3 RELA Témoin
1 OCCU Meunier
1 OCCU Maire
1 DEAT
2 DATE 1874
1 NOTE Une note
1 _TODO Son mariage
2 STAT OPEN
1 FAMS @F1@
0 @I2@ INDI
1 NAME Anne /Petit/
1 SEX F
1 BIRT
2 DATE 1815
1 DEAT Y
1 FAMS @F1@
0 @I3@ INDI
1 NAME Paul /Morel/
1 SEX M
1 BIRT
2 DATE 1840
2 PLAC Cluni
1 DEAT Y
1 FAMC @F1@
0 @I4@ INDI
1 NAME Rose /Morel/
1 SEX F
1 BIRT
2 DATE 1842
1 DEAT Y
1 FAMC @F1@
0 @I5@ INDI
1 NAME Jean /Morel/
1 SEX M
1 BIRT
2 DATE 1812
1 OCCU Garde
1 DEAT Y
0 @I6@ INDI
1 NAME Luc /Roy/
1 SEX M
1 BIRT
2 DATE 1800
1 DEAT Y
0 @I7@ INDI
1 NAME Zoé /Vivante/
1 SEX F
1 BIRT
2 DATE 2001
2 PLAC Secretville
2 SOUR @S3@
0 @F1@ FAM
1 HUSB @I1@
1 WIFE @I2@
1 CHIL @I3@
1 CHIL @I4@
1 MARR
2 DATE 1838
2 SOUR @S2@
0 @S1@ SOUR
1 TITL Registre
1 REPO
2 CALN 4 E 1
0 @S2@ SOUR
1 TITL Registre de Cluny
1 AUTH Mairie
0 @S3@ SOUR
1 TITL Livret privé
0 TRLR
''';

void main() {
  late Directory dir;
  late AppState st;
  Assistant a() => st.assistant;
  setUp(() async {
    isFrench = true;
    dir = Directory.systemTemp.createTempSync('filiation-ia');
    final f = File('${dir.path}/arbre.ged')..writeAsStringSync(_tree);
    st = AppState(Prefs(File('${dir.path}/reglages.json')));
    isFrench = true;
    await st.open(f.path);
    await a().begin(dir);
    await a().setEnabled(true);
  });
  tearDown(() async {
    await st.flush();
    await a().setEnabled(false);
    dir.deleteSync(recursive: true);
  });

  Future<dynamic> raw(String tool, Map<String, dynamic> args) async {
    final door = jsonDecode(File('${dir.path}/connexion-ia.json').readAsStringSync()) as Map, http = HttpClient();
    final q = await http.post('127.0.0.1', door['port'] as int, '/mcp');
    q.headers
      ..set('Authorization', 'Bearer ${door['token']}')
      ..contentType = ContentType.json;
    q.write(jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'tools/call', 'params': {'name': tool, 'arguments': args}}));
    final r = jsonDecode(await utf8.decodeStream(await q.close()));
    http.close();
    return r['result'];
  }

  Future<dynamic> ask(String tool, [Map<String, dynamic> args = const {}]) async {
    final r = await raw(tool, {...args, if (tool.startsWith('propose_')) 'reason': 'Vu.'}), text = r['content'].last['text'] as String;
    return r['isError'] == true ? 'ERREUR $text' : jsonDecode(text);
  }

  Person who(String id) => st.tree.persons[id]!;
  String file() => writeGedcom(st.tree.roots);

  /// Aucun lien vers une fiche absente, et le fichier se relit pareil.
  void sound() {
    final ids = {for (final r in st.tree.roots) r.xref}.nonNulls.toSet();
    void walk(GedNode n) {
      if (n.pointer != null) expect(ids, contains(n.pointer), reason: '${n.tag} ${n.value}');
      n.children.forEach(walk);
    }

    st.tree.roots.forEach(walk);
    expect(writeGedcom(parseGedcom(file())), file());
  }

  /// Propose, vérifie que rien ne bouge, accepte, puis annule et refait.
  Future<Proposal> doIt(String tool, Map<String, dynamic> args) async {
    final before = file(), r = await ask(tool, args);
    expect(r, isA<Map<String, dynamic>>(), reason: '$tool $args : $r');
    expect(file(), before, reason: 'rien ne change avant l’accord');
    final x = a().waiting.last;
    expect(x.title(st.tree), isNotEmpty);
    expect(x.lines(st.tree), isNotEmpty, reason: tool);
    expect(Proposal.fromJson(jsonDecode(jsonEncode(x.toJson())))!.lines(st.tree), x.lines(st.tree));
    await a().accept(x);
    expect(x.verdict, Verdict.accepted, reason: '$tool ${x.problem(st.tree)}');
    final after = file();
    expect(after, isNot(before), reason: tool);
    sound();
    st.undo();
    expect(file(), before, reason: 'l’annulation rend tout');
    st.redo();
    expect(file(), after);
    return x;
  }

  test('modifier une fiche et ses faits', () async {
    await doIt('propose_person_change', {'person_id': 'I1', 'given': 'Jean Marie', 'sex': 'M', 'add_other_name': 'Jeannot /Morel/', 'note': 'Nouvelle'});
    expect([who('I1').name, who('I1').note, who('I1').otherNames], ['Jean Marie Morel', 'Nouvelle', ['Jehan Moreau', 'Jeannot Morel']]);
    await doIt('propose_person_change', {'person_id': 'I1', 'clear': ['note'], 'add_birth_status': 'natural'});
    expect([who('I1').note, who('I1').status(BirthStatus.natural)], [null, true]);

    final x = await doIt('propose_fact_change', {'person_id': 'I1', 'fact_id': 'BIRT#1', 'date': '13 March 1812', 'place': 'Mâcon, 71', 'source': {'title': 'Registre', 'page': 'vue 4'}});
    expect(x.lines(FamilyTree(parseGedcom(_tree))).map((l) => l.$1), containsAll(['Date', 'Lieu']));
    final b = who('I1').birth!;
    expect([b.node.text('DATE'), b.place, b.node.child('PLAC')!.children, b.citations.length], ['13 MAR 1812', 'Mâcon, 71', isEmpty, 2]);
    await doIt('propose_fact_change', {'person_id': 'I1', 'fact_id': 'BIRT#1', 'clear': ['place']});
    expect(who('I1').birth!.node.child('PLAC'), isNull);
    await doIt('propose_fact_change', {'person_id': 'I1', 'fact_id': 'DEAT#1', 'clear': ['date']});
    expect(who('I1').isDead, isTrue, reason: 'le décès reste connu, sans date');
    await doIt('propose_fact_change', {'person_id': 'I1', 'fact_id': 'OCCU#2', 'type': 'TITL'});
    expect(who('I1').event('TITL')!.detail, 'Maire');
    await doIt('propose_fact_change', {'family_id': 'F1', 'fact_id': 'MARR#1', 'date': '1839'});

    for (final (args, why) in [
      ({'person_id': 'I1', 'fact_id': 'OCCU#1'}, 'change nothing'), ({'person_id': 'I1', 'fact_id': 'OCCU#9', 'date': '1900'}, 'No event'), //
      ({'person_id': 'I1', 'fact_id': 'OCCU#1', 'type': 'BIRT'}, 'déjà ce fait'), ({'person_id': 'I1', 'fact_id': 'OCCU#1', 'type': 'MARR'}, 'belongs to a couple'),
      ({'person_id': 'I1', 'fact_id': 'OCCU#1', 'date': 'jadis'}, 'not understood'), ({'person_id': 'I1', 'fact_id': 'OCCU#1', 'date': '1850', 'clear': ['date']}, 'both given and cleared'),
      ({'person_id': 'I1', 'fact_id': 'OCCU#1', 'clear': ['tout']}, 'must be one of'), ({'person_id': 'I7', 'fact_id': 'BIRT#1', 'date': '1900'}, 'may be living')
    ]) {
      expect(await ask('propose_fact_change', args), allOf(startsWith('ERREUR'), contains(why)));
    }
  });

  test('retirer, une chose à la fois', () async {
    Future<Proposal> cut(String what, Map<String, dynamic> m) => doIt('propose_removal', {'what': what, ...m});
    await cut('other_name', {'person_id': 'I1', 'name': 'Jehan Moreau'});
    await cut('witness', {'person_id': 'I1', 'fact_id': 'BIRT#1', 'name': 'Luc Roy'});
    expect(who('I1').witnesses(who('I1').birth), isEmpty);
    await cut('citation', {'person_id': 'I1', 'fact_id': 'BIRT#1', 'source_id': 'S1'});
    expect([who('I1').birth!.citations, st.tree.sources.length], [isEmpty, 3]);
    await cut('note', {'person_id': 'I1'});
    await cut('research', {'person_id': 'I1', 'question': 'son mariage'});
    expect(st.tree.research, isEmpty);
    await cut('fact', {'person_id': 'I1', 'fact_id': 'OCCU#1'});
    expect(who('I1').occupations, ['Maire']);

    // Rose perd son père et garde sa mère ; Paul garde les deux.
    await cut('parent', {'person_id': 'I4', 'other_id': 'I1'});
    expect([who('I4').father, who('I4').mother?.id], [null, 'I2']);
    expect([who('I3').father?.id, who('I3').mother?.id], ['I1', 'I2']);
    await cut('partner', {'family_id': 'F1', 'other_id': 'I2'});
    expect([who('I1').partners, who('I3').parents.map((p) => p.id)], [isEmpty, ['I1']]);
    await cut('couple', {'family_id': 'F1'});
    expect([who('I3').parents, who('I1').event('MARR')], [isEmpty, null]);
    final x = await cut('person', {'person_id': 'I1'});
    expect(st.tree.persons.containsKey('I1'), isFalse);
    expect(x.lines(FamilyTree(parseGedcom(_tree))).map((l) => l.$1), containsAll(['Faits perdus', 'Conjoints détachés', 'Enfants détachés']));
    await cut('source', {'source_id': 'S2'});
    expect(st.tree.sources.keys, ['S1', 'S3']);

    for (final (args, why) in [
      ({'what': 'person'}, 'person_id'), ({'what': 'fact', 'person_id': 'I2'}, 'fact_id'), ({'what': 'person', 'person_id': 'I7'}, 'may be living'), //
      ({'what': 'parent', 'person_id': 'I3', 'other_id': 'I6'}, 'changé'), ({'what': 'source', 'source_id': 'S3'}, 'No source'), ({'what': 'note', 'person_id': 'I2'}, 'changé'),
      ({'what': 'tout', 'person_id': 'I2'}, 'must be one of')
    ]) {
      expect(await ask('propose_removal', args), allOf(startsWith('ERREUR'), contains(why)), reason: '$args');
    }
  });

  test('réunir, corriger partout, liens, témoins et sources', () async {
    await doIt('propose_merge', {'keep_id': 'I1', 'drop_id': 'I5'});
    expect([st.tree.persons.containsKey('I5'), who('I1').occupations], [false, ['Meunier', 'Maire', 'Garde']]);
    expect(await ask('propose_merge', {'keep_id': 'I1', 'drop_id': 'I2'}), startsWith('ERREUR'));
    expect(await ask('propose_merge', {'keep_id': 'I1', 'drop_id': 'I3'}), contains('ne sont pas des doublons'));
    await doIt('propose_merge', {'keep_id': 'S1', 'drop_id': 'S2'});
    expect([st.tree.sources['S1']!.uses.length, st.tree.sources['S1']!.author, st.tree.sources['S1']!.callNumber], [2, 'Mairie', '4 E 1']);

    final v = await ask('list_values', {'kind': 'place'});
    expect(jsonEncode(v), allOf(contains('Cluni'), isNot(contains('Secretville'))));
    expect(await ask('propose_replace_value', {'kind': 'place', 'from': ['Secretville'], 'to': 'X'}), contains('is not in the tree'));
    await doIt('propose_replace_value', {'kind': 'place', 'from': ['Cluni'], 'to': 'Cluny, 71'});
    expect(who('I3').birth!.place, 'Cluny, 71');

    await doIt('propose_link_change', {'person_id': 'I4', 'parent_id': 'I1', 'nature': 'adopted'});
    expect([who('I4').bondWith(who('I1')), who('I4').bondWith(who('I2'))], [Bond.adopted, Bond.birth]);
    await doIt('propose_removal', {'what': 'parent', 'person_id': 'I4', 'other_id': 'I2'});
    expect(who('I4').bondWith(who('I1')), Bond.adopted, reason: 'le lien qui reste garde sa nature');

    await doIt('propose_witness', {'family_id': 'F1', 'fact_id': 'MARR#1', 'name': 'Guy Noir', 'role': 'witness'});
    await doIt('propose_witness', {'family_id': 'F1', 'fact_id': 'MARR#1', 'witness_id': 'I6', 'role': 'other', 'other_role': 'Voisin'});
    final f = st.tree.families['F1']!;
    expect([for (final w in f.witnesses(f.marriage)) '${w.name} ${w.label}'], ['Guy Noir Témoin', 'Luc Roy Voisin']);
    expect(await ask('propose_witness', {'family_id': 'F1', 'fact_id': 'MARR#1', 'witness_id': 'I6', 'role': 'witness'}), contains('déjà nommée'));

    await doIt('propose_source_change', {'source_id': 'S1', 'title': 'État civil', 'repository': 'Archives', 'clear': ['author']});
    final s = st.tree.sources['S1']!;
    expect([s.title, s.author, s.repository, s.callNumber], ['État civil', null, 'Archives', '4 E 1']);
    expect((await ask('get_source', {'source_id': 'S1'}))['cited_by'], hasLength(2));
    expect(await ask('get_source', {'source_id': 'S3'}), startsWith('ERREUR'));

    await ask('propose_research_progress', {'person_id': 'I1', 'question': 'Son mariage', 'new_question': 'Son contrat', 'repository': 'Notaire'});
    await a().accept(a().waiting.last);
    expect([who('I1').research.single.question, who('I1').research.single.repository], ['Son contrat', 'Notaire']);
  });

  test('image : jointe à la preuve, puis relue par l’assistant', () async {
    final pic = File('${dir.path}/ailleurs.png')..writeAsBytesSync(img.encodePng(img.Image(width: 40, height: 30)));
    expect(await ask('get_proof_image', {'person_id': 'I1', 'fact_id': 'BIRT#1'}), contains('No image'));
    expect(await ask('propose_image', {'person_id': 'I1', 'fact_id': 'OCCU#1', 'image_path': pic.path}), contains('no such source'));
    await doIt('propose_image', {'person_id': 'I1', 'fact_id': 'BIRT#1', 'image_path': pic.path});
    final c = who('I1').birth!.citations.single, m = st.tree.mediaOf(c).single;
    expect([c.hasImage, st.mediaPath(m) != pic.path, File(st.mediaPath(m)!).existsSync()], [true, true, true]);
    final r = await raw('get_proof_image', {'person_id': 'I1', 'fact_id': 'BIRT#1'});
    expect([r['isError'], r['content'][0]['type'], r['content'][0]['mimeType']], [false, 'image', 'image/jpeg']);
    await doIt('propose_image', {'person_id': 'I2', 'image_path': pic.path});
    final label = (await ask('get_person', {'person_id': 'I2'}))['images'].single;
    await doIt('propose_removal', {'what': 'image', 'person_id': 'I2', 'name': label});
    expect(who('I2').media, isEmpty);

    // Le fichier disparaît avant la relecture : rien ne casse.
    await ask('propose_image', {'person_id': 'I2', 'image_path': pic.path});
    final x = a().waiting.last;
    pic.deleteSync();
    await a().accept(x);
    expect([x.verdict, x.problem(st.tree)], [Verdict.pending, contains('n’est plus à sa place')]);
  });

  test('une fiche modifiée entre-temps bloque la proposition ; un fait déplacé, non', () async {
    await ask('propose_removal', {'what': 'person', 'person_id': 'I5'});
    await ask('propose_removal', {'what': 'fact', 'person_id': 'I1', 'fact_id': 'OCCU#2'});
    await ask('propose_removal', {'what': 'fact', 'person_id': 'I1', 'fact_id': 'OCCU#1'});
    expect([for (final x in a().waiting) x.data['fact'] ?? x.owner], ['I5', 'OCCU#2', 'OCCU#1']);
    final [person, second, first] = a().waiting;
    st.edit('x', (e) => e.rec('I5').add('OCCU', 'Roi'));
    expect(person.problem(st.tree), contains('changé'));
    await a().accept(person);
    expect(st.tree.persons.containsKey('I5'), isTrue);
    await a().accept(first);
    expect(second.problem(st.tree), isNull, reason: 'OCCU#2 est devenu OCCU#1');
    await a().accept(second);
    expect(who('I1').occupations, isEmpty);
    // Retirer un enfant ne bloque pas le retrait de sa mère.
    await ask('propose_removal', {'what': 'person', 'person_id': 'I3'});
    await ask('propose_removal', {'what': 'person', 'person_id': 'I2'});
    for (final x in a().waiting.where((x) => x != person).toList()) {
      await a().accept(x);
      expect(x.verdict, Verdict.accepted);
    }
    sound();
  });

  test('références : données, comprises, et sans effet sur une proposition en attente', () async {
    final jean = await ask('get_person', {'person_id': 'ID_MOR_001'});
    expect([jean['id'], jean['reference']], ['I1', 'ID_MOR_001']);
    final found = await ask('search_people', {'query': 'id_roy_1'});
    expect(found['people'].single['id'], 'I6');
    // Un vivant reste masqué, sous sa référence aussi.
    expect(jsonEncode(await ask('search_people', {'query': 'id_viv_1'})), isNot(contains('Zoé')));
    expect(await ask('propose_removal', {'what': 'person', 'person_id': 'ID_VIV_001'}), contains('may be living'));
    final gone = await ask('propose_removal', {'what': 'person', 'person_id': 'ID_MOR_004'});
    expect(gone['proposal_id'], 'P_P_001');
    final ids = [
      for (final (tool, args) in [
        ('propose_fact_change', {'person_id': 'I1', 'fact_id': 'BIRT#1', 'date': '1811'}), ('propose_fact_change', {'family_id': 'F1', 'fact_id': 'MARR#1', 'date': '1837'}), //
        ('propose_fact_change', {'person_id': 'I1', 'fact_id': 'DEAT#1', 'date': '1875'}), ('propose_removal', {'what': 'fact', 'person_id': 'I1', 'fact_id': 'OCCU#1'}),
        ('propose_removal', {'what': 'parent', 'person_id': 'I4', 'other_id': 'ID_PET_001'}), ('propose_source_change', {'source_id': 'S1', 'title': 'X'}),
        ('propose_fact_change', {'person_id': 'I3', 'fact_id': 'BIRT#1', 'date': '1841'})
      ])
        (await ask(tool, args))['proposal_id']
    ];
    expect(ids, ['P_N_001', 'P_M_001', 'P_D_001', 'P_F_001', 'P_L_001', 'P_C_001', 'P_N_002']);
    // La première modification écrit les références : rien ne se périme.
    await a().accept(a().waiting.firstWhere((x) => x.id == 'P_N_002'));
    expect(st.tree.refs.unwritten, isEmpty);
    expect([for (final x in a().waiting) x.problem(st.tree)], everyElement(isNull));
    expect(await ask('withdraw_proposal', {'proposal_ids': ['p_m_001']}), {'withdrawn': ['P_M_001']});
  });

  test('l’assistant reprend ses propositions, pas celles des autres', () async {
    await ask('propose_removal', {'what': 'note', 'person_id': 'I1'});
    final mine = a().waiting.single;
    final other = a().propose('research', 'I1', {'question': 'Q', 'state': 'todo'}, 'r', 'un autre');
    expect(await ask('withdraw_proposal', {'proposal_ids': [other.id]}), contains('another assistant'));
    expect(await ask('withdraw_proposal', {'proposal_ids': ['P99']}), contains('Not waiting'));
    expect(await ask('withdraw_proposal', {'proposal_ids': [mine.id]}), {'withdrawn': [mine.id]});
    expect(a().waiting, [other]);
  });

  test('sur l’arbre d’exemple : chaque retrait laisse un arbre sain', () async {
    final whole = FamilyTree(parseGedcom(File('assets/exemple.ged').readAsStringSync()));
    Proposal make(String owner, Map<String, dynamic> data) => Proposal(id: 'P1', kind: 'change', owner: owner, data: {'op': 'remove', ...data}, reason: '', client: '', at: DateTime(2026));
    var n = 0;
    for (final p in whole.persons.values.take(120)) {
      for (final x in [
        make(p.id, {'what': 'person', 'was': stamp(p)}), for (final q in p.parents) make(p.id, {'what': 'parent', 'other': q.id}), //
        for (final e in p.events.take(1)) make(p.id, {'what': 'fact', 'fact': factKey(p, e), 'was': flatNode(e.node)}),
      ]) {
        expect(x.problem(whole), isNull);
        final after = whole.edit((e) => x.apply(e, whole)), ids = {for (final r in after.roots) r.xref};
        void walk(GedNode g) {
          if (g.pointer != null) expect(ids, contains(g.pointer));
          g.children.forEach(walk);
        }

        after.roots.forEach(walk);
        if (x.data['what'] == 'parent') {
          final now = after.persons[p.id]!;
          expect({for (final q in now.parents) q.id}, {for (final q in p.parents) if (q.id != x.data['other']) q.id});
          expect(after.persons[x.data['other']]!.children.length, whole.persons[x.data['other']]!.children.length - 1);
        }
        n++;
      }
    }
    expect(n, greaterThan(250));
  });
}
