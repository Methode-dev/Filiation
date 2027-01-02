/// Ce que deux personnes ont en commun, et si deux fiches peuvent se confondre.
library;

import 'dart:math';

import '../gedcom/date.dart';
import '../i18n.dart';
import 'compare.dart' show samePlace;
import 'kinship.dart';
import 'search.dart' show aliveYears;
import 'tree.dart';

/// Un lieu où les deux sont passés, avec les années de chacun.
class SharedPlaceOf {
  final String name;
  final List<int> a, b;
  const SharedPlaceOf(this.name, this.a, this.b);

  /// Une même année dans les deux listes : ils y étaient en même temps.
  bool get together => a.any(b.contains);
}

/// Un fait, et la fiche ou l'union où il est écrit.
typedef Moment = (Rec, Event);

enum Likeness { same, compatible, different }

class Pair {
  final Person a, b;
  Pair(this.a, this.b);

  // ------------------------------------------------------------------- parenté

  /// Les deux lignes qui descendent de l'ancêtre commun le plus proche, lui
  /// compris. Nul sans ancêtre commun.
  late final (List<Person> heads, List<Person> toA, List<Person> toB)? lines = () {
    final k = Kinship(b), c = k.common(a);
    if (c == null) return null;
    final way = k.path(a); // de a, en montant, puis jusqu'à b
    return (c.$1, way.sublist(0, c.$2).reversed.toList(), way.sublist(c.$2 + 1));
  }();

  /// Les autres ancêtres communs, sans ceux qu'un ancêtre commun plus proche
  /// explique déjà. Un couple compte une fois.
  late final List<List<Person>> otherLines = () {
    final x = ancestors(a), y = ancestors(b), shared = x.keys.where(y.containsKey).toSet();
    if (shared.isEmpty) return const <List<Person>>[];
    final explained = {for (final p in shared) ...p.lineParents};
    final near = [for (final p in shared) if (!explained.contains(p)) p]..sort((p, q) => (x[p]! + y[p]!).compareTo(x[q]! + y[q]!));
    final done = {...lines!.$1}, out = <List<Person>>[];
    for (final p in near) {
      if (!done.add(p)) continue;
      final mate = near.where((q) => p.partners.contains(q) && !done.contains(q) && x[q] == x[p] && y[q] == y[p]).firstOrNull;
      if (mate != null) done.add(mate);
      out.add([p, if (mate != null) mate]);
    }
    return out;
  }();

  // ---------------------------------------------------------------------- vies

  /// Années où les deux ont pu vivre. Nul si l'un des deux n'a aucune date, ou
  /// s'ils ne se sont pas croisés ; [lives] permet de les distinguer.
  (int, int)? get together {
    final (x, y) = lives;
    if (x == null || y == null) return null;
    final from = max(x.$1, y.$1), to = min(x.$2, y.$2);
    return from > to ? null : (from, to);
  }

  late final ((int, int)?, (int, int)?) lives = (aliveYears(a), aliveYears(b));

  /// Combien d'années séparent les naissances ; positif si [b] est plus jeune.
  int? get gap => a.birthYear == null || b.birthYear == null ? null : b.birthYear! - a.birthYear!;

  /// L'âge de [p] à [d], et s'il est sûr à l'année près.
  static (int, bool)? age(Person p, GedDate? d) {
    final born = p.birthDate;
    if (born?.ordinal == null || d?.ordinal == null) return null;
    final sure = born!.exact && d!.exact;
    final n = sure ? _fullYears(born, d) : d!.year! - born.year!;
    return n < 0 ? null : (n, sure);
  }

  static int _fullYears(GedDate born, GedDate d) {
    final x = born.first!.gregorian, y = d.first!.gregorian;
    return y.year - x.year - (y.month < x.month || y.month == x.month && y.day < x.day ? 1 : 0);
  }

  static GedDate? firstUnion(Person p) => _first([for (final f in p.families) f.marriage?.date]);
  static GedDate? firstChild(Person p) => _first([for (final c in p.children) c.birthDate]);
  static GedDate? _first(List<GedDate?> l) => ([...l.nonNulls.where((d) => d.ordinal != null)]..sort((x, y) => x.ordinal!.compareTo(y.ordinal!))).firstOrNull;

  // ----------------------------------------------------------------- en commun

  static List<Moment> moments(Person p) => [
        for (final Rec r in [p, ...p.families]) for (final e in r.events) (r, e),
        for (final (r, e, _) in p.appearances) if (e != null) (r, e),
      ];

  late final List<SharedPlaceOf> places = () {
    List<(String, int?)> all(Person p) => [for (final (_, e) in moments(p)) if (e.place != null) (e.place!, e.date?.year)];
    final x = all(a), y = all(b), out = <SharedPlaceOf>[];
    for (final (name, _) in x) {
      if (out.any((s) => samePlace(s.name, name))) continue;
      final there = y.where((q) => samePlace(q.$1, name)).toList();
      if (there.isEmpty) continue;
      List<int> years(List<(String, int?)> l) => {for (final q in l) if (q.$2 != null && samePlace(q.$1, name)) q.$2!}.toList()..sort();
      out.add(SharedPlaceOf(name, years(x), years(y)));
    }
    return out..sort((p, q) => (q.together ? 1 : 0) - (p.together ? 1 : 0));
  }();

