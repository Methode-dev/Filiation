/// Détection d'anomalies : âges impossibles, dates dans le désordre, doublons.
library;

import '../i18n.dart';
import 'bond.dart';
import 'search.dart';
import 'tree.dart';

enum Rule {
  deathBeforeBirth, baptismBeforeBirth, burialBeforeDeath, tooOld, noDeath, earlyMarriage, marriageAfterDeath, //
  youngParent, oldParent, bornAfterParent, closeSiblings, future, ownAncestor, duplicate, severalParents, ageGap, badDate, alone
}

extension RuleInfo on Rule {
  String get label => switch (this) {
        Rule.deathBeforeBirth => tr('Décès avant la naissance', 'Death before birth'),
        Rule.baptismBeforeBirth => tr('Baptême avant la naissance', 'Baptism before birth'),
        Rule.burialBeforeDeath => tr('Inhumation avant le décès', 'Burial before death'),
        Rule.tooOld => tr('Vie de plus de 110 ans', 'Lived past 110'),
        Rule.noDeath => tr('Encore en vie à plus de 110 ans', 'Still alive past 110'),
        Rule.earlyMarriage => tr('Mariage avant 15 ans', 'Married before 15'),
        Rule.marriageAfterDeath => tr('Mariage après le décès', 'Married after death'),
        Rule.youngParent => tr('Parent trop jeune', 'Parent too young'),
        Rule.oldParent => tr('Parent trop âgé', 'Parent too old'),
        Rule.bornAfterParent => tr('Naissance après le décès d’un parent', 'Born after a parent’s death'),
        Rule.closeSiblings => tr('Naissances trop rapprochées', 'Births too close together'),
        Rule.future => tr('Date dans le futur', 'Date in the future'),
        Rule.ownAncestor => tr('Boucle dans la filiation', 'Loop in the descent'),
        Rule.duplicate => tr('Doublons possibles', 'Possible duplicates'),
        Rule.severalParents => tr('Plusieurs couples de parents', 'Several sets of parents'),
        Rule.ageGap => tr('Plus de 40 ans entre conjoints', 'Partners over 40 years apart'),
        Rule.badDate => tr('Date illisible', 'Unreadable date'),
        Rule.alone => tr('Personne sans aucun lien', 'Person with no links'),
      };

  /// Contradiction certaine, ou simple point à relire.
  bool get serious => !{Rule.noDeath, Rule.severalParents, Rule.ageGap, Rule.badDate, Rule.alone, Rule.duplicate, Rule.oldParent}.contains(this);
}

class Issue {
  final Rule rule;
  final String detail;
  final List<Person> persons;
  Issue(this.rule, this.persons, this.detail);

  /// Change si les dates en cause changent : une fiche corrigée se recontrôle.
  String get key => '${rule.name}:${persons.map((p) => p.id).join('+')}:$detail';
}

