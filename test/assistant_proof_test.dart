import 'dart:convert';
import 'dart:io';

import 'package:filiation/assistant/assistant.dart';
import 'package:filiation/assistant/proposal.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/proof.dart';
import 'package:filiation/model/register.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/report/chain.dart';
import 'package:filiation/report/report.dart';
import 'package:filiation/report/writers.dart';
import 'package:filiation/ui/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Zoé (en vie) < Paul < Jean < Luc ; la naissance de Jean est à trouver.
const _tree = '''0 HEAD
1 GEDC
2 VERS 5.5.1
1 CHAR UTF-8
0 @I1@ INDI
1 NAME Zoé /Morel/
1 SEX F
1 BIRT
2 DATE 2001
2 PLAC Secretville
1 FAMC @F1@
0 @I2@ INDI
1 NAME Paul /Morel/
1 SEX M
1 BIRT
2 DATE 4 MAY 1900
2 PLAC Cluny, 71
2 SOUR @S1@
3 PAGE vue 3
3 QUAY 3
3 DATA
4 TEXT Paul, fils de Jean Morel, meunier, et de Anne Petit
3 OBJE @M1@
1 DEAT
2 DATE 1970
1 FAMS @F1@
1 FAMC @F2@
0 @I3@ INDI
1 NAME Jean /Morel/
1 SEX M
1 BIRT
2 DATE ABT 1870
2 PLAC Tournus, 71
1 DEAT
2 DATE 1930
1 _TODO Sa naissance à Tournus
2 STAT OPEN
2 NOTE Vues 1 à 9 lues, rien
1 FAMS @F2@
1 FAMC @F3@
0 @I4@ INDI
1 NAME Anne /Petit/
1 SEX F
1 DEAT Y
1 FAMS @F2@
0 @I5@ INDI
1 NAME Luc /Morel/
1 SEX M
1 DEAT Y
1 FAMS @F3@
0 @F1@ FAM
1 HUSB @I2@
1 CHIL @I1@
0 @F2@ FAM
1 HUSB @I3@
1 WIFE @I4@
1 CHIL @I2@
0 @F3@ FAM
1 HUSB @I5@
1 CHIL @I3@
0 @S1@ SOUR
1 TITL Naissances de Cluny
0 @S2@ SOUR
1 TITL Naissances de Tournus
0 @M1@ OBJE
1 FILE acte.jpg
2 FORM jpg
0 TRLR
''';

