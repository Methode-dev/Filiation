/// Parenté : ascendance, chemins, noms des liens, lignées et contrôles.
library;

import 'dart:math';

import '../i18n.dart';
import 'bond.dart';
import 'tree.dart';
import 'witness.dart';

/// Distance de chaque ancêtre, la personne elle-même comprise (0).
Map<Person, int> ancestors(Person p) {
  final depth = {p: 0};
  final queue = [p];
  for (var i = 0; i < queue.length; i++) {
    for (final q in queue[i].lineParents) {
      if (depth.containsKey(q)) continue;
      depth[q] = depth[queue[i]]! + 1;
      queue.add(q);
    }
  }
  return depth;
}

/// La personne d'où regarder l'arbre à la première ouverture : celle qui a le
/// plus d'ancêtres connus, la plus jeune en cas d'égalité.
Person? defaultRoot(FamilyTree t) {
  Person? best;
  var bestScore = -1;
  for (final p in t.persons.values) {
    if (p.children.isNotEmpty && p.parents.isNotEmpty) continue;
    final score = ancestors(p).length;
    if (score > bestScore ||
        (score == bestScore && (p.birthYear ?? 0) > (best?.birthYear ?? 0))) {
      best = p;
      bestScore = score;
    }
  }
  return best ?? t.persons.values.firstOrNull;
}

class Kinship {
  final Person root;
  final Map<Person, int> rootAncestors;
  final String _called;

  /// [called] : comment nommer la racine quand son prénom ne doit pas paraître.
  Kinship(this.root, {String? called})
      : _called = called ?? root.firstName,
        rootAncestors = ancestors(root);

  /// Chemin de [p] jusqu'à la racine. Le sang d'abord, l'alliance sinon.
  List<Person> path(Person p) => _blood(p)?.$1 ?? _any(p);

  /// Ancêtres communs les plus proches, avec leur distance à [p] et à la racine.
  (List<Person>, int, int)? common(Person p) {
    final b = _blood(p);
    if (b == null) return null;
    final mine = ancestors(p);
    final (_, toRoot, toP, c) = b;
    return ([c, for (final q in c.partners) if (mine[q] == toP && rootAncestors[q] == toRoot) q], toP, toRoot);
  }

  (List<Person>, int, int, Person)? _blood(Person p) {
    final mine = ancestors(p);
    Person? common;
    var best = 1 << 30;
    for (final e in mine.entries) {
      final d = rootAncestors[e.key];
      if (d != null && d + e.value < best) {
        best = d + e.value;
        common = e.key;
      }
    }
    if (common == null) return null;
    List<Person> climb(Person from, Map<Person, int> depth) {
      // Redescend de l'ancêtre commun en suivant les profondeurs décroissantes.
      final line = [common!];
      while (line.last != from) {
        final d = depth[line.last]!;
        line.add(line.last.children.firstWhere((c) => depth[c] == d - 1 && c.lineParents.contains(line.last)));
      }
      return line;
    }

    final up = climb(p, mine).reversed.toList();
    final down = climb(root, rootAncestors);
    return ([...up, ...down.skip(1)], rootAncestors[common]!, mine[common]!, common);
  }

  List<Person> _any(Person p) {
    final from = <Person, Person?>{p: null};
    final queue = [p];
    for (var i = 0; i < queue.length; i++) {
      if (queue[i] == root) break;
      for (final q in [...queue[i].partners, ...queue[i].children, ...queue[i].parents]) {
        if (from.containsKey(q)) continue;
        from[q] = queue[i];
        queue.add(q);
      }
    }
    if (!from.containsKey(root)) return const [];
    final out = <Person>[];
    for (Person? q = root; q != null; q = from[q]) {
      out.add(q);
    }
    return out.reversed.toList();
  }

