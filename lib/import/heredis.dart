/// Reprise d'un fichier Heredis (.heredis, ou le dossier .hmw qui le contient).
///
/// C'est une base SQLite. Les noms de tables et de colonnes viennent du schéma
/// d'Heredis 2023 et de requêtes publiées par ses utilisateurs ; l'éditeur ne
/// le documente pas. Une base qui n'a pas ces colonnes est refusée, plutôt que
/// lue de travers.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../gedcom/node.dart';
import '../i18n.dart';
import 'foreign.dart';
import 'sqlite.dart';

/// Les colonnes sans lesquelles l'arbre serait faux.
const _needed = {
  'Individus': ['CodeID', 'XrefNom', 'Prenoms', 'Sexe', 'XrefPere', 'XrefMere', 'XrefUnionParents'],
  'Noms': ['CodeID', 'Nom'],
  'Unions': ['CodeID', 'XrefEpoux', 'XrefEpouse'],
  'Evenements': ['CodeID', 'EventType', 'DateGed', 'XrefLieu', 'XrefIndividuProprio', 'XrefUnionProprio'],
  'Lieux': ['CodeID', 'Ville'],
};

/// Codes d'événements : balise GEDCOM, et précision quand elle ne suffit pas.
const _events = <int, (String, String?)>{
  4: ('BIRT', null), 8: ('BAPM', null), 12: ('DEAT', null), 6: ('BURI', null), 35: ('CREM', null), //
  1: ('BAPM', 'Autre baptême'), 9: ('BAPM', 'Baptême adulte'), 0: ('EVEN', 'Baptême LDS'),
  2: ('EVEN', 'Bar Mitzvah'), 3: ('EVEN', 'Bas Mitzvah'), 5: ('EVEN', 'Bénédiction'), 7: ('CENS', null),
  10: ('CONF', null), 11: ('EVEN', 'Confirmation LDS'), 13: ('EMIG', null), 14: ('EVEN', 'Dotation LDS'), 15: ('EVEN', null),
  16: ('GRAD', null), 17: ('IMMI', null), 18: ('NATU', null), 19: ('EVEN', 'Ordination'), 20: ('PROB', null),
  21: ('RETI', null), 22: ('EVEN', 'Lien parental LDS'), 23: ('OCCU', null), 24: ('EVEN', 'Acquisition'),
  25: ('EVEN', 'Décoration'), 26: ('EVEN', 'En vie'), 27: ('EVEN', 'Service militaire'), 28: ('EVEN', 'Vente d’un bien'),
  29: ('EVEN', 'Voyage'), 30: ('RESI', null), 31: ('WILL', null), 32: ('FCOM', null), 33: ('TITL', null), 34: ('ADOP', null),
  54: ('DIV', null), 55: ('DIVF', null), 56: ('ENGA', null), 57: ('EVEN', null), 58: ('MARB', null), 59: ('MARC', null),
  60: ('EVEN', 'Certificat de publication des bans'), 61: ('MARR', null), 63: ('EVEN', 'Lien conjugal LDS'), 64: ('RESI', null),
  65: ('EVEN', 'Séparation'), 66: ('EVEN', 'Adoption'), 67: ('ANUL', null), 68: ('MARR', 'Mariage religieux'),
};

/// Ces balises portent leur détail sur leur ligne, les autres dans `TYPE`.
const _valued = {'OCCU', 'TITL', 'GRAD'};

const _roles = {17: 'Déclarant', 18: 'Officier d’état civil', 19: 'Officiant', 21: 'Présent', 22: 'Témoin'};
const _ties = {
  1: ('Aïeul', 'Descendant'), 2: ('Ami', 'Ami'), 3: ('Beau-frère ou belle-sœur', 'Beau-frère ou belle-sœur'), 4: ('Beau-père ou belle-mère', 'Gendre ou bru'), //
  5: ('Lien consanguin', 'Lien consanguin'), 6: ('Cousin', 'Cousin'), 8: ('Frère ou sœur', 'Frère ou sœur'), 9: ('Jumeau', 'Jumeau'),
  10: ('Testateur', 'Héritier'), 11: ('Oncle ou tante', 'Neveu ou nièce'), 12: ('Parent', 'Parent'), 13: ('A reconnu', 'Reconnu par'), 14: ('Tuteur', 'Sous tutelle'),
};

