/// Recherche tolérante : accents, ordre des mots, orthographes voisines, années.
library;

import 'dart:math';

import '../i18n.dart';
import 'bond.dart';
import 'conditions.dart';
import 'refs.dart';
import 'tree.dart';

/// Forme sonore approximative d'un nom français (Maurel et Morelle se valent).
String phonetic(String s) {
  if (_sounds.length > 50000) _sounds.clear();
  return _sounds[s] ??= _phonetic(s);
}

/// Les mêmes noms reviennent sans cesse dans un arbre.
final Map<String, String> _sounds = {};

String _phonetic(String s) {
  var t = fold(s).replaceAll(RegExp('[^a-z]'), '');
  const rules = [
    (r'^h', ''), (r'ph', 'f'), (r'(eau|au)x?', 'o'), (r'ai|ei|ey|ay|oe', 'e'), //
    (r'y', 'i'), (r'gu(?=[ei])', 'g'), (r'g(?=[ei])', 'j'), (r'qu|q|ck|k', 'c'),
    (r'c(?=[ei])', 's'), (r'z', 's'), (r'w', 'v'), (r'th', 't'), (r'h', ''),
  ];
  for (final (from, to) in rules) {
    t = t.replaceAll(RegExp(from), to);
  }
  t = t.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
  while (t.length > 3 && RegExp(r'(?:[estdx])$').hasMatch(t)) {
    t = t.substring(0, t.length - 1);
  }
  return t;
}

/// Un mot de la recherche, analysé une seule fois pour tout l'arbre.
class _Word {
  final String text, first, sound;
  final List<String> parts;
  final int? year, from, to;
  _Word._(this.text, this.parts, this.first, this.sound, this.year, this.from, this.to);
  factory _Word(String w) {
    final r = RegExp(r'^(\d{3,4})-(\d{3,4})$').firstMatch(w);
    final parts = w.split('-').where((x) => x.isNotEmpty).toList();
    return _Word._(w, parts, parts.firstOrNull ?? w, w.length > 3 && !w.contains(RegExp(r'\d')) ? phonetic(w) : '',
        RegExp(r'^\d{4}$').hasMatch(w) ? int.parse(w) : null, r == null ? null : int.parse(r[1]!), r == null ? null : int.parse(r[2]!));
  }
}

class _Entry {
  final Person p;
  final List<String> names;
  final String surname, given, sound, places, jobs;
  final String rest;
  final int? born, died;

  /// Première et dernière année où la personne a pu vivre.
  late final (int, int)? alive = aliveYears(p);
  _Entry(this.p, this.names, this.surname, this.given, this.sound, this.places, this.jobs, this.rest, this.born, this.died);
}

/// Sans décès daté, on suppose une vie de cette durée au plus.
const _longLife = 90;

/// La période où la personne a pu vivre, ou nul sans aucune date.
///
/// « Entre 1895 et 1905 » va jusqu'à 1905. Sans décès daté, la vie continue
/// au moins jusqu'au dernier acte connu : union, enfant, recensement, parrainage.
(int, int)? aliveYears(Person p) {
  const after = {'DEAT', 'BURI', 'CREM', 'PROB'};
  final seen = [
    for (final e in p.events) if (!after.contains(e.tag)) e.date?.year,
    for (final f in p.families) for (final e in f.events) e.date?.year,
    for (final (_, e, _) in p.appearances) if (e != null && !after.contains(e.tag)) e.date?.year,
    // Un père a pu mourir avant la naissance.
    for (final c in p.children) if (c.birthYear != null) c.birthYear! - (p.isFemale ? 0 : 1),
  ].nonNulls.toList()..sort();
  final ends = [
    for (final tags in [{'DEAT'}, {'BURI', 'CREM'}]) [for (final e in p.events) if (tags.contains(e.tag) && e.date?.year != null) e.date!]
  ].where((l) => l.isNotEmpty).firstOrNull ?? const [];
  final born = p.birthYear, start = born ?? seen.firstOrNull ?? ends.map((d) => d.year!).fold<int?>(null, (a, b) => a == null || b < a ? b : a);
  if (start == null) return null;
  // Jusqu'où va une vie dont la fin n'est pas connue.
  int open() => p.maybeLiving ? 9999 : max(seen.lastOrNull ?? start, born == null ? start : born + _longLife);
  if (ends.isEmpty) return (start, open());
  return (start, ends.map((d) => d.qualifier == 'AFT' || d.qualifier == 'FROM' ? max(d.year!, open()) : d.second?.gregorian.year ?? d.year!).reduce(max));
}

enum Gap { source, proof, birth, parents, death, marriage }

