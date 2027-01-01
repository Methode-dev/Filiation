/// Croisements : deux branches dans la même commune la même année, avant de s'unir.
library;

import 'travels.dart';
import 'tree.dart';

/// L'une des 2, 4, 8 ou 16 branches, menée par un ancêtre.
class Branch {
  /// Numéro Sosa de la tête : 8 à 15 pour huit branches.
  final int number;
  final Person head;
  const Branch(this.number, this.head);
}

class Crossing {
  final Spot spot;
  final Branch a, b;
  final int from;
  int to;

  /// Vrai si une même année porte une présence prouvée de chaque côté.
  bool proven = false;

  /// L'année où l'on y voit le plus de monde, une année prouvée d'abord.
  int best;
  int _score = -1;

  /// Qui était là, avec sa présence la plus sûre.
  final Map<Person, Presence> sideA = {}, sideB = {};
  Crossing(this.spot, this.a, this.b, this.from)
      : to = from,
        best = from;
}

/// Ancêtres que deux branches partagent, et les plus proches de nous.
typedef Shared = ({Branch a, Branch b, int count, List<Person> nearest});

class Crossings {
  final Person root;

  /// 1 à 4 : deux, quatre, huit ou seize branches.
  final int depth;
  final Map<int, Person> _sosa = {};
  late final List<Branch> branches;

  /// Branches d'une personne, un bit par numéro ; [_direct] s'en tient aux ancêtres.
  final Map<Person, int> _direct = {}, _mask = {};
  Crossings(this.root, this.depth) {
    _sosa[1] = root;
    for (var n = 1; n < 1 << depth; n++) {
      final p = _sosa[n];
      if (p == null) continue;
      final f = p.father ?? (p.mother == null ? p.lineParents.firstOrNull : null), m = p.mother;
      if (f != null) _sosa[2 * n] = f;
      if (m != null) _sosa[2 * n + 1] = m;
    }
    final first = 1 << depth;
    branches = [for (var n = first; n < 2 * first; n++) if (_sosa[n] != null) Branch(n, _sosa[n]!)];
    for (final b in branches) {
      final bit = 1 << (b.number - first), todo = [b.head];
      while (todo.isNotEmpty) {
        final p = todo.removeLast(), old = _direct[p] ?? 0;
        if (old & bit != 0) continue;
        _direct[p] = old | bit;
        todo.addAll(p.lineParents);
      }
    }
  }

  int _bit(Branch b) => 1 << (b.number - (1 << depth));

  /// Un frère ou un cousin appartient aux branches de ses parents.
  int _of(Person p) {
    final known = _direct[p] ?? _mask[p];
    if (known != null) return known;
    _mask[p] = 0; // une boucle dans l'arbre s'arrête ici
    return _mask[p] = p.lineParents.fold(0, (m, q) => m | _of(q));
  }

  bool belongs(Person p, Branch b) => _of(p) & _bit(b) != 0;

  /// 1 : première branche, 2 : seconde, 3 : les deux, 0 : aucune.
  int side(Person p, Crossing c) => (belongs(p, c.a) ? 1 : 0) + (belongs(p, c.b) ? 2 : 0);

  /// Le couple qui unit les deux branches, et l'année : mariage, sinon premier enfant.
  (Person, Person, int?)? union(Branch a, Branch b) {
    var x = a.number, y = b.number;
    while (x >> 1 != y >> 1) {
      x >>= 1;
      y >>= 1;
    }
    final p = _sosa[x], q = _sosa[y], child = _sosa[x >> 1];
    if (p == null || q == null || child == null) return null;
    final f = child.parentFamilies.where((f) => f.partners.contains(p) && f.partners.contains(q)).firstOrNull;
    final births = [for (final c in f?.children ?? [child]) c.birthYear].nonNulls.toList()..sort();
    return (p, q, f?.marriage?.date?.year ?? births.firstOrNull);
  }

  List<Shared> get shared {
    final out = <Shared>[];
    for (final (i, a) in branches.indexed) {
      for (final b in branches.skip(i + 1)) {
        final both = _bit(a) | _bit(b);
        final l = [for (final e in _direct.entries) if (e.value & both == both) e.key];
        if (l.isEmpty) continue;
        final set = l.toSet();
        out.add((a: a, b: b, count: l.length, nearest: [for (final p in l) if (!p.children.any(set.contains)) p]));
      }
    }
    return out;
  }

  /// Une présence qui ne tient qu'à un acte postérieur à l'union ne compte pas.
  static bool _before(Presence w, int year, int? union, int span) =>
      union == null || (w.from.year < union && (w.next == null || w.next!.year < union || year - w.from.year <= span));

  List<Crossing> find(Travels t, int span) {
    final here = <(Spot, int), List<(Person, Presence, int)>>{};
    for (final p in t.of.keys) {
      final m = _of(p), life = t.range(p, span);
      if (m == 0 || life == null) continue;
      for (var y = life.$1; y <= life.$2; y++) {
        final w = t.at(p, y, span);
        if (w != null && w.sure != Sure.unknown) (here[(w.spot, y)] ??= []).add((p, w, m));
      }
    }
    final years = here.keys.toList()..sort((a, b) => a.$2 - b.$2);
    final unions = {for (final (i, a) in branches.indexed) for (final b in branches.skip(i + 1)) (a, b): union(a, b)?.$3};
    final open = <(Spot, Branch, Branch), Crossing>{}, out = <Crossing>[];
    for (final k in years) {
      final (spot, y) = k;
      final who = here[k]!;
      if (who.length < 2) continue;
      final all = who.fold(0, (m, x) => m | x.$3);
      for (final MapEntry(key: (a, b), value: u) in unions.entries) {
        final ba = _bit(a), bb = _bit(b);
        if (all & ba == 0 || all & bb == 0 || (u != null && y >= u)) continue;
        final inA = [for (final x in who) if (x.$3 & ba != 0 && x.$3 & bb == 0 && _before(x.$2, y, u, span)) x];
        final inB = [for (final x in who) if (x.$3 & bb != 0 && x.$3 & ba == 0 && _before(x.$2, y, u, span)) x];
        if (inA.isEmpty || inB.isEmpty) continue;
        var c = open[(spot, a, b)];
        if (c == null || y - c.to > 5) out.add(c = open[(spot, a, b)] = Crossing(spot, a, b, y));
        c.to = y;
        bool sure(List<(Person, Presence, int)> l) => l.any((x) => x.$2.sure == Sure.proven);
        final proven = sure(inA) && sure(inB), score = inA.length + inB.length + (proven ? 1 << 20 : 0);
        c.proven |= proven;
        if (score > c._score) {
          c._score = score;
          c.best = y;
        }
        for (final (side, l) in [(c.sideA, inA), (c.sideB, inB)]) {
          for (final (p, w, _) in l) {
            if (side[p] == null || w.sure.index > side[p]!.sure.index) side[p] = w;
          }
        }
      }
    }
    int size(Crossing c) => c.sideA.length + c.sideB.length;
    return out..sort((x, y) => x.proven != y.proven ? (x.proven ? -1 : 1) : size(x) != size(y) ? size(y) - size(x) : x.from - y.from);
  }
}