/// Trouve la base dans un dossier .hmw : celle du même nom, sinon la plus grosse.
File heredisBase(String path) {
  if (!FileSystemEntity.isDirectorySync(path)) return File(path);
  final all = [for (final f in Directory(path).listSync(recursive: true, followLinks: false).whereType<File>()) if (p.extension(f.path).toLowerCase() == '.heredis') f];
  if (all.isEmpty) throw ImportException(tr('Ce dossier ne contient aucun fichier « .heredis ».', 'This folder has no “.heredis” file.'));
  final name = p.basenameWithoutExtension(path).toLowerCase();
  all.sort((a, b) => b.lengthSync().compareTo(a.lengthSync()));
  return all.where((f) => p.basenameWithoutExtension(f.path).toLowerCase() == name).firstOrNull ?? all.first;
}

Imported readHeredis(String path) {
  final file = heredisBase(path);
  if (!Sqlite.isSqlite(file)) {
    throw ImportException(tr('Ce fichier vient d’une ancienne version d’Heredis, ou il est chiffré. Ouvrez-le dans un Heredis récent, ou exportez-le en GEDCOM.',
        'This file comes from an old version of Heredis, or it is encrypted. Open it in a recent Heredis, or export it as GEDCOM.'));
  }
  // Ce qu'Heredis n'a pas encore versé dans le fichier principal manquerait.
  for (final end in ['-wal', '-journal']) {
    final f = File('${file.path}$end');
    if (f.existsSync() && f.lengthSync() > 0) {
      throw ImportException(tr('Cet arbre semble ouvert dans Heredis. Fermez Heredis, puis recommencez.', 'This tree seems to be open in Heredis. Close Heredis, then try again.'));
    }
  }
  Sqlite? db;
  try {
    db = Sqlite.open(file);
    return _Reader(db, file).read();
  } on SqliteException catch (e) {
    throw _damaged('$e');
  } on RangeError {
    throw _damaged('range');
  } finally {
    db?.close();
  }
}

ImportException _damaged(String why) => ImportException(tr('Ce fichier Heredis est abîmé ou incomplet ($why). Exportez l’arbre en GEDCOM depuis Heredis.', 'This Heredis file is damaged or incomplete ($why). Export the tree as GEDCOM from Heredis.'));

class _Reader {
  final Sqlite db;
  final File file;
  _Reader(this.db, this.file);

  final Map<int, Row> notes = {}, places = {}, parts = {};
  final Map<int, GedNode> people = {}, unions = {}, events = {}, sources = {}, media = {};
  final Map<int, String> surnames = {}, jobs = {};
  final Map<int, int> unknown = {};
  int eventCount = 0, privateNotes = 0, found = 0;
  late final String folder = file.parent.path;

  Map<int, Row> index(String table, [List<String>? only]) => {
        for (final r in db.rows(table, only == null ? null : ['CodeID', ...only]))
          if (r.ref('CodeID') != null) r.ref('CodeID')!: r
      };

  void note(GedNode n, int? ref, {String label = ''}) {
    final r = notes[ref], text = r?.text('Note');
    if (text == null) return;
    if (r!.number('Private') == 1) privateNotes++;
    n.add('NOTE', '$label${text.replaceAll('\r\n', '\n').replaceAll('\r', '\n')}');
  }

