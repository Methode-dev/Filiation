/// Où se trouvait chaque personne, année après année, et avec quelle certitude.
library;

import 'dart:math';

import '../gedcom/date.dart';
import '../i18n.dart';
import 'gazetteer.dart';
import 'tree.dart';

/// Un lieu posé sur la carte.
class Spot {
  final String name;
  final double lat, lon;

  /// Département français (« 59 »), ou pays (« BE ») ailleurs ; vide si inconnu.
  final String zone;

  /// Habitants aujourd'hui.
  final int population;
  const Spot(this.name, this.lat, this.lon, this.zone, [this.population = 0]);
}

/// Un événement daté et localisé, vu depuis une personne.
class Trace {
  final int year;
  final double order;
  final Spot spot;
  final Event event;

  /// L'époux du mariage, ou l'enfant qui naît.
  final Person? other;
  final bool birthOfChild;

  /// Daté de l'année même, et pas seulement déduit.
  final bool exact;
  final bool sourced;
  Trace(this.event, this.spot, this.year, this.order, {this.other, this.birthOfChild = false, required this.exact, required this.sourced});

  bool get proves => exact && sourced;

  /// Vu du père, une naissance ne dit pas qu'il était sur place.
  bool get deduced => birthOfChild && !exact && (event.date?.qualifier ?? '').isEmpty;
  String get label {
    if (birthOfChild) return tr('Naissance de ${other!.name}', 'Birth of ${other!.name}');
    if (other != null) return tr('${event.label} avec ${other!.name}', '${event.label} with ${other!.name}');
    return event.detail == null || event.tag == 'EVEN' ? event.label : '${event.label}${tr(' :', ':')} ${event.detail}';
  }
}

enum Sure { unknown, probable, proven }

class Presence {
  final Spot spot;
  final Sure sure;

  /// La trace qui la justifie, et la suivante quand deux traces l'encadrent.
  final Trace from;
  final Trace? next;
  const Presence(this.spot, this.sure, this.from, [this.next]);
}

class Travels {
  final FamilyTree tree;
  final Town? Function(String place) locate;

  /// Sans les personnes peut-être en vie, ni ce qu'elles ont vécu avec d'autres.
  final bool hideLiving;
  final Map<Person, List<Trace>> of = {};
  final Map<String, Spot> _spots = {};
  Travels(this.tree, this.locate, {this.hideLiving = false}) {
    for (final p in tree.persons.values) {
      if (hides(p)) continue;
      final l = _trace(p);
      if (l.isNotEmpty) of[p] = l;
    }
  }

  bool hides(Person p) => hideLiving && p.maybeLiving;
  Iterable<Spot> get spots => _spots.values;

  Spot? _spot(Event e) {
    final place = e.place;
    if (place == null) return null;
    final pin = mapOf(e), town = locate(place);
    if (pin == null && town == null) return null;
    final lat = pin?.$1 ?? town!.lat, lon = pin?.$2 ?? town!.lon;
    return _spots.putIfAbsent('${lat.toStringAsFixed(2)}/${lon.toStringAsFixed(2)}',
        () => Spot(town?.name ?? shortPlace(place), lat, lon, town == null ? '' : town.country == 'FR' ? town.area : town.country, town?.population ?? 0));
  }