void main() {
  late Directory dir;
  late AppState st;
  Assistant a() => st.assistant;
  setUp(() async {
    isFrench = true;
    dir = Directory.systemTemp.createTempSync('filiation-ia');
    File('${dir.path}/acte.jpg').writeAsBytesSync(img.encodeJpg(img.Image(width: 900, height: 1200)));
    final f = File('${dir.path}/arbre.ged')..writeAsStringSync(_tree);
    st = AppState(Prefs(File('${dir.path}/reglages.json')));
    isFrench = true;
    await st.open(f.path);
    st.center(st.tree.persons['I1']!);
    await a().begin(dir);
    await a().setEnabled(true);
  });
  tearDown(() async {
    await st.flush();
    await a().setEnabled(false);
    dir.deleteSync(recursive: true);
  });

  Future<dynamic> ask(String tool, [Map<String, dynamic> args = const {}]) async {
    final door = jsonDecode(File('${dir.path}/connexion-ia.json').readAsStringSync()) as Map, http = HttpClient();
    final q = await http.post('127.0.0.1', door['port'] as int, '/mcp');
    q.headers
      ..set('Authorization', 'Bearer ${door['token']}')
      ..contentType = ContentType.json;
    q.write(jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'tools/call', 'params': {'name': tool, 'arguments': {...args, if (tool.startsWith('propose_')) 'reason': 'Vu.'}}}));
    final r = jsonDecode(await utf8.decodeStream(await q.close()))['result'];
    http.close();
    final text = r['content'].last['text'] as String;
    return r['isError'] == true ? 'ERREUR $text' : jsonDecode(text);
  }

  Person who(String id) => st.tree.persons[id]!;
  String file() => writeGedcom(st.tree.roots);
  Future<Proposal> doIt(String tool, Map<String, dynamic> args) async {
    final before = file(), r = await ask(tool, args);
    expect(r, isA<Map<String, dynamic>>(), reason: '$tool : $r');
    expect(file(), before, reason: 'rien ne change avant l’accord');
    final x = a().waiting.last;
    expect(x.lines(st.tree), isNotEmpty);
    expect(Proposal.fromJson(jsonDecode(jsonEncode(x.toJson())))!.lines(st.tree), x.lines(st.tree));
    await a().accept(x);
    expect(x.verdict, Verdict.accepted, reason: '${x.problem(st.tree)}');
    final after = file();
    expect(writeGedcom(parseGedcom(after)), after);
    st.undo();
    expect(file(), before);
    st.redo();
    return x;
  }

  test('dire ce qu’un acte prouve, parent par parent', () async {
    final way = (await ask('get_proof_path', {'person_id': 'I5'}))['paths'].single;
    expect([way['weakest'], way['hidden_links'], for (final l in way['links']) l['state']], ['none', 1, 'hidden', 'review', 'none']);
    expect(jsonEncode(way), isNot(anyOf(contains('Zoé'), contains('2001'), contains('Secretville'))));
    expect(way['links'][1]['records_to_review'].single['seems_to_name_the_parent'], contains('Jean Morel'));

    const base = {'person_id': 'I2', 'parent_id': 'I3', 'source_id': 'S1'};
    for (final (args, why) in [
      ({...base, 'role': 'proves'}, 'exact "passage"'), ({...base, 'role': 'proves', 'passage': 'fils de Jacques Morel'}, 'not in the transcription'), //
      ({...base, 'role': 'silent', 'source_id': 'S2'}, 'not cited'), ({...base, 'role': 'silent', 'parent_id': 'I5'}, 'not a parent'), ({...base, 'role': 'silent', 'person_id': 'I1', 'parent_id': 'I2'}, 'may be living')
    ]) {
      expect(await ask('propose_link_proof', args), allOf(startsWith('ERREUR'), contains(why)));
    }
    expect(a().waiting, isEmpty);

    final x = await doIt('propose_link_proof', {...base, 'role': 'proves', 'passage': 'fils de Jean Morel, meunier'});
    expect(x.id, startsWith('P_L_'));
    final all = Proofs.of(st.tree), l = (who('I2'), who('I3'));
    expect([all.state(l), all.state((who('I2'), who('I4')))], [LinkState.proven, LinkState.review], reason: 'la mère reste à relire');
    await doIt('propose_link_proof', {...base, 'role': 'supports', 'passage': 'fils de Jean Morel'});
    expect(Proofs.of(st.tree).proofs((who('I2'), who('I3'))).map((p) => p.role), [ProofRole.supports], reason: 'le même acte ne compte pas deux fois');
  });

  test('un registre, ses lectures et la liste à consolider', () async {
    final first = await ask('list_weak_links', {'only': 'missing'});
    final jean = (first['records'] as List).firstWhere((r) => r['person_id'] == 'I3');
    expect([jean['action'], jean['ancestors_depending_on_it'], jean['registers']], ['find', 1, isEmpty]);
    expect(jsonEncode(first), isNot(contains('I1 ')), reason: 'les liens d’une personne en vie sont tus');

    final x = await doIt('propose_register', {'source_id': 'S2', 'towns': ['Tournus, 71'], 'records': ['birth'], 'from_year': 1860, 'to_year': 1880, 'images': 60, 'url': 'https://archives.example/r'});
    expect(x.id, startsWith('P_G_'));
    expect(await ask('propose_register', {'source_id': 'S2', 'images': 60}), contains('change nothing'));
    expect(await ask('propose_register', {'title': 'naissances de tournus', 'towns': ['Tournus']}), contains('give source_id "S2"'));
    expect((await ask('list_registers'))['registers'].single['records_to_look_for'], 1);

    const read = {'register_id': 'S2', 'from_image': 1, 'to_image': 9};
    for (final (args, why) in [
      (read, 'Give "searches"'), ({...read, 'type': 'complete', 'searches': [{'person_id': 'I3', 'event': 'birth'}]}, 'only for a targeted'), //
      ({...read, 'to_image': 99, 'type': 'complete'}, 'has 60 images'), ({...read, 'searches': [{'person_id': 'I2', 'event': 'birth'}]}, 'already sourced'), ({...read, 'register_id': 'S1', 'type': 'complete'}, 'not described')
    ]) {
      expect(await ask('propose_register_reading', args), allOf(startsWith('ERREUR'), contains(why)));
    }
    // Reprise du journal : le texte d'origine reste.
    await doIt('propose_register_reading', {...read, 'searches': [{'person_id': 'I3', 'question': 'Sa naissance à Tournus'}], 'result': 'Rien'});
    final q = who('I3').research.single;
    expect([q.question, q.result, q.node.text(researchIdTag)], ['Sa naissance à Tournus', 'Vues 1 à 9 lues, rien', isNotNull]);
    expect(((await ask('list_weak_links', {'only': 'missing'}))['records'] as List).firstWhere((r) => r['person_id'] == 'I3')['registers'].single['left_to_read'], 51);
    await doIt('propose_register_reading', {...read, 'from_image': 10, 'to_image': 60, 'type': 'complete', 'markers': [{'image': 10, 'date': 'January 1863'}]});
    final sheet = await ask('get_register', {'register_id': 'S2'});
    expect([sheet['people_to_look_for'].single['status'], sheet['readings'].length, sheet['markers'].single['image']], ['not in this register', 2, 10]);

    final y = await doIt('propose_register', {'title': 'Mariages de Tournus', 'towns': ['Tournus, 71'], 'records': ['marriage'], 'repository': 'AD 71'});
    expect([y.subject(st.tree), Registers.of(st.tree).all.length], ['Mariages de Tournus', 2]);
  });

  test('le chemin s’enregistre en PDF, avec l’image et sans les vivants', () async {
    await doIt('propose_link_proof', {'person_id': 'I2', 'parent_id': 'I3', 'source_id': 'S1', 'role': 'proves', 'passage': 'fils de Jean Morel'});
    final all = Proofs.of(st.tree), way = all.paths(who('I1'), who('I5')).single;
    final r = chainReport(all, way, who('I1'), st.mediaPath, hideLiving: true), text = [r.subtitle, for (final b in r.blocks) switch (b) { Heading h => h.text, Para p => p.plain, _ => '' }].join('\n');
    expect(text, allOf(contains('fils de Jean Morel'), contains('sans acte'), isNot(contains('Zoé')), isNot(contains('2001'))));
    expect(r.blocks.whereType<Picture>().single.path, '${dir.path}/acte.jpg');
    expect(chainReport(all, way, who('I1'), st.mediaPath).subtitle, contains('Zoé'));
    TestWidgetsFlutterBinding.ensureInitialized();
    final pdf = await writeReport(r, ReportFormat.pdf);
    expect(latin1.decode(pdf.sublist(0, 5)), '%PDF-');
    if (Platform.environment['SHOTS'] case final s?) File('$s/chemin.pdf').writeAsBytesSync(pdf);
  });
}
