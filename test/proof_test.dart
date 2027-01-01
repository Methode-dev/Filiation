import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/proof.dart';
import 'package:filiation/model/register.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/report/writers.dart';
import 'package:flutter_test/flutter_test.dart';

FamilyTree tree(String body) => FamilyTree(parseGedcom('0 HEAD\n1 GEDC\n2 VERS 5.5.1\n$body\n0 TRLR\n'));
String who(String id, {String name = '', String sex = 'M', String? c, List<String> s = const [], String more = ''}) =>
    '0 @$id@ INDI\n1 NAME ${name.isEmpty ? '$id /Test/' : name}\n1 SEX $sex\n$more${c == null ? '' : '1 FAMC @$c@\n'}${s.map((f) => '1 FAMS @$f@\n').join()}';
String fam(String id, String h, String w, List<String> c, [String more = '']) => '0 @$id@ FAM\n1 HUSB @$h@\n1 WIFE @$w@\n${c.map((x) => '1 CHIL @$x@\n').join()}$more';
const sources = '0 @S1@ SOUR\n1 TITL Registre\n0 @S2@ SOUR\n1 TITL Table\n';
String cited([String more = '']) => '1 BIRT\n2 DATE 1800\n2 SOUR @S1@\n3 PAGE vue 4\n$more';

/// Racine R, parents P et M ; A et B parents de P, C et D parents de M.
String family({String r = '', String p = '', String married = ''}) =>
    '${who('R', c: 'F1', more: r)}${who('P', c: 'F2', s: ['F1'], more: p)}${who('M', sex: 'F', c: 'F3', s: ['F1'])}'
    '${who('A', s: ['F2'])}${who('B', sex: 'F', s: ['F2'])}${who('C', s: ['F3'])}${who('D', sex: 'F', s: ['F3'])}'
    '${fam('F1', 'P', 'M', ['R'], married)}${fam('F2', 'A', 'B', ['P'])}${fam('F3', 'C', 'D', ['M'])}$sources';

extension on FamilyTree {
  Link l(String a, String b) => (persons[a]!, persons[b]!);
  LinkState st(String a, String b) => Proofs.of(this).state(l(a, b));
  FamilyTree say(String a, String b, ProofRole role, {int? q = 3, String source = 'S1', String page = '', String remark = '', bool known = false, String passage = ''}) =>
      edit((e) => writeProof(e, l(a, b), role: role, quality: q, source: source, page: page, remark: remark, known: known, passage: passage));
  FamilyTree get again => FamilyTree(parseGedcom(writeGedcom(roots)));
}