  Imported read() {
    final missing = [for (final e in _needed.entries) for (final c in e.value) if (!db.columns(e.key).any((x) => x.toLowerCase() == c.toLowerCase())) '${e.key}.$c'];
    if (missing.isNotEmpty) {
      throw ImportException(tr('Cette version d’Heredis range ses données autrement (${missing.take(3).join(', ')}). Ouvrez l’arbre dans un Heredis plus récent, ou exportez-le en GEDCOM.',
          'This version of Heredis stores its data differently (${missing.take(3).join(', ')}). Open the tree in a newer Heredis, or export it as GEDCOM.'));
    }
    notes.addAll(index('Notes', ['Note', 'Private']));
    places.addAll(index('Lieux'));
    parts.addAll(index('Subdivisions', ['Titre']));
    for (final MapEntry(:key, :value) in index('Noms', ['Nom']).entries) {
      surnames[key] = value.text('Nom') ?? '';
    }
    for (final MapEntry(:key, :value) in index('Professions', ['NomProfession']).entries) {
      jobs[key] = value.text('NomProfession') ?? '';
    }
    _media();
    _sources();
    final rows = index('Individus');
    if (rows.isEmpty) throw ImportException(tr('Ce fichier Heredis ne contient aucune personne.', 'This Heredis file has no people.'));
    for (final e in rows.entries) {
      people[e.key] = _person(e.key, e.value);
    }
    _otherNames();
    final pairs = index('Unions');
    for (final e in pairs.entries) {
      unions[e.key] = _union(e.key, e.value);
    }
    _children(rows);
    _facts();
    _jobs(rows);
    _links();
    _partners(pairs);

    final root = _root();
    final head = GedNode('HEAD')
      ..add('SOUR', 'HEREDIS')
      ..add('GEDC').add('VERS', '5.5.1')
      ..add('CHAR', 'UTF-8');
    head.child('GEDC')!.add('FORM', 'LINEAGE-LINKED');
    final kinds = {for (final r in rows.values) if ((r.number('Filiation') ?? 0) > 0) r}.length, tasks = db.rows('Taches', ['CodeID']).length;
    return Imported(
        [head, ...people.values, ...unions.values, ...sources.values, ..._repos.values, ...media.values, GedNode('TRLR')],
        rootId: root,
        mediaFolder: media.isEmpty ? null : folder,
        counts: [
          (tr('personnes', 'people'), people.length), (tr('unions', 'unions'), pairs.length), (tr('événements', 'events'), eventCount), //
          (tr('sources', 'sources'), sources.length), (tr('médias', 'media'), media.length),
        ],
        remarks: [
          if (media.length > found) tr('Médias introuvables à leur emplacement d’origine : ${media.length - found}. Indiquez leur dossier dans « Emplacement des médias ».', 'Media files not where Heredis left them: ${media.length - found}. Give their folder in “Media location”.'),
          if (unknown.isNotEmpty) tr('Événements d’un type inconnu, repris avec leur titre : ${unknown.values.fold(0, (a, b) => a + b)}.', 'Events of an unknown type, kept with their title: ${unknown.values.fold(0, (a, b) => a + b)}.'),
          if (kinds > 0) tr('Fiches dont la nature de la filiation n’est pas reprise : $kinds.', 'Records whose kind of parentage is not carried over: $kinds.'),
          if (privateNotes > 0) tr('Notes privées dans Heredis : $privateNotes. Filiation ne les cache pas dans ses exports.', 'Notes that were private in Heredis: $privateNotes. Filiation does not hide them in its exports.'),
          if (tasks > 0) tr('Tâches d’Heredis non reprises : $tasks.', 'Heredis tasks not carried over: $tasks.'),
          if (sources.isNotEmpty) tr('Le degré de confiance des sources n’est pas repris.', 'The confidence level of sources is not carried over.'),
        ]);
  }

  // ---------------------------------------------------------------- personnes

  String _fullName(String? given, String? surname) => '${given ?? ''} /${(surname ?? '').replaceAll('/', ' ')}/'.trim();