/// Critères combinés, les mêmes dans toutes les vues.
class PeopleFilter {
  String surname = '', given = '', place = '', job = '';
  int? from, to;
  String? sex;
  int? line;
  bool direct = false, withMedia = false, living = false;
  final Set<Gap> gaps = {};
  Conditions more = Conditions();

  /// [lineId] : la personne en tête de la lignée choisie, car les rangs
  /// changent avec le centre.
  Map<String, dynamic> toJson(String? lineId) => {
        'surname': surname, 'given': given, 'place': place, 'job': job, 'from': from, 'to': to, 'sex': sex, 'line': lineId, //
        'direct': direct, 'media': withMedia, 'living': living, 'gaps': [for (final g in gaps) g.name], 'more': more.toJson()
      };
  static PeopleFilter fromJson(Map<String, dynamic> j, int? line) {
    T? get<T>(String k) => j[k] is T ? j[k] as T : null;
    final f = PeopleFilter()
      ..surname = get('surname') ?? ''
      ..given = get('given') ?? ''
      ..place = get('place') ?? ''
      ..job = get('job') ?? ''
      ..from = get('from')
      ..to = get('to')
      ..sex = get('sex')
      ..line = line
      ..direct = j['direct'] == true
      ..withMedia = j['media'] == true
      ..living = j['living'] == true
      ..more = Conditions.fromJson(j['more']);
    f.gaps.addAll(Gap.values.where((g) => get<List<dynamic>>('gaps')?.contains(g.name) ?? false));
    return f;
  }

  bool get isEmpty =>
      surname.trim().isEmpty && given.trim().isEmpty && place.trim().isEmpty && job.trim().isEmpty && from == null && to == null && //
      sex == null && line == null && !direct && !withMedia && !living && gaps.isEmpty && more.isEmpty;

  static String gapLabel(Gap g) => switch (g) {
        Gap.source => tr('Sans source', 'No source'),
        Gap.proof => tr('Source sans page ni image', 'Source without page or image'),
        Gap.birth => tr('° inconnue', '° unknown'),
        Gap.parents => tr('Parents inconnus', 'Parents unknown'),
        Gap.death => tr('+ inconnu', '+ unknown'),
        Gap.marriage => tr('x inconnu', 'x unknown'),
      };

  String describe(List<String> lineNames) => [
        if (surname.trim().isNotEmpty) surname.trim(),
        if (given.trim().isNotEmpty) given.trim(),
        if (place.trim().isNotEmpty) place.trim(),
        if (job.trim().isNotEmpty) job.trim(),
        if (from != null || to != null) '${from ?? '…'}-${to ?? '…'}',
        if (sex != null) sex == 'F' ? tr('femmes', 'women') : tr('hommes', 'men'),
        if (line != null && line! < lineNames.length) tr('lignée ${lineNames[line!]}', '${lineNames[line!]} line'),
        if (direct) 'Sosa',
        if (withMedia) tr('avec média', 'with media'),
        if (living) tr('en vie', 'living'),
        ...gaps.map(gapLabel),
        if (!more.isEmpty) more.text,
      ].join(', ');
}

class SearchIndex {
  final FamilyTree tree;
  final List<_Entry> _all = [];

  /// Les références de l'arbre entier, même quand [tree] en cache une partie.
  final Refs refs;

  SearchIndex(this.tree, {Refs? refs}) : refs = refs ?? tree.refs {
    final cut = RegExp(r"[\s\-']+");
    final sounds = <String, String>{}, folded = <String, String>{};
    String f(String s) => folded.putIfAbsent(s, () => fold(s));
    for (final p in tree.persons.values) {
      final names = [p.surname, p.given, ...p.otherNames].expand((n) => f(n).split(cut)).where((w) => w.isNotEmpty).toList();
      final ev = [...p.events, for (final x in p.families) ...x.events];
      final places = {for (final e in ev) if (e.place != null) f(e.place!)}.join('|');
      final jobs = p.occupations.map(f).join('|');
      final note = p.note;
      // Les témoins sans fiche se retrouvent par la fiche dont l'acte les nomme.
      final named = [
        for (final Rec r in [p, ...p.families]) ...[
          ...r.witnesses(),
          for (final e in r.events) ...r.witnesses(e)
        ]
      ].where((w) => w.person == null).map((w) => f(w.name)).join('|');
      final asked = [for (final Rec r in [p, ...p.families]) for (final x in r.research) [x.question, x.where, x.result].nonNulls.join('|')].join('|');
      final acts = p.allCitations.map((c) => c.quote).nonNulls.join('|');
      _all.add(_Entry(p, names, f(p.surname), f(p.given), sounds.putIfAbsent(p.surname, () => phonetic(p.surname)), places, jobs,
          '$places|$jobs|$named${acts.isEmpty ? '' : '|${fold(acts)}'}${asked.isEmpty ? '' : '|${fold(asked)}'}${note == null ? '' : '|${fold(note)}'}', p.birthYear, p.deathYear));
    }
  }