  String relation(Person p) {
    if (p == root) return tr('De cujus, au centre de l’arbre', 'Central person of the tree');
    final who = _called;
    final b = _blood(p);
    if (b != null) return _through(p, b);
    // Hors de la lignée suivie : l'autre couple de parents, ou un beau-parent.
    if (root.parents.contains(p)) return _of(root.bondWith(p).parent(p), who);
    if (p.parents.contains(root)) {
      final word = p.bondWith(root).child(p);
      return word.isEmpty ? tr('${p.isFemale ? 'Fille' : p.isMale ? 'Fils' : 'Enfant'} de naissance ${_de(who)}', 'Birth child of $who') : _of(word, who, by: p.bondWith(root) != Bond.step);
    }
    if (root.partners.contains(p)) return tr('${_g(p, 'Conjoint', 'Conjointe')} ${_de(who)}', 'Partner of $who');
    for (final q in p.partners) {
      final c = _blood(q);
      if (c == null) continue;
      return tr('${_g(p, 'Conjoint', 'Conjointe')} ${_de(q.name)}', 'Partner of ${q.name}');
    }
    final seen = p.appearances.firstOrNull;
    if (_any(p).isEmpty && seen != null) return '${seen.$3.label}${isFrench ? ' ' : ''}: ${recordTitle(seen.$1, seen.$2)}';
    return _any(p).isEmpty
        ? tr('Sans lien connu avec $who', 'No known link to $who')
        : tr('Parenté par alliance avec $who', 'Related to $who by marriage');
  }

  /// Un lien d'adoption sur le chemin se dit : « Grand-père de Zoé, par adoption ».
  String _through(Person p, (List<Person>, int, int, Person) b) {
    final way = b.$1, plain = _name(p, b.$2, b.$3, _called, half: b.$2 == 1 && b.$3 == 1 && _half(root, p));
    var adopted = false;
    for (var i = 0; i + 1 < way.length; i++) {
      final (c, q) = way[i + 1].lineParents.contains(way[i]) ? (way[i + 1], way[i]) : (way[i], way[i + 1]);
      adopted |= c.bondWith(q) == Bond.adopted;
    }
    if (!adopted) return plain;
    return way.length == 2 && b.$3 == 0 ? _of(Bond.adopted.parent(p), _called) : tr('$plain, par adoption', '$plain, by adoption');
  }

  /// Un seul parent en commun, quand les deux parents de chacun sont connus.
  static bool _half(Person a, Person b) =>
      a.lineParents.length > 1 && b.lineParents.length > 1 && a.lineParents.where(b.lineParents.contains).length == 1;

  static String _of(String word, String who, {bool by = false}) => '${word[0].toUpperCase()}${word.substring(1)} ${by ? tr('par $who', 'by $who') : tr(_de(who), 'of $who')}';

  static String _g(Person p, String m, String f) => p.isFemale ? f : m;
  static String _de(String who) => RegExp(r'^[aeiouyh]').hasMatch(fold(who)) ? 'd’$who' : 'de $who';

  /// « first cousin once removed » : le plus court des deux chemins donne le
  /// rang, leur différence le décalage.
  static String _cousin(int a, int o) {
    const rank = ['first', 'second', 'third', 'fourth', 'fifth', 'sixth', 'seventh', 'eighth', 'ninth', 'tenth'];
    final n = min(a, o) - 1, off = (a - o).abs();
    return '${n <= rank.length ? rank[n - 1] : '${n}th'} cousin${switch (off) { 0 => '', 1 => ' once removed', 2 => ' twice removed', _ => ' $off times removed' }}';
  }