void main() {
  setUp(() => isFrench = true);

  test('sans acte, puis à relire dès qu’un acte est cité', () {
    expect(tree(family()).st('R', 'P'), LinkState.none);
    final t = tree(family(r: cited()));
    expect((t.st('R', 'P'), t.st('R', 'M')), (LinkState.review, LinkState.review));
    expect(tree(family(r: '1 OCCU Meunier\n2 SOUR @S1@\n')).st('R', 'P'), LinkState.none, reason: 'un métier ne dit rien des parents');
    expect(tree(family(married: '1 MARR\n2 SOUR @S1@\n')).st('P', 'A'), LinkState.review, reason: 'le mariage nomme souvent les parents');
  });

  test('un acte relu qui ne dit rien n’est plus à relire', () {
    final t = tree(family(r: cited())).say('R', 'P', ProofRole.silent, page: 'vue 4');
    expect((t.st('R', 'P'), t.st('R', 'M')), (LinkState.none, LinkState.review));
  });

  test('prouver le père ne change pas la mère', () {
    final t = tree(family(r: cited())).say('R', 'P', ProofRole.proves, page: 'vue 4').again;
    expect((t.st('R', 'P'), t.st('R', 'M')), (LinkState.proven, LinkState.review));
  });

  test('la fiabilité décide entre prouvé et appuyé', () {
    final t = tree(family());
    for (final (q, want) in [(3, LinkState.proven), (2, LinkState.proven), (1, LinkState.supported), (0, LinkState.supported), (null, LinkState.supported)]) {
      expect(t.say('R', 'P', ProofRole.proves, q: q).st('R', 'P'), want, reason: '$q');
    }
    expect(t.say('R', 'P', ProofRole.supports).st('R', 'P'), LinkState.supported);
    // La fiabilité corrigée sur la citation compte, pas celle du jour de la preuve.
    final c = tree(family(r: '1 BIRT\n2 SOUR @S1@\n3 PAGE vue 4\n3 QUAY 1\n')).say('R', 'P', ProofRole.proves, page: 'vue 4');
    expect(c.st('R', 'P'), LinkState.supported);
  });

  test('une contradiction l’emporte, puis s’écarte sans disparaître', () {
    var t = tree(family()).say('R', 'P', ProofRole.proves).say('R', 'P', ProofRole.contradicts, source: 'S2');
    expect(t.st('R', 'P'), LinkState.contested);
    final bad = Proofs.of(t).proofs(t.l('R', 'P')).last;
    t = t.edit((e) => setAside(e, bad, 'Homonyme né la même année')).again;
    expect(t.st('R', 'P'), LinkState.proven);
    expect(Proofs.of(t).proofs(t.l('R', 'P')).last.aside, 'Homonyme né la même année');
  });

  test('les champs survivent à l’enregistrement', () {
    final t = tree(family()).say('R', 'P', ProofRole.proves, page: 'vue 12', remark: 'Deux lignes\net une arobase @', passage: 'fils de P Test').again;
    final p = Proofs.of(t).proofs(t.l('R', 'P')).single;
    expect((p.title, p.page, p.remark, p.passage, p.quality), ('Registre', 'vue 12', 'Deux lignes\net une arobase @', 'fils de P Test', 3));
    expect(t.persons['R']!.father!.id, 'P', reason: 'un logiciel qui ignore la balise lit toujours le lien');
    final gone = t.edit((e) => dropProof(e, p));
    expect(writeGedcom(gone.roots), writeGedcom(tree(family()).roots));
  });

  test('un chemin vaut son maillon le plus faible', () {
    final t = tree(family(p: cited())).say('R', 'P', ProofRole.proves);
    final all = Proofs.of(t), way = all.paths(t.persons['R']!, t.persons['A']!).single;
    expect([for (final l in way) l.$2.id], ['P', 'A']);
    expect(all.weakest(way), LinkState.review);
    expect(all.paths(t.persons['A']!, t.persons['R']!).single.length, 2, reason: 'dans les deux sens');
    final across = all.paths(t.persons['A']!, t.persons['C']!);
    expect(across, isEmpty, reason: 'sans ancêtre commun');
  });

  /// Implexe : A est le père de P et de M.
  String implex() => '${who('R', c: 'F1')}${who('P', c: 'F2', s: ['F1'])}${who('M', sex: 'F', c: 'F3', s: ['F1'])}${who('A', c: 'F4', s: ['F2', 'F3'])}${who('B', sex: 'F', s: ['F2'])}${who('D', sex: 'F', s: ['F3'])}${who('Y')}${who('Z', sex: 'F')}'
      '${fam('F1', 'P', 'M', ['R'])}${fam('F2', 'A', 'B', ['P'])}${fam('F3', 'A', 'D', ['M'])}${fam('F4', 'Y', 'Z', ['A'])}$sources';

  test('deux chemins sont montrés, et un ancêtre commun ne dépend d’aucun seul', () {
    final t = tree(implex()), all = Proofs.of(t), i = Impact(t.persons['R']!);
    expect(all.paths(t.persons['R']!, t.persons['A']!).length, 2);
    expect(i.of([t.l('R', 'P')]), 2, reason: 'P et B ; A, Y et Z restent reliés par M');
    expect(i.of([t.l('P', 'A')]), 0);
    expect(i.of([t.l('P', 'A'), t.l('M', 'A')]), 3, reason: 'A, Y, Z');
    expect(i.of([t.l('R', 'P'), t.l('R', 'M')]), 7);
    // Frère et sœur se rejoignent par l'ancêtre commun.
    expect(all.paths(t.persons['P']!, t.persons['M']!).map((w) => w.length), [2]);
  });

  test('un acte porte deux ou quatre liens', () {
    final t = tree(family()), l = wanted(Proofs.of(t), t.persons['R']!);
    final birth = l.firstWhere((w) => w.tag == 'BIRT' && w.owner.id == 'R'), marriage = l.firstWhere((w) => w.tag == 'MARR' && w.owner.id == 'F1');
    expect((birth.links.length, birth.impact), (2, 6));
    expect((marriage.links.length, marriage.impact), (4, 4));
    expect(l.first, birth);
    for (var i = 1; i < l.length; i++) {
      expect(l[i - 1].impact, greaterThanOrEqualTo(l[i].impact));
    }
    // Connu de la famille : plus une urgence, mais pas prouvé.
    var k = t;
    for (final x in ['P', 'M']) {
      k = k.say('R', x, ProofRole.supports, source: '', known: true, q: null);
    }
    expect(k.st('R', 'P'), LinkState.supported);
    expect(wanted(Proofs.of(k), k.persons['R']!).where((w) => w.tag == 'BIRT' && w.owner.id == 'R'), isEmpty);
  });

  test('la transcription qui nomme le parent passe devant', () {
    const text = 'L’an 1800, baptisé Pierre, fils légitime de Jean Claude Le Roux, meunier, et de Marie Dupré';
    Person p(String n) => tree(who('X', name: n)).persons['X']!;
    expect(Proofs.passage(text, p('Jean-Claude /Le Roux/')), contains('Jean Claude Le Roux'));
    expect(Proofs.passage(text, p('Marie /Dupre/')), contains('Marie Dupré'));
    expect(Proofs.passage(text, p('Marie /Le Roux/')), isNull);
    expect(Proofs.passage(text, p('/Dupré/')), isNull, reason: 'un nom seul ne suffit pas');
  });

  test('suppression, réunion et copie réduite suivent les preuves', () {
    final t = tree(family()).say('R', 'P', ProofRole.proves).say('R', 'M', ProofRole.proves, source: 'S2');
    expect(t.edit((e) => e.delete('S1')).st('R', 'P'), LinkState.none);
    final d = t.edit((e) => e.delete('P'));
    expect(writeGedcom(d.roots).split(proofTag).length, 2, reason: 'il reste celle de la mère');
    final m = tree('${family()}${who('P2', s: ['F9'])}${fam('F9', 'P2', 'M', ['R2'])}${who('R2', c: 'F9')}').say('R2', 'P2', ProofRole.proves).edit((e) => e.merge('P', 'P2'));
    expect((m.st('R2', 'P'), m.families.containsKey('F9')), (LinkState.proven, false));
    final twins = tree('${family()}${who('R2', c: 'F1')}').say('R2', 'P', ProofRole.proves).edit((e) => e.merge('R', 'R2'));
    expect(twins.st('R', 'P'), LinkState.proven);
    final now = t.edit((e) {
      for (final id in t.persons.keys) {
        if (id != 'P') e.rec(id).add('DEAT', 'Y');
      }
    });
    expect({for (final p in now.persons.values) if (p.maybeLiving) p.id}, {'P'});
    final masked = partialTree(now, {...now.persons.values}, hideLiving: true);
    expect((masked.st('R', 'P'), masked.st('R', 'M')), (LinkState.none, LinkState.proven));
  });

  test('1 000 personnes : la liste se calcule sans attente', () {
    final b = StringBuffer();
    for (var n = 1; n < 1024; n++) {
      b.write(who('I$n', sex: n.isEven ? 'M' : 'F', c: n < 512 ? 'F$n' : null, s: n > 1 ? ['F${n ~/ 2}'] : const [], more: n % 3 == 0 ? cited() : ''));
      if (n < 512) b.write(fam('F$n', 'I${2 * n}', 'I${2 * n + 1}', ['I$n']));
    }
    const register = '0 @SR@ SOUR\n1 TITL R\n1 _REGI\n2 _COMM Cluny\n2 DATE FROM 1600 TO 1950\n2 _IMGS 900\n';
    // Le meilleur de trois essais, chacun sur un arbre neuf : les autres tests
    // qui tournent en même temps ralentissent le premier venu.
    final ms = [
      for (var i = 0; i < 3; i++)
        () {
          final t = tree('$b$sources$register'), sw = Stopwatch()..start(), regs = Registers.of(t);
          final l = wanted(Proofs.of(t), t.persons['I1']!);
          for (final w in l) {
            regs.whereToLook(w);
          }
          expect(l.length, 511 + 510 ~/ 2);
          return sw.elapsedMilliseconds;
        }()
    ];
    print('liste à consolider, 1 023 personnes : $ms ms');
    expect(ms.reduce((a, b) => a < b ? a : b), lessThan(300));
  });
}