  /// « maurel tourcoing 1780-1820 » : tous les mots doivent être trouvés.
  List<Person> find(String query) {
    final words = [for (final w in fold(query).split(RegExp(r"[\s,']+"))) if (w.isNotEmpty) _Word(w)];
    if (words.isEmpty) return const [];
    final named = [for (final id in refs.find(query)) tree.persons[id]].nonNulls.toList();
    final hits = <(double, Person)>[];
    for (final e in _all) {
      var score = 0.0;
      for (final w in words) {
        final s = _score(w, e);
        if (s == 0) {
          score = 0;
          break;
        }
        score += s;
      }
      if (score > 0) hits.add((score, e.p));
    }
    hits.sort((a, b) {
      final c = b.$1.compareTo(a.$1);
      return c != 0 ? c : a.$2.sortKey.compareTo(b.$2.sortKey);
    });
    return [...named, for (final h in hits) if (!named.contains(h.$2)) h.$2];
  }

  static double _score(_Word w, _Entry e) {
    if (w.from != null) {
      // Ici, les dates de la personne seulement : elle est cherchée par elles.
      final a = e.born ?? e.died, b = e.died ?? e.born;
      return a != null && a <= w.to! && b! >= w.from! ? 2 : 0;
    }
    if (w.year != null) {
      if (e.born == w.year || e.died == w.year) return 3;
      return e.p.families.any((f) => f.marriage?.date?.year == w.year) ? 2 : (e.rest.contains(w.text) ? 1 : 0);
    }
    var best = 0.0;
    for (final n in e.names) {
      if (w.parts.contains(n)) return 6;
      if (n.startsWith(w.first)) {
        best = 4;
      } else if (best < 2 && w.text.length > 3 && n.contains(w.text)) {
        best = 2;
      }
    }
    if (best > 0) return best;
    if (w.sound.isNotEmpty && w.sound == e.sound) return 1.5;
    return w.text.length > 2 && e.rest.contains(w.text) ? 1 : 0;
  }

  /// Vrai si la personne a pu vivre pendant la période.
  static bool _overlaps(_Entry e, int from, int to) {
    final a = e.alive;
    return a != null && a.$1 <= to && a.$2 >= from;
  }

  Set<Person> filter(PeopleFilter f, {required Map<Person, int> lineOf, required bool Function(Person) direct, String? Function(Person)? lineHead}) {
    final surname = fold(f.surname.trim()), given = fold(f.given.trim()), place = fold(f.place.trim()), job = fold(f.job.trim());
    final sound = surname.length > 3 ? phonetic(surname) : '';
    // Le champ du nom accepte aussi des références.
    final named = refs.among(f.surname), asked = <String, Set<String>>{};
    final entries = f.more.isEmpty ? const <Person, _Entry>{} : {for (final e in _all) e.p: e};
    final around = (lineHead: lineHead ?? (Person _) => null, direct: direct, lacks: (Person p, Gap g) => _missing(entries[p]!, g), //
        named: (Person p, String q) => (asked[q] ??= refs.among(q, bare: true) ?? const {}).contains(p.id));
    return {
      for (final e in _all)
        if ((named != null ? named.contains(e.p.id) : surname.isEmpty || e.surname.contains(surname) || (sound.isNotEmpty && sound == e.sound)) &&
            (given.isEmpty || e.given.contains(given)) &&
            (place.isEmpty || e.places.contains(place)) &&
            (job.isEmpty || e.jobs.contains(job)) &&
            ((f.from == null && f.to == null) || _overlaps(e, f.from ?? 0, f.to ?? 9999)) &&
            (f.sex == null || e.p.sex == f.sex) &&
            (f.line == null || lineOf[e.p] == f.line) &&
            (!f.direct || direct(e.p)) &&
            (!f.withMedia || e.p.media.isNotEmpty || e.p.allCitations.any((c) => c.hasImage)) &&
            (!f.living || e.p.maybeLiving) &&
            f.gaps.every((g) => _missing(e, g)) &&
            (f.more.isEmpty || f.more.fits(e.p, around)))
          e.p
    };
  }

  static bool _missing(_Entry e, Gap g) => switch (g) {
        Gap.source => !e.p.sourced,
        Gap.proof => e.p.allCitations.any((c) => !c.precise),
        Gap.birth => e.born == null,
        Gap.parents => e.p.parents.isEmpty && !e.p.status(BirthStatus.foundling),
        Gap.death => e.died == null && !e.p.maybeLiving,
        Gap.marriage => e.p.families.any((f) => f.partners.length == 2 && f.marriage?.date == null),
      };
}
