/// Place chacun dans l'arbre « au fil » : une colonne par génération, les
/// ancêtres à gauche de la racine, sans jamais superposer deux personnes.
library;

import 'dart:math';

import 'kinship.dart';
import 'tree.dart';

class Spot {
  final int generation; // 0 pour la racine, positif vers les ancêtres
  final double row;
  const Spot(this.generation, this.row);
}

class TreeLayout {
  final Map<Person, Spot> spots;
  final Map<Person, int> weight; // ancêtres connus derrière chaque ancêtre direct
  final double rows;
  final int minGen, maxGen;
  TreeLayout(this.spots, this.weight, this.rows, this.minGen, this.maxGen);

  /// [only] restreint le dessin ; [spread] centre les enfants sur leurs parents.
  factory TreeLayout.build(FamilyTree tree, Person root, {Set<Person>? only, bool spread = false}) {
    bool free(Person p, Map<Person, int> gen) => !gen.containsKey(p) && (only == null || only.contains(p));
    final gen = <Person, int>{};
    final under = <Person, List<Person>>{};
    final order = <Person>[];

    void attach(Person p, Person? to, int g) {
      gen[p] = g;
      under[p] = [];
      if (to != null) under[to]!.add(p);
      order.add(p);
    }

    void grow(Person start, int g) {
      final from = order.length;
      attach(start, null, g);
      // D'abord l'ascendance, pour que rien ne vienne la couper.
      for (var i = from; i < order.length; i++) {
        final p = order[i];
        for (final q in [p.father, p.mother, ...p.lineParents].nonNulls) {
          if (free(q, gen)) attach(q, p, gen[p]! + 1);
        }
      }
      for (var i = from; i < order.length; i++) {
        final p = order[i];
        for (final q in p.children) {
          if (free(q, gen)) attach(q, p, gen[p]! - 1);
        }
        for (final q in p.partners) {
          if (free(q, gen)) attach(q, p, gen[p]!);
        }
        for (final q in p.parents) {
          if (free(q, gen)) attach(q, p, gen[p]! + 1);
        }
      }
    }

    grow(root, 0);
    final starts = [root];
    final rootYear = tree.estimatedYear(root.id);
    for (final p in only == null ? tree.persons.values : const <Person>[]) {
      if (gen.containsKey(p)) continue;
      final y = tree.estimatedYear(p.id);
      starts.add(p);
      grow(p, y == null || rootYear == null ? 0 : ((rootYear - y) / 28).round());
    }

    // Chaque sous-arbre connaît son encombrement par colonne ; on les empile
    // au plus près, des feuilles vers la racine.
    final offset = <Person, double>{};
    final shape = <Person, Map<int, (double, double)>>{};

    double gapBelow(Map<int, (double, double)> a, Map<int, (double, double)> b) {
      var need = double.negativeInfinity;
      final small = a.length < b.length ? a : b;
      for (final g in small.keys) {
        final x = a[g], y = b[g];
        if (x != null && y != null) need = max(need, x.$2 - y.$1 + 1);
      }
      return need;
    }

    void merge(Map<int, (double, double)> into, Map<int, (double, double)> s, double dy) {
      s.forEach((g, r) {
        final x = into[g];
        into[g] = x == null ? (r.$1 + dy, r.$2 + dy) : (min(x.$1, r.$1 + dy), max(x.$2, r.$2 + dy));
      });
    }

    for (final p in order.reversed) {
      final kids = under[p]!;
      final g = gen[p]!;
      final up = [for (final k in kids) if (gen[k]! == g + 1 && p.parents.contains(k)) k];
      final down = [for (final k in kids) if (spread && gen[k]! == g - 1) k];
      final others = [for (final k in kids) if (!up.contains(k) && !down.contains(k)) k];
      final me = <int, (double, double)>{};
      var self = 0.0;
      if (up.isNotEmpty) {
        merge(me, shape[up[0]]!, 0);
        offset[up[0]] = 0;
        self = 0;
        if (me[g] != null) self = max(self, me[g]!.$2 + 1);
        for (final k in up.skip(1)) {
          final s = shape[k]!;
          var dy = gapBelow(me, s);
          if (dy == double.negativeInfinity) dy = 1;
          dy = max(dy, 1);
          // Laisse à l'enfant une place entre ses deux parents.
          if (s[g] != null) dy = max(dy, self - s[g]!.$1 + 1);
          final low = me[g] == null ? double.negativeInfinity : me[g]!.$2 + 1;
          final high = s[g] == null ? double.infinity : s[g]!.$1 + dy - 1;
          self = min(max(dy / 2, low), high);
          offset[k] = dy;
          merge(me, s, dy);
        }
      }
      merge(me, {g: (self, self)}, 0);
      for (final k in others) {
        final s = shape[k]!;
        var dy = gapBelow(me, s);
        dy = dy == double.negativeInfinity ? self : max(dy, self);
        offset[k] = dy;
        merge(me, s, dy);
      }
      if (down.isNotEmpty) {
        final group = <int, (double, double)>{};
        var last = 0.0;
        for (final k in down) {
          final s = shape[k]!;
          final dy = group.isEmpty ? 0.0 : max(gapBelow(group, s), last + 1);
          offset[k] = last = dy;
          merge(group, s, dy);
        }
        var shift = self + others.where((k) => gen[k] == g).length / 2 - last / 2;
        // Les ascendants d'un conjoint peuvent occuper ces colonnes.
        final need = gapBelow(me, group);
        final clash = group.keys.any((c) =>
            me[c] != null && me[c]!.$1 < group[c]!.$2 + shift + 1 && me[c]!.$2 > group[c]!.$1 + shift - 1);
        if (clash) shift = max(shift, need);
        for (final k in down) {
          offset[k] = offset[k]! + shift;
        }
        merge(me, group, shift);
      }
      // Ramène tout autour de la personne.
      for (final k in kids) {
        offset[k] = offset[k]! - self;
        shape.remove(k);
      }
      shape[p] = {for (final e in me.entries) e.key: (e.value.$1 - self, e.value.$2 - self)};
    }

    final row = <Person, double>{};
    var cursor = 0.0;
    for (final s in starts) {
      final sh = shape[s]!;
      final top = sh.values.map((r) => r.$1).reduce(min), bottom = sh.values.map((r) => r.$2).reduce(max);
      row[s] = cursor - top;
      cursor += bottom - top + 3;
    }
    for (final p in order) {
      for (final k in under[p]!) {
        row[k] = row[p]! + offset[k]!;
      }
    }

    final direct = <Person>{};
    final queue = [root];
    while (queue.isNotEmpty) {
      final p = queue.removeLast();
      if (direct.add(p)) queue.addAll(p.lineParents);
    }
    final weight = <Person, int>{};
    for (final p in order.reversed) {
      if (!direct.contains(p)) continue;
      weight[p] = under[p]!.where(direct.contains).fold(0, (n, k) => n + 1 + (weight[k] ?? 0));
    }

    var lo = 0, hi = 0;
    for (final g in gen.values) {
      lo = min(lo, g);
      hi = max(hi, g);
    }
    return TreeLayout({for (final p in order) p: Spot(gen[p]!, row[p]!)}, weight, max(cursor - 3, 0), lo, hi);
  }
}

/// Descendants jusqu'à [depth] générations, conjoints compris.
Set<Person> descendantsOf(Person p, int depth, {bool partners = true}) {
  final out = {p, if (partners) ...p.partners};
  var level = {p};
  for (var i = 0; i < depth && level.isNotEmpty; i++) {
    level = {for (final q in level) ...q.children}..removeAll(out);
    out.addAll(level);
    if (partners) out.addAll([for (final q in level) ...q.partners]);
  }
  return out;
}

Set<Person> ancestorsWithin(Person p, int depth) => {
      for (final e in ancestors(p).entries)
        if (e.value <= depth) e.key
    };