  late final List<String> jobs = () {
    final y = {for (final j in b.occupations) fold(j)};
    return {for (final j in a.occupations) if (y.contains(fold(j))) fold(j): j}.values.toList();
  }();

  late final List<Source> sources = () {
    final y = {for (final c in b.allCitations) c.sourceId};
    return [for (final id in {for (final c in a.allCitations) c.sourceId}) if (id != null && y.contains(id) && a.tree.sources[id] != null) a.tree.sources[id]!];
  }();

  /// Les actes où tous deux figurent, à quelque titre que ce soit.
  late final List<Moment> records = () {
    final y = {for (final (_, e) in moments(b)) e.node};
    final seen = <Object>{};
    return [for (final m in moments(a)) if (y.contains(m.$2.node) && seen.add(m.$2.node)) m]..sort((p, q) => (p.$2.date?.ordinal ?? 9999).compareTo(q.$2.date?.ordinal ?? 9999));
  }();

  /// Conjoints et enfants communs, puis les personnes présentes dans la vie des deux.
  late final List<(Person, String)> people = () {
    Set<Person> around(Person p) => {for (final (r, e) in moments(p)) for (final x in [if (r is Person) r, if (r is Family) ...r.partners, for (final w in r.witnesses(e)) w.person].nonNulls) x};
    final kids = a.children.where(b.children.contains).toSet(), mates = a.partners.where(b.partners.contains).toSet();
    final near = around(a).intersection(around(b)).difference({a, b, ...kids, ...mates, ...a.parents, ...b.parents});
    return [
      for (final p in mates) (p, tr('conjoint des deux', 'partner of both')),
      for (final p in kids) (p, tr('enfant des deux', 'child of both')),
      for (final p in near) (p, tr('présent dans leurs actes', 'present in the records of both')),
    ];
  }();

  // ------------------------------------------------------------------ doublons

  /// Ce qui interdit que ce soit la même personne.
  late final List<String> clashes = [
    if (a.parents.contains(b) || b.parents.contains(a)) tr('L’un est le parent de l’autre.', 'One is the parent of the other.'),
    if (a.partners.contains(b)) tr('Ils sont unis l’un à l’autre.', 'They are partners.'),
    if ({a.sex, b.sex}.containsAll({'M', 'F'})) tr('L’un est un homme, l’autre une femme.', 'One is a man, the other a woman.'),
    if (_apart > 5) tr('Leurs vies ne se recouvrent pas.', 'Their lives do not overlap.'),
    for (final (_, e) in a.partners.contains(b) ? const <Moment>[] : records)
      tr('Les deux figurent dans le même acte : ${[e.label, e.date?.label].nonNulls.join(', ')}.', 'Both appear in the same record: ${[e.label, e.date?.label].nonNulls.join(', ')}.'),
  ];

  /// Années entre la fin d'une vie et le début de l'autre. Les dates étant
  /// parfois approchées, un petit écart n'oppose rien.
  int get _apart {
    final (x, y) = lives;
    return x == null || y == null ? 0 : max(x.$1, y.$1) - min(x.$2, y.$2);
  }

  /// Deux dates peuvent-elles désigner le même jour ? « Vers » laisse cinq ans.
  static bool datesAgree(GedDate? x, GedDate? y) {
    if (x?.ordinal == null || y?.ordinal == null) return true;
    final (a, b) = (_span(x!), _span(y!));
    return a.$1 <= b.$2 && b.$1 <= a.$2;
  }

  /// La période couverte, en jours comptés depuis l'an 0.
  static (int, int) _span(GedDate d) {
    (int, int) of(DayDate raw) {
      final g = raw.gregorian, m = g.month, n = g.day;
      int at(int month, int day) => g.year * 372 + (month - 1) * 31 + day - 1;
      // Un mois ou un an républicain déborde sur le suivant.
      if (raw.calendar == Calendar.french && n == 0) return (at(max(m, 1), 1), at(max(m, 1), 1) + (m == 0 ? 2 * 372 : 62));
      return m == 0 ? (at(1, 1), at(12, 31)) : n == 0 ? (at(m, 1), at(m, 31)) : (at(m, n), at(m, n));
    }

    final (lo, hi) = of(d.first!);
    const five = 5 * 372, never = 1 << 40;
    return switch (d.qualifier) {
      'ABT' || 'CAL' || 'EST' => (lo - five, hi + five),
      'BEF' || 'TO' => (-never, hi),
      'AFT' || 'FROM' => (lo, never),
      'BET' || 'FROMTO' => (lo, of(d.second!).$2),
      _ => (lo, hi),
    };
  }

  /// Deux faits de même sorte : identiques, conciliables, ou contraires.
  static Likeness likeness(Event x, Event y) {
    final same = fold(x.detail ?? '') == fold(y.detail ?? '') && (x.date?.gedcom ?? '') == (y.date?.gedcom ?? '') && (x.place == null) == (y.place == null) && (x.place == null || samePlace(x.place, y.place));
    if (same) return Likeness.same;
    final details = x.detail == null || y.detail == null || fold(x.detail!) == fold(y.detail!);
    final places = x.place == null || y.place == null || samePlace(x.place, y.place);
    return details && places && datesAgree(x.date, y.date) ? Likeness.compatible : Likeness.different;
  }
}