  /// [a] générations de la racine à l'ancêtre commun, [o] de la personne à lui.
  static String _name(Person p, int a, int o, String who, {bool half = false}) {
    final f = p.isFemale;
    if (!isFrench) {
      String great(int n, String s) => n == 0 ? s : n == 1 ? 'great-$s' : '$n× great-$s';
      final s = o == 0
          ? (a == 1 ? (f ? 'mother' : 'father') : great(a - 2, f ? 'grandmother' : 'grandfather'))
          : a == 0
              ? (o == 1 ? (f ? 'daughter' : 'son') : great(o - 2, f ? 'granddaughter' : 'grandson'))
              : a == 1 && o == 1
                  ? '${half ? 'half-' : ''}${f ? 'sister' : 'brother'}'
                  : o == 1
                      ? great(a - 2, f ? 'aunt' : 'uncle')
                      : a == 1
                          ? great(o - 2, f ? 'niece' : 'nephew')
                          : _cousin(a, o);
      final text = '$s of $who';
      return text[0].toUpperCase() + text.substring(1);
    }
    final de = _de(who);
    if (o == 0) {
      return switch (a) {
        1 => '${f ? 'Mère' : 'Père'} $de',
        2 => '${f ? 'Grand-mère' : 'Grand-père'} $de',
        3 => 'Arrière-grand-${f ? 'mère' : 'père'} $de',
        4 => 'Arrière-arrière-grand-${f ? 'mère' : 'père'} $de',
        _ => 'Ancêtre $de à la ${a}e génération'
      };
    }
    if (a == 0) {
      return switch (o) {
        1 => '${f ? 'Fille' : 'Fils'} $de',
        2 => '${f ? 'Petite-fille' : 'Petit-fils'} $de',
        3 => 'Arrière-petit${f ? 'e-fille' : '-fils'} $de',
        _ => 'Descendant${f ? 'e' : ''} $de à la ${o}e génération'
      };
    }
    if (o == 1) {
      return switch (a) {
        1 => '${half ? (f ? 'Demi-sœur' : 'Demi-frère') : f ? 'Sœur' : 'Frère'} $de',
        2 => '${f ? 'Tante' : 'Oncle'} $de',
        3 => 'Grand-${f ? 'tante' : 'oncle'} $de',
        4 => 'Arrière-grand-${f ? 'tante' : 'oncle'} $de',
        _ => '${f ? 'Sœur' : 'Frère'} d’un ancêtre $de à la ${a - 1}e génération'
      };
    }
    if (a == 1) {
      return switch (o) {
        2 => '${f ? 'Nièce' : 'Neveu'} $de',
        3 => '${f ? 'Petite-nièce' : 'Petit-neveu'} $de',
        _ => 'Descendant${f ? 'e' : ''} d’un frère ou d’une sœur $de'
      };
    }
    if (a == 2 && o == 2) return '${f ? 'Cousine germaine' : 'Cousin germain'} $de';
    if (a == 3 && o == 3) return '${f ? 'Cousine issue' : 'Cousin issu'} de germain $de';
    return 'Cousin${f ? 'e' : ''} $de au ${a + o}e degré';
  }
}

/// Premier numéro Sosa-Stradonitz de chaque ancêtre.
Map<Person, BigInt> sosaNumbers(Person root) {
  final n = {root: BigInt.one};
  final queue = [root];
  for (var i = 0; i < queue.length; i++) {
    final p = queue[i], k = n[p]! * BigInt.two;
    final f = p.father ?? (p.mother == null ? p.lineParents.firstOrNull : null), m = p.mother;
    if (f != null && !n.containsKey(f)) {
      n[f] = k;
      queue.add(f);
    }
    if (m != null && !n.containsKey(m)) {
      n[m] = k + BigInt.one;
      queue.add(m);
    }
  }
  return n;
}

class Lineage {
  final Person head;
  final List<Person> members;
  final int index;
  Lineage(this.head, this.members, this.index);
}