  GedNode _person(int id, Row r) {
    final n = GedNode('INDI', xref: 'I$id');
    final name = n.add('NAME', _fullName(r.text('Prenoms'), surnames[r.ref('XrefNom')]))
      ..setText('NPFX', r.text('Prefixe'))
      ..setText('NICK', r.text('Surnom'))
      ..setText('NSFX', r.text('Suffixe'));
    if (name.value == '//') n.children.remove(name);
    // Le sexe est rangé comme le code de la lettre : 109 pour « m », 102 pour « f ».
    n.add('SEX', switch (r.text('Sexe')?.toLowerCase()) { '109' || '77' || 'm' => 'M', '102' || '70' || 'f' => 'F', _ => 'U' });
    n.setText('TITL', r.text('Titre'));
    n.setText('REFN', r.text('Numero'));
    if (r.number('Confidentiel') == 1) n.add('RESN', 'confidential');
    note(n, r.ref('XrefNote'));
    note(n, r.ref('XrefNoteRecherche'), label: '${tr('Recherches', 'Research')} : ');
    return n;
  }

  void _otherNames() {
    for (final r in db.rows('AlternateNames')) {
      final n = people[r.ref('XrefIndividu')], v = _fullName(r.text('Prenoms'), surnames[r.ref('XrefNom')]);
      if (n == null || v == '//') continue;
      final at = n.children.lastIndexWhere((c) => c.tag == 'NAME') + 1;
      final x = GedNode('NAME', value: v)
        ..setText('TYPE', r.text('TypeString'))
        ..setText('NICK', r.text('Surnom'));
      note(x, r.ref('XrefNote'));
      n.children.insert(at, x);
    }
  }

  void _jobs(Map<int, Row> rows) {
    final linked = <int, List<String>>{};
    for (final r in db.rows('LiensProfessionsIndi')) {
      final job = jobs[r.ref('XrefProfession')];
      if (job != null && job.isNotEmpty) (linked[r.ref('XrefIndividu') ?? 0] ??= []).add(job);
    }
    for (final MapEntry(key: id, value: n) in people.entries) {
      final known = {for (final o in n.all('OCCU')) o.value.toLowerCase()};
      for (final j in linked[id] ?? [rows[id]!.text('Profession')].nonNulls) {
        if (known.add(j.toLowerCase())) n.add('OCCU', j);
      }
    }
  }

  // ------------------------------------------------------------------ unions

  GedNode _union(int id, Row r) {
    final n = GedNode('FAM', xref: 'F$id');
    for (final (column, tag) in [('XrefEpoux', 'HUSB'), ('XrefEpouse', 'WIFE')]) {
      final who = r.ref(column);
      if (people.containsKey(who)) n.add(tag, '@I$who@');
    }
    note(n, r.ref('XrefNote'));
    return n;
  }

  void _children(Map<int, Row> rows) {
    final rank = {for (final r in db.rows('OrdreEnfants')) r.ref('XrefIndividu'): r.number('Ordre')};
    final couples = <(String?, String?), GedNode>{};
    (String?, String?) pair(GedNode f) => (f.child('HUSB')?.pointer, f.child('WIFE')?.pointer);
    for (final f in unions.values) {
      couples.putIfAbsent(pair(f), () => f);
    }
    var next = unions.keys.fold(0, (a, b) => a > b ? a : b) + 1;
    final ids = rows.keys.toList();
    double? order(int id) => rank[id];
    double? born(int id) {
      final b = rows[id]!.number('MainEventNaissanceTri');
      return b == null || b <= 0 ? null : b;
    }

    int by(double? a, double? b) => a == null || b == null ? 0 : a.compareTo(b);
    final kids = <GedNode, List<int>>{};
    for (final id in ids) {
      final r = rows[id]!, f = r.ref('XrefPere'), m = r.ref('XrefMere');
      final want = (people.containsKey(f) ? 'I$f' : null, people.containsKey(m) ? 'I$m' : null);
      var fam = unions[r.ref('XrefUnionParents')];
      // Les parents nommés sur la fiche priment sur une union qui dirait autre chose.
      if (fam != null && want != (null, null)) {
        final (a, b) = pair(fam);
        if (![want.$1, want.$2].nonNulls.every([a, b].contains)) fam = null;
      }
      if (fam == null) {
        if (want == (null, null)) continue;
        fam = couples[want] ?? couples[(want.$2, want.$1)];
        if (fam == null) {
          fam = couples[want] = unions[next] = GedNode('FAM', xref: 'F$next');
          next++;
          if (want.$1 != null) fam.add('HUSB', '@${want.$1}@');
          if (want.$2 != null) fam.add('WIFE', '@${want.$2}@');
        }
      }
      (kids[fam] ??= []).add(id);
    }
    for (final MapEntry(key: fam, value: list) in kids.entries) {
      final at = {for (final (i, k) in list.indexed) k: i};
      final ranked = list.every((k) => order(k) != null), dated = list.every((k) => born(k) != null);
      list.sort((a, b) {
        final c = ranked ? by(order(a), order(b)) : dated ? by(born(a), born(b)) : 0;
        return c != 0 ? c : at[a]!.compareTo(at[b]!);
      });
      for (final k in list) {
        fam.add('CHIL', '@I$k@');
        people[k]!.add('FAMC', '@${fam.xref}@');
      }
    }
  }