  List<Trace> _trace(Person p) {
    final out = <Trace>[];
    void add(Event e, {Person? other, bool child = false}) {
      final d = e.date;
      if (d?.year == null) return;
      final s = _spot(e);
      if (s == null) return;
      final sourced = e.citations.isNotEmpty;
      final deduced = child && !p.isFemale;
      final a = d!.first!, b = d.second;
      if (b != null && a.gregorian.year != b.gregorian.year) {
        // « De 1850 à 1860 » borne une présence ; « entre » ne dit que le milieu.
        final ends = d.qualifier == 'FROMTO' ? [a, b] : null;
        for (final y in ends ?? const <DayDate>[]) {
          out.add(Trace(e, s, y.gregorian.year, y.ordinal, other: other, birthOfChild: child, exact: false, sourced: sourced));
        }
        if (ends == null) {
          final mid = (a.ordinal + b.ordinal) / 2;
          out.add(Trace(e, s, mid.floor(), mid, other: other, birthOfChild: child, exact: false, sourced: sourced));
        }
        return;
      }
      // « An XII » sans mois court sur deux années.
      final vague = a.calendar == Calendar.french && a.month == 0;
      out.add(Trace(e, s, a.gregorian.year, a.ordinal, other: other, birthOfChild: child, //
          exact: (d.qualifier.isEmpty || b != null) && !vague && !deduced, sourced: sourced));
    }

    p.events.forEach(add);
    for (final f in p.families) {
      final o = f.other(p);
      if (o == null || !hides(o)) {
        for (final e in f.events) {
          add(e, other: o);
        }
      }
      for (final c in f.children) {
        if (!hides(c) && c.birth != null && f.bond(c, p).index == 0) add(c.birth!, other: c, child: true);
      }
    }
    final (lo, hi) = _bounds(p);
    return out
      ..removeWhere((t) => t.year < lo || t.year > hi)
      ..sort((a, b) => a.order.compareTo(b.order));
  }

  /// La vie, élargie quand ses dates sont approximatives.
  static (int, int) _bounds(Person p) {
    int slack(GedDate d, String open) => switch (d.qualifier) { '' || 'INT' || 'FROMTO' => 0, 'BET' => 0, final q when q == open => 15, _ => 5 };
    final b = p.birthDate, d = p.deathDate;
    return (
      b?.year == null ? -9999 : b!.year! - slack(b, 'BEF'),
      d?.year == null ? 9999 : max(d!.year!, d.second?.gregorian.year ?? 0) + slack(d, 'AFT'),
    );
  }

  /// Première et dernière année où la personne peut être montrée.
  (int, int)? range(Person p, int span) {
    final l = of[p];
    if (l == null) return null;
    final first = l.first.year, last = l.last.year;
    final from = p.birthYear == null ? first : min(p.birthYear!, first);
    final to = p.deathYear != null ? max(p.deathYear!, last) : p.birthYear != null ? max(p.birthYear! + 80, last + span) : last + 30;
    return (from, max(to, last));
  }

  Presence? at(Person p, int year, int span) {
    final l = of[p];
    if (l == null) return null;
    final (from, to) = range(p, span)!;
    if (year < from || year > to) return null;
    Trace? before, after, same;
    for (final t in l) {
      if (t.year < year) {
        before = t;
      } else if (t.year == year) {
        if (same == null || t.proves || !same.proves) same = t;
      } else {
        after = t;
        break;
      }
    }
    if (same != null) return Presence(same.spot, same.proves ? Sure.proven : Sure.probable, same);
    if (before != null && after != null && identical(before.spot, after.spot)) return Presence(before.spot, Sure.probable, before, after);
    if (before != null && year - before.year <= span) return Presence(before.spot, Sure.probable, before);
    if (after != null && after.year - year <= span) return Presence(after.spot, Sure.probable, after);
    return before == null ? null : Presence(before.spot, Sure.unknown, before);
  }

  /// Bornes de toutes les traces.
  late final (int, int) years = () {
    final all = [for (final l in of.values) for (final t in l) t.year];
    return all.isEmpty ? (1800, 1900) : (all.reduce(min), all.reduce(max));
  }();

  /// Combien de personnes par année, selon la certitude : [année - première].
  List<List<int>> counts(int span, {Set<Person>? only}) {
    final (a, b) = years;
    final out = [for (var y = a; y <= b; y++) [0, 0, 0]];
    for (final p in of.keys) {
      if (only != null && !only.contains(p)) continue;
      final (from, to) = range(p, span)!;
      for (var y = max(a, from); y <= min(b, to); y++) {
        final w = at(p, y, span);
        if (w != null) out[y - a][w.sure.index]++;
      }
    }
    return out;
  }
}