/// Sépare l'ascendance en grandes branches : on ouvre toujours la plus fournie,
/// jusqu'à [wanted] lignées. Les personnes du tronc n'appartiennent à aucune.
List<Lineage> lineages(Person root, {int wanted = 6}) {
  final taken = {root};
  final open = <Person, List<Person>>{};
  final placed = <Person>{}; // tous ceux des branches ouvertes

  // Chaque ancêtre va à la première branche qui l'atteint, au plus court.
  List<List<Person>> split(List<Person> heads) {
    final owner = <Person, int>{};
    final queue = <Person>[];
    for (var i = 0; i < heads.length; i++) {
      if (taken.contains(heads[i]) || owner.containsKey(heads[i]) || placed.contains(heads[i])) continue;
      owner[heads[i]] = i;
      queue.add(heads[i]);
    }
    for (var i = 0; i < queue.length; i++) {
      for (final p in queue[i].lineParents) {
        if (taken.contains(p) || owner.containsKey(p) || placed.contains(p)) continue;
        owner[p] = owner[queue[i]]!;
        queue.add(p);
      }
    }
    return [
      for (var i = 0; i < heads.length; i++)
        [for (final p in queue) if (owner[p] == i) p]
    ];
  }

  void expand(Person p) {
    final heads = p.lineParents;
    final parts = split(heads);
    for (var i = 0; i < heads.length; i++) {
      if (parts[i].isEmpty) continue;
      open[heads[i]] = parts[i];
      placed.addAll(parts[i]);
    }
  }

  expand(root);
  while (open.isNotEmpty && open.length < wanted) {
    final next = open.keys.where((p) => open[p]!.length > 1).fold<Person?>(
        null, (a, b) => a == null || open[b]!.length > open[a]!.length ? b : a);
    if (next == null) break;
    placed.removeAll(open.remove(next)!);
    taken.add(next);
    expand(next);
  }
  // De haut en bas, dans l'ordre du dessin : côté père d'abord.
  final order = <Person>[];
  final seen = <Person>{};
  void walk(Person p) {
    if (!seen.add(p)) return;
    if (open.containsKey(p)) {
      order.add(p);
    } else {
      [p.father, p.mother].nonNulls.forEach(walk);
    }
  }

  walk(root);
  return [for (var i = 0; i < order.length; i++) Lineage(order[i], open[order[i]]!, i)];
}

/// Un père dit inconnu par l'acte, ou un enfant trouvé : rien à chercher là.
bool _missesParent(Person p) =>
    p.lineParents.length < (p.status(BirthStatus.fatherUnknown) ? 1 : 2) && !p.status(BirthStatus.foundling);

/// Ce qu'il manque sur une fiche, du plus utile au moins utile.
List<String> gaps(Person p) => [
      if (p.birthDate == null) tr('la date de naissance', 'the birth date'),
      if (p.birthPlace == null) tr('le lieu de naissance', 'the birthplace'),
      if (_missesParent(p))
        p.lineParents.isEmpty && !p.status(BirthStatus.fatherUnknown)
            ? tr('les parents', 'the parents')
            : p.father == null && !p.status(BirthStatus.fatherUnknown)
                ? tr('le père', 'the father')
                : tr('la mère', 'the mother'),
      if (p.families.any((f) => f.partners.length == 2 && f.marriage?.date == null))
        tr('la date de mariage', 'the marriage date'),
      if (!p.maybeLiving && p.deathDate == null) tr('la date de décès', 'the death date'),
      if (!p.sourced) tr('une source', 'a source'),
    ];

/// Ancêtres directs dont on ignore les parents, les plus proches d'abord :
/// c'est là que l'arbre peut encore pousser.
List<(Person, int)> brickWalls(Person root) => [
      for (final e in ancestors(root).entries)
        if (_missesParent(e.key)) (e.key, e.value)
    ]..sort((a, b) => a.$2.compareTo(b.$2));

List<(String, List<Person>)> tally(Iterable<Person> people, Iterable<String> Function(Person) keys, {int top = 8}) {
  final m = <String, List<Person>>{};
  final names = <String, String>{};
  for (final p in people) {
    for (final k in {for (final s in keys(p)) if (s.trim().isNotEmpty) s.trim()}) {
      final f = fold(k);
      names.putIfAbsent(f, () => k);
      (m[f] ??= []).add(p);
    }
  }
  final rows = [for (final e in m.entries) (names[e.key]!, e.value)]
    ..sort((a, b) => b.$2.length.compareTo(a.$2.length));
  return rows.sublist(0, min(top, rows.length));
}