  void _partners(Map<int, Row> pairs) {
    final rank = {for (final r in db.rows('OrdreUnions')) r.ref('XrefUnion'): r.number('Ordre')};
    final list = unions.entries.toList();
    final at = {for (final (i, e) in list.indexed) e.key: i};
    double key(int id) => rank[id] ?? 1e6;
    list.sort((a, b) {
      final c = key(a.key).compareTo(key(b.key));
      return c != 0 ? c : at[a.key]!.compareTo(at[b.key]!);
    });
    // L'ordre des couples suit celui des fiches dans le fichier.
    unions
      ..clear()
      ..addEntries(list);
    for (final e in list) {
      for (final who in [e.value.child('HUSB'), e.value.child('WIFE')].nonNulls) {
        people[int.parse(who.pointer!.substring(1))]!.add('FAMS', '@${e.value.xref}@');
      }
    }
  }

  // -------------------------------------------------------------- événements

  void _facts() {
    final list = db.rows('Evenements').toList();
    final tri = {for (final r in list) r: r.number('DateTri') ?? double.infinity}, at = {for (final (i, r) in list.indexed) r: i};
    list.sort((a, b) {
      final c = tri[a]!.compareTo(tri[b]!);
      return c != 0 ? c : at[a]!.compareTo(at[b]!);
    });
    for (final r in list) {
      final id = r.ref('CodeID'), family = unions[r.ref('XrefUnionProprio')], owner = family ?? people[r.ref('XrefIndividuProprio')];
      if (id == null || owner == null) continue;
      final code = r.number('EventType')?.toInt(), known = _events[code];
      if (known == null) unknown[code ?? -1] = (unknown[code ?? -1] ?? 0) + 1;
      final (tag, kind) = known ?? ('EVEN', null);
      final title = r.text('Titre');
      final n = events[id] = owner.add(tag, _valued.contains(tag) ? title ?? '' : '');
      final type = _valued.contains(tag) ? kind : title ?? kind ?? (tag == 'EVEN' ? _sentence(r.text('TriTypeUCD')) : null);
      n.setText('TYPE', type);
      final date = r.text('DateGed');
      if (date != null) n.add('DATE', date).setText('TIME', r.text('TimeGed'));
      _place(n, r);
      for (final (column, path) in [('AgeSurActe', null), ('AgeLui', 'HUSB'), ('AgeElle', 'WIFE')]) {
        final age = r[column];
        if (age is String && age.trim().isNotEmpty) (path == null ? n : n.add(path)).add('AGE', age.trim());
      }
      n.setText('CAUS', r.text('Cause'));
      note(n, r.ref('XrefNote'));
      if (n.children.isEmpty && n.value.isEmpty) n.value = 'Y';
      eventCount++;
    }
  }

  static String? _sentence(String? s) => s == null || s.isEmpty ? null : s[0].toUpperCase() + s.substring(1).toLowerCase();