List<Issue> checkTree(FamilyTree t) {
  final out = <Issue>[];
  void add(Rule r, List<Person> who, String detail) => out.add(Issue(r, who, detail));
  final now = DateTime.now();
  String years(int n) => tr('$n ans', '$n years');

  // Compare au jour près quand les deux dates sont exactes, à l'année sinon.
  bool before(Event? a, Event? b) {
    final x = a?.date, y = b?.date;
    if (x?.first == null || y?.first == null || {'BEF', 'TO', 'BET'}.contains(y!.qualifier) || {'AFT', 'FROM', 'BET'}.contains(x!.qualifier)) return false;
    if (x.exact && y.exact) return x.ordinal! < y.ordinal! - .0001;
    if (x.qualifier.isNotEmpty || y.qualifier.isNotEmpty) return x.year! < y.year! - 3;
    return x.year! < y.year!;
  }

  String versus(Event a, Event b) => '${a.symbol ?? a.label} ${a.date!.label}, ${b.symbol ?? b.label} ${b.date!.label}';

  final loop = _looped(t);
  for (final p in t.persons.values) {
    final b = p.birth ?? p.baptism, d = p.death;
    final by = p.birthYear, dy = p.deathYear;
    if (before(d, b)) add(Rule.deathBeforeBirth, [p], versus(d!, b!));
    if (before(p.baptism, p.birth)) add(Rule.baptismBeforeBirth, [p], versus(p.birth!, p.baptism!));
    if (before(p.burial, d)) add(Rule.burialBeforeDeath, [p], versus(d!, p.burial!));
    if (by != null && dy != null && dy - by > 110) add(Rule.tooOld, [p], years(dy - by));
    if (by != null && !p.isDead && now.year - by > 110) add(Rule.noDeath, [p], tr('né${p.isFemale ? 'e' : ''} il y a ${now.year - by} ans, sans décès saisi', 'born ${now.year - by} years ago, no death recorded'));
    if (loop.contains(p)) add(Rule.ownAncestor, [p], tr('figure parmi ses propres ancêtres', 'is among their own ancestors'));
    // Des parents adoptifs ou un remariage déclarés expliquent la seconde famille.
    if (p.parentFamilies.where((f) => !f.explained(p)).length > 1) add(Rule.severalParents, [p], tr('${p.parentFamilies.length} couples', '${p.parentFamilies.length} couples'));
    if (p.parentFamilies.isEmpty && p.families.isEmpty && p.company.isEmpty && t.persons.length > 1) add(Rule.alone, [p], '');
    for (final e in p.events) {
      if (e.date == null) continue;
      if (e.date!.first == null) add(Rule.badDate, [p], '${e.label} : ${e.date!.raw}');
      if (e.date!.ordinal != null && e.date!.year! > now.year) add(Rule.future, [p], '${e.label} : ${e.date!.label}');
    }
    if (by == null) continue;
    for (final q in p.parents) {
      if (p.bondWith(q) != Bond.birth) continue;
      final y = q.birthYear;
      if (y != null) {
        final age = by - y;
        if (age < 15) {
          add(Rule.youngParent, [q, p], age < 0 ? tr('parent né après son enfant', 'parent born after the child') : tr('$age ans à la naissance', 'aged $age at the birth'));
        } else if (age > (q.isFemale ? 52 : 80)) {
          add(Rule.oldParent, [q, p], tr('$age ans à la naissance', 'aged $age at the birth'));
        }
      }
      final z = q.deathDate;
      // Un enfant posthume reste possible dans l'année qui suit le décès du père.
      if (z?.year != null && z!.qualifier != 'AFT' && z.qualifier != 'FROM') {
        final late = z.exact && p.birthDate!.exact ? p.birthDate!.ordinal! - z.ordinal! > (q.isFemale ? .003 : .8) : by > z.year! + (q.isFemale ? 0 : 1);
        if (late) add(Rule.bornAfterParent, [q, p], tr('+ ${z.label}, enfant ° ${p.birthDate!.label}', '+ ${z.label}, child ° ${p.birthDate!.label}'));
      }
    }
  }
  for (final f in t.families.values) {
    final m = f.marriage;
    for (final e in f.events) {
      if (e.date?.ordinal != null && e.date!.year! > now.year) add(Rule.future, f.partners, '${e.label} : ${e.date!.label}');
      if (e.date != null && e.date!.first == null) add(Rule.badDate, f.partners, '${e.label} : ${e.date!.raw}');
    }
    if (m?.date?.year != null) {
      for (final p in f.partners) {
        final b = p.birthDate;
        if (b?.year != null) {
          final age = b!.exact && m!.date!.exact ? (m.date!.ordinal! - b.ordinal!).floor() : m!.date!.year! - b.year!;
          if (age < 15) add(Rule.earlyMarriage, [p], age < 0 ? tr('mariage avant la naissance', 'married before birth') : tr('x à $age ans', 'x at $age'));
        }
        if (before(p.death, m)) add(Rule.marriageAfterDeath, [p], versus(p.death!, m!));
      }
    }
    if (f.partners.length == 2) {
      final a = f.partners[0].birthYear, b = f.partners[1].birthYear;
      if (a != null && b != null && (a - b).abs() > 40) add(Rule.ageGap, f.partners, years((a - b).abs()));
    }
    final kids = [for (final c in f.children) if (c.birth?.date?.exact ?? false) c]..sort(byBirth);
    for (var i = 1; i < kids.length; i++) {
      final gap = (kids[i].birthDate!.ordinal! - kids[i - 1].birthDate!.ordinal!) * 365;
      final a = kids[i - 1], b = kids[i];
      final blood = f.partners.isEmpty || f.partners.any((p) => f.bond(a, p) == Bond.birth && f.bond(b, p) == Bond.birth);
      if (blood && gap > 3 && gap < 215) add(Rule.closeSiblings, [kids[i - 1], kids[i]], tr('${gap.round()} jours d’écart', '${gap.round()} days apart'));
    }
  }
  _duplicates(t, add);
  out.sort((a, b) => a.rule.index.compareTo(b.rule.index));
  return out;
}

