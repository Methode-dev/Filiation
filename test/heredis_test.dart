import 'dart:io';

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/import/foreign.dart';
import 'package:filiation/import/heredis.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/model/witness.dart';
import 'package:flutter_test/flutter_test.dart';

import 'heredis_sample.dart';

void main() {
  late Directory dir;
  setUp(() {
    isFrench = true;
    dir = Directory.systemTemp.createTempSync('filiation-heredis');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// L'arbre tel qu'il sera relu depuis le GEDCOM enregistré.
  FamilyTree tree(Imported i) => FamilyTree(parseGedcom(writeGedcom(i.roots)));

  test('dossier .hmw : personnes, unions, faits, témoins, preuves', () {
    final path = writeSample(dir), before = File('$path/Morel.heredis').readAsBytesSync();
    final got = readHeredis(path), t = tree(got);
    Person who(int id) => t.persons['I$id']!;
    final jean = who(10);

    expect(got.rootId, 'I20');
    expect({for (final (l, n) in got.counts) l: n}, {'personnes': 9, 'unions': 2, 'événements': 6, 'sources': 1, 'médias': 2});
    expect((jean.name, jean.sex, who(11).sex, who(24).sex), ('Jean Marie MOREL', 'M', 'F', 'U'));
    expect(jean.otherNames, ['Jehan BLANC']);
    expect(jean.note, 'Première ligne\nmail@exemple.fr');
    expect(jean.occupations, ['Meunier', 'Maire']);
    expect(who(11).occupations, ['Couturière']);

    // Parents : par l'union, par le couple, par la mère seule.
    expect((who(20).father, who(20).mother), (jean, who(11)));
    expect((who(22).father, who(22).mother), (jean, who(12)));
    expect((who(23).father, who(23).mother), (null, who(12)));
    expect(who(25).mother, who(11));
    expect([for (final c in t.families['F100']!.children) c.id], ['I21', 'I20', 'I25']);
    expect([for (final f in jean.node.all('FAMS')) f.pointer], ['F101', 'F100'], reason: 'l’ordre des unions noté dans Heredis');
    expect(who(24).father, isNull);

    expect([for (final e in jean.events) e.tag], ['BIRT', 'BAPM', 'EVEN', 'DEAT', 'BURI', 'OCCU', 'OCCU']);
    expect(jean.birth!.node.text('DATE'), '12 MAR 1812');
    expect(jean.birth!.place, 'Cluny, Saône-et-Loire, Bourgogne, France');
    expect(jean.birth!.node.child('PLAC')!.child('MAP')!.text('LATI'), 'N46.4343');
    expect(jean.birth!.note, 'Lieu-dit : Le Moulin');
    final death = jean.event('DEAT')!;
    expect((death.node.text('CAUS'), death.node.text('AGE'), death.date!.gedcom), ('Fièvre', '62 ans', 'ABT 1874'));
    final odd = jean.event('EVEN')!;
    expect((odd.label, odd.place), ('Élu au conseil', null));
    final wedding = t.families['F100']!.event('MARR')!;
    expect(wedding.date!.year, 1803);

    final w = t.families['F100']!.witnesses(wedding).single;
    expect((w.person, w.role, w.node.text('NOTE')), (who(24), Role.witness, 'voisin'));
    expect(jean.witnesses(jean.event('BAPM')).single.role, Role.godmother);
    expect(who(23).witnesses().single.label, 'Tuteur');
    expect(who(25).witnesses(), isEmpty, reason: 'un doublon possible n’est pas un lien');

    final c = jean.birth!.citations.single, s = t.sources[c.sourceId]!;
    expect((s.title, s.repository, s.callNumber), ('Registre de Cluny', 'Archives de Saône-et-Loire', '4 E 137'));
    expect((c.page, c.quote, c.hasImage), ('vue 3', 'L’an mil huit cent', true));
    expect(who(11).citations.single.page, 'vue 9');
    expect(jean.media.first.file, endsWith('Medias/portrait.jpg'), reason: 'le média principal d’abord, retrouvé dans le dossier');
    expect(got.remarks.join('\n'), allOf(contains('introuvables à leur emplacement d’origine : 1.'), contains('filiation n’est pas reprise : 1.'), contains('Notes privées dans Heredis : 1.'), contains('non reprises : 1.')));

    expect(File('$path/Morel.heredis').readAsBytesSync(), before, reason: 'le fichier Heredis ne change pas');
    expect(Directory(path).listSync().length, 2);
  }, skip: !hasSqlite);

  test('tout l’arbre d’exemple, écrit en Heredis puis relu', () {
    final a = FamilyTree(parseGedcom(File('assets/exemple.ged').readAsStringSync()));
    int n(String id) => int.parse(id.substring(1));
    String q(String? s) => s == null ? 'NULL' : "'${s.replaceAll("'", "''")}'";
    final names = {for (final p in a.persons.values) p.surname}.toList();
    final sql = StringBuffer(schema);
    for (final (i, s) in names.indexed) {
      sql.writeln('INSERT INTO Noms (CodeID,Nom) VALUES (${i + 1},${q(s)});');
    }
    for (final p in a.persons.values) {
      final f = p.parentFamilies.firstOrNull;
      sql.writeln('INSERT INTO Individus (CodeID,XrefUnionParents,XrefPere,XrefMere,XrefNom,Prenoms,Sexe) VALUES '
          '(${n(p.id)},${f == null ? 0 : n(f.id)},${p.father == null ? 0 : n(p.father!.id)},${p.mother == null ? 0 : n(p.mother!.id)},${names.indexOf(p.surname) + 1},${q(p.given)},${p.isFemale ? 102 : 109});');
    }
    for (final f in a.families.values) {
      int? at(String tag) => switch (f.node.child(tag)?.pointer) { final String x => n(x), _ => null };
      sql.writeln('INSERT INTO Unions (CodeID,XrefEpoux,XrefEpouse) VALUES (${n(f.id)},${at('HUSB') ?? 0},${at('WIFE') ?? 0});');
      for (final (i, c) in f.children.indexed) {
        sql.writeln('INSERT INTO OrdreEnfants VALUES (${n(c.id)},$i);');
      }
    }
    const codes = {'BIRT': 4, 'BAPM': 8, 'DEAT': 12, 'BURI': 6, 'MARR': 61};
    for (final Rec r in [...a.persons.values, ...a.families.values]) {
      for (final e in r.events.where((e) => codes.containsKey(e.tag))) {
        sql.writeln('INSERT INTO Evenements (EventType,DateGed,XrefIndividuProprio,XrefUnionProprio) VALUES (${codes[e.tag]},${q(e.node.text('DATE'))},${r is Person ? n(r.id) : 0},${r is Family ? n(r.id) : 0});');
      }
    }
    writeBase('${dir.path}/exemple.heredis', '$sql');
    final b = tree(readHeredis('${dir.path}/exemple.heredis'));
    List<String> facts(FamilyTree t) => [
          for (final p in t.persons.values)
            '${p.id} ${p.name} ${p.sex} ${p.father?.id} ${p.mother?.id} ${[for (final c in p.children) c.id]..sort()} ${p.birth?.node.text('DATE')} ${p.event('DEAT')?.node.text('DATE')}'
        ]..sort();
    expect(b.persons.length, greaterThan(300));
    expect(facts(b), facts(a));
    expect(b.families.length, a.families.length);
  }, skip: !hasSqlite);

  test('refus clairs', () {
    String why(String path) {
      try {
        readHeredis(path);
        return 'lu';
      } on ImportException catch (e) {
        return e.message;
      }
    }

    final old = '${dir.path}/vieux.heredis';
    File(old).writeAsStringSync('HR5 un ancien format');
    expect(why(old), contains('ancienne version'));
    if (hasSqlite) {
      writeBase('${dir.path}/2014.heredis', 'CREATE TABLE Individus (CodeID INTEGER PRIMARY KEY, CodeNom INTEGER, Prenoms TEXT);');
      expect(why('${dir.path}/2014.heredis'), contains('range ses données autrement'));
      writeBase('${dir.path}/vide.heredis', schema);
      expect(why('${dir.path}/vide.heredis'), contains('aucune personne'));
      final path = writeSample(dir);
      File('$path/Morel.heredis-wal').writeAsStringSync('en cours');
      expect(why(path), contains('Fermez Heredis'));
      final cut = File('${dir.path}/coupe.heredis')..writeAsBytesSync(File('$path/Morel.heredis').readAsBytesSync().sublist(0, 20000));
      expect(why(cut.path), contains('abîmé'));
    }
    Directory('${dir.path}/Vide.hmw').createSync();
    expect(why('${dir.path}/Vide.hmw'), contains('aucun fichier'));
  });

  test('logiciel d’origine, même depuis un fichier rangé à l’intérieur', () {
    final d = Directory('${dir.path}/Famille.gw3/base')..createSync(recursive: true);
    expect(originOf(treeFolder('${d.path}/x.dat')), Origin.geneatique);
    expect(originOf(treeFolder('${dir.path}/a.ged')), isNull);
    expect(originOf('${dir.path}/geneweb.gw'), isNull, reason: 'un fichier GeneWeb porte la même extension');
  });
}