  void _place(GedNode n, Row r) {
    final l = places[r.ref('XrefLieu')];
    if (l == null) return;
    // « ? » marque une commune inconnue.
    final text = [for (final c in ['Ville', 'Departement', 'Region', 'Pays']) l.text(c)].nonNulls.where((x) => x != '?').join(', ');
    if (text.isEmpty) return;
    final place = n.add('PLAC', text), lat = l.number('Latitude'), lon = l.number('Longitude');
    if (lat != null && lon != null && lat.abs() <= 90 && lon.abs() <= 180 && (lat != 0 || lon != 0)) {
      place.add('MAP')
        ..add('LATI', '${lat < 0 ? 'S' : 'N'}${lat.abs()}')
        ..add('LONG', '${lon < 0 ? 'W' : 'E'}${lon.abs()}');
    }
    final part = parts[r.ref('XrefSubdivision')]?.text('Titre');
    if (part != null) n.add('NOTE', '${tr('Lieu-dit', 'Locality')} : $part');
  }

  // ------------------------------------------------------- témoins et preuves

  void _links() {
    for (final r in db.rows('LienIndividuEvenement')) {
      final who = r.ref('XrefIndividuOrig') ?? r.ref('XrefIndividu'), n = events[r.ref('XrefEvenement')];
      if (n == null || !people.containsKey(who)) continue;
      final code = r.number('TypeLienIndividu')?.toInt(), sex = people[who]!.text('SEX');
      final role = code == 20 ? (sex == 'F' ? 'Marraine' : sex == 'M' ? 'Parrain' : 'godparent') : _roles[code] ?? r.text('Titre') ?? 'Présent';
      final a = n.add('ASSO', '@I$who@')..add('RELA', role);
      final words = r.text('Commentaire');
      if (words != null) a.add('NOTE', words);
    }
    for (final r in db.rows('LienIndividuIndividu')) {
      final from = r.ref('XrefIndividuOrig'), to = r.ref('XrefIndividuDest'), code = r.number('TypeLienIndividu')?.toInt();
      // 7 : « doublon possible », une question et non un lien.
      if (code == 7 || !people.containsKey(from) || !people.containsKey(to)) continue;
      final a = people[to]!.add('ASSO', '@I$from@')..add('RELA', _ties[code]?.$1 ?? r.text('Titre') ?? 'Autre lien');
      final words = r.text('Commentaire');
      if (words != null) a.add('NOTE', words);
    }
    final cited = <String, Map<int, GedNode>>{};
    for (final (table, column, on) in [('LiensSourceEvenement', 'XrefEvenement', events), ('LiensSourceIndividu', 'XrefIndividu', people)]) {
      final made = cited[table] = {};
      for (final r in db.rows(table)) {
        final n = on[r.ref(column)], source = r.ref('XrefSource');
        if (n == null || !sources.containsKey(source)) continue;
        final c = n.add('SOUR', '@S$source@')..setText('PAGE', r.text('Citation'));
        final quote = notes[r.ref('XrefNoteTranscription')]?.text('Note');
        if (quote != null) c.add('DATA').add('TEXT', quote);
        note(c, r.ref('XrefNote'));
        if (r.ref('CodeID') != null) made[r.ref('CodeID')!] = c;
      }
    }
    for (final (table, column, on) in [
      ('LiensMediaIndividu', 'XrefIndividu', people), ('LiensMediaUnion', 'XrefUnion', unions), ('LiensMediaEvenement', 'XrefEvenement', events), //
      ('LiensMediaSource', 'XrefSource', sources),
      ('LiensMediaLiensSourceEvenement', 'XrefSourceEvenement', cited['LiensSourceEvenement']!), ('LiensMediaLiensSourceIndividu', 'XrefSourceIndividu', cited['LiensSourceIndividu']!),
    ]) {
      final list = db.rows(table).toList(), at = {for (final (i, r) in list.indexed) r: i};
      // Le média principal d'abord : c'est lui que montre la fiche.
      num key(Row r) => r.number('MediaPrincipal') == 1 ? -1 : r.number('Ordre') ?? 1e6;
      list.sort((a, b) {
        final c = key(a).compareTo(key(b));
        return c != 0 ? c : at[a]!.compareTo(at[b]!);
      });
      for (final r in list) {
        final m = r.ref('XrefMedia'), n = on[r.ref(column)];
        if (n != null && media.containsKey(m)) n.add('OBJE', '@M$m@');
      }
    }
  }