/// Même nom à l'oreille, un prénom commun et des années proches.
void _duplicates(FamilyTree t, void Function(Rule, List<Person>, String) add) {
  final groups = <String, List<Person>>{};
  for (final p in t.persons.values) {
    if (p.surname.isEmpty || p.given.isEmpty) continue;
    (groups['${phonetic(p.surname)}|${phonetic(p.firstName)}'] ??= []).add(p);
  }
  for (final g in groups.values) {
    if (g.length < 2 || g.length > 400) continue;
    g.sort(byBirth);
    for (var i = 0; i < g.length; i++) {
      for (var j = i + 1; j < g.length; j++) {
        final a = g[i], b = g[j];
        final x = a.birthYear, y = b.birthYear;
        // Trié par naissance : au-delà de deux ans d'écart, inutile de continuer.
        if (x != null && y != null && y - x > 2) break;
        if (a.parents.contains(b) || b.parents.contains(a) || (a.sex != b.sex && a.sex != 'U' && b.sex != 'U')) continue;
        final dx = a.deathYear, dy = b.deathYear;
        if (dx != null && dy != null && (dx - dy).abs() > 2) continue;
        if (a.birthDate?.exact == true && b.birthDate?.exact == true && a.birthDate!.gedcom != b.birthDate!.gedcom) continue;
        final sameParents = a.parents.isNotEmpty && a.parents.any(b.parents.contains);
        final sameBirth = x != null && y != null;
        final sameName = a.sortKey == b.sortKey;
        final samePartner = a.partners.any((p) => b.partners.any((q) => p == q || (p.sortKey == q.sortKey && p.surname.isNotEmpty)));
        // Sans année des deux côtés, il faut un proche commun pour conclure.
        if (!samePartner && !(sameBirth && (sameName || sameParents)) && !(sameName && sameParents)) continue;
        add(Rule.duplicate, [a, b], [
          if (sameBirth) x == y ? tr('même année de naissance', 'same birth year') : tr('nés à ${y - x} an${y - x > 1 ? 's' : ''} près', 'born ${y - x} year(s) apart'),
          if (sameParents) tr('mêmes parents', 'same parents'),
          if (samePartner) tr('même conjoint', 'same partner'),
        ].join(', '));
      }
    }
  }
}

/// Ceux qui figurent parmi leurs propres ancêtres. On écarte d'abord, de proche
/// en proche, qui n'a plus de parents puis qui n'a plus d'enfants : il ne reste
/// presque personne à vérifier.
Set<Person> _looped(FamilyTree t) {
  final left = t.persons.values.toSet();
  void peel(List<Person> Function(Person) up, List<Person> Function(Person) down) {
    final n = {for (final p in left) p: up(p).where(left.contains).length};
    final todo = [for (final e in n.entries) if (e.value == 0) e.key];
    while (todo.isNotEmpty) {
      final p = todo.removeLast();
      left.remove(p);
      for (final q in down(p)) {
        if (left.contains(q) && (n[q] = n[q]! - 1) == 0) todo.add(q);
      }
    }
  }

  peel((p) => p.parents, (p) => p.children);
  if (left.isNotEmpty) peel((p) => p.children, (p) => p.parents);
  return left.where(_isOwnAncestor).toSet();
}

bool _isOwnAncestor(Person p) {
  final seen = <Person>{};
  final queue = [...p.parents];
  while (queue.isNotEmpty) {
    final q = queue.removeLast();
    if (q == p) return true;
    if (seen.add(q)) queue.addAll(q.parents);
  }
  return false;
}