  void _media() {
    for (final MapEntry(key: id, value: r) in index('Medias').entries) {
      final dir = r.text('FilePath')?.replaceAll(r'\', '/'), name = r.text('FileName');
      final whole = dir == null ? name : name == null || dir.toLowerCase().endsWith(name.toLowerCase()) ? dir : '${dir.replaceFirst(RegExp(r'/$'), '')}/$name';
      if (whole == null) continue;
      final base = whole.split('/').last;
      final tries = [if (p.isAbsolute(whole)) whole else p.join(folder, whole), for (final d in _folders) p.join(d, base)];
      final here = tries.where((f) => File(f).existsSync()).firstOrNull;
      if (here != null) found++;
      final n = media[id] = GedNode('OBJE', xref: 'M$id');
      n.add('FILE', here ?? whole).add('FORM', p.extension(base).replaceFirst('.', '').toLowerCase());
      note(n, r.ref('XrefNote'));
    }
  }

  late final List<String> _folders = [folder, for (final d in Directory(folder).listSync(followLinks: false).whereType<Directory>()) d.path];

  final Map<int, GedNode> _repos = {};

  void _sources() {
    final repos = index('Repositories');
    for (final MapEntry(key: id, value: r) in index('Sources').entries) {
      final n = sources[id] = GedNode('SOUR', xref: 'S$id'), title = r.text('Titre'), document = r.text('Document');
      n
        ..add('TITL', title ?? document ?? tr('Source $id', 'Source $id'))
        ..setText('AUTH', r.text('Auteur'));
      final text = notes[r.ref('XrefNoteTranscription')]?.text('Note');
      if (text != null) n.add('TEXT', text);
      final at = r.ref('XrefRepository'), call = r.text('Cote'), repo = repos[at];
      if (repo != null) {
        final x = _repos.putIfAbsent(at!, () {
          final d = GedNode('REPO', xref: 'R$at')..add('NAME', repo.text('Titre') ?? tr('Dépôt', 'Repository'));
          if (repo.text('Adresse') != null) d.add('ADDR', repo.text('Adresse')!);
          d
            ..setText('PHON', repo.text('Telephone'))
            ..setText('EMAIL', repo.text('Email'))
            ..setText('WWW', repo.text('Url'));
          return d;
        });
        n.add('REPO', '@${x.xref}@').setText('CALN', call);
      } else if (call != null) {
        n.add('REPO').add('CALN', call);
      }
      final more = [
        if (title != null && document != null && document != title) '${tr('Document', 'Document')} : $document',
        if (r.text('NatureActe') case final String x when int.tryParse(x) == null) '${tr('Nature', 'Kind')} : $x',
        if (r.text('Numero') != null) '${tr('Numéro', 'Number')} : ${r.text('Numero')}',
        if (r.text('DateGED') != null) '${tr('Date', 'Date')} : ${r.text('DateGED')}',
        if (r.text('Archivage') != null) '${tr('Archivage', 'Filing')} : ${r.text('Archivage')}',
        if (r.text('Url') != null) r.text('Url')!,
        if (r.text('Email') != null) r.text('Email')!,
      ];
      if (more.isNotEmpty) n.add('NOTE', more.join('\n'));
      note(n, r.ref('XrefNote'));
    }
  }

  /// La personne numérotée 1 dans la dernière numérotation Sosa.
  String? _root() {
    for (final r in db.rows('NumerosSosa')) {
      final id = r.text('SosaNumStr') == '1' ? r.ref('XrefIndividu') : null;
      if (people.containsKey(id)) return 'I$id';
    }
    return null;
  }
}
