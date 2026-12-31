/// Poser un lien de parenté proposé, sans rien affirmer de plus que lui.
///
/// La saisie à la main complète volontiers une famille : un nouveau conjoint y
/// devient le parent des enfants déjà là. Une proposition, elle, ne touche que
/// les deux personnes qu'elle nomme.
library;

import '../i18n.dart';
import '../model/bond.dart';
import '../model/tree.dart';

enum Tie { parent, child, partner, sibling }

/// « père de », pour une personne de sexe [sex] liée à une autre.
String tieLabel(Tie tie, String sex, Bond bond) {
  String w(String m, String f, String n) => sex == 'M' ? m : sex == 'F' ? f : n;
  return switch (tie) {
    Tie.parent => switch (bond) {
        Bond.birth => tr(w('Père de', 'Mère de', 'Parent de'), w('Father of', 'Mother of', 'Parent of')),
        Bond.adopted => tr(w('Père adoptif de', 'Mère adoptive de', 'Parent adoptif de'), w('Adoptive father of', 'Adoptive mother of', 'Adoptive parent of')),
        Bond.foster => tr(w('Père d’accueil de', 'Mère d’accueil de', 'Parent d’accueil de'), w('Foster father of', 'Foster mother of', 'Foster parent of')),
        Bond.step => tr(w('Beau-père de', 'Belle-mère de', 'Beau-parent de'), w('Stepfather of', 'Stepmother of', 'Stepparent of')),
      },
    Tie.child => switch (bond) {
        Bond.birth => tr(w('Fils de', 'Fille de', 'Enfant de'), w('Son of', 'Daughter of', 'Child of')),
        Bond.adopted => tr(w('Fils adoptif de', 'Fille adoptive de', 'Enfant adoptif de'), w('Adopted son of', 'Adopted daughter of', 'Adopted child of')),
        Bond.foster => tr('Enfant accueilli par', 'Foster child of'),
        Bond.step => tr('Enfant du conjoint :', 'Stepchild of'),
      },
    Tie.partner => tr(w('Conjoint de', 'Conjointe de', 'Conjoint de'), 'Partner of'),
    Tie.sibling => tr(w('Frère de', 'Sœur de', 'Frère ou sœur de'), w('Brother of', 'Sister of', 'Sibling of')),
  };
}

bool _descends(Person who, Person from) {
  final seen = <Person>{}, todo = [who];
  while (todo.isNotEmpty) {
    final p = todo.removeLast();
    if (p == from) return true;
    if (seen.add(p)) todo.addAll(p.parents);
  }
  return false;
}

Family? _couple(Person? a, Person? b) => a == null || b == null ? null : a.families.where((f) => f.other(a) == b).firstOrNull;

/// Pourquoi ce lien est impossible, sinon null. [a] ou [other] est nul quand la
/// personne n'existe pas encore.
String? tieProblem(Tie tie, Person? a, Person b, {Person? other, Bond bond = Bond.birth}) {
  if (a == b || other != null && (other == a || other == b)) return tr('Une personne ne peut pas être liée à elle-même.', 'A person cannot be linked to themselves.');
  final already = tr('Ce lien existe déjà dans l’arbre.', 'This link is already in the tree.');
  switch (tie) {
    case Tie.partner:
      return _couple(a, b) != null ? already : null;
    case Tie.sibling:
      if (a == null) return null;
      if (a.siblings.contains(b)) return already;
      return a.parentFamilies.isNotEmpty && b.parentFamilies.isNotEmpty
          ? tr('Ces deux personnes ont déjà chacune leurs parents : c’est à eux qu’il faut les lier.', 'Both already have parents: link them to those parents instead.')
          : null;
    case Tie.parent || Tie.child:
      final child = tie == Tie.parent ? b : a, parent = tie == Tie.parent ? a : b;
      if (child == null) return null;
      if (parent != null && child.parents.contains(parent) && (other == null || child.parents.contains(other))) return already;
      if ([parent, other].nonNulls.any((p) => _descends(p, child))) return tr('Ce lien ferait d’une personne son propre ancêtre.', 'This link would make someone their own ancestor.');
      if (bond != Bond.birth) return null;
      // Une personne pas encore créée compte aussi.
      final known = {for (final p in child.parents) if (child.bondWith(p) == Bond.birth) p};
      final more = (parent == null || !known.contains(parent) ? 1 : 0) + (other != null && !known.contains(other) ? 1 : 0);
      return known.length + more > 2 ? tr('Cette personne a déjà ses deux parents.', 'This person already has two parents.') : null;
  }
}

/// Lie [a] à [b] et rend la famille concernée. L'une des deux peut venir d'être créée.
String tieTogether(TreeEdit e, Tie tie, String a, String b, {String? other, Bond bond = Bond.birth}) {
  final t = e.before, pa = t.persons[a], pb = t.persons[b];
  switch (tie) {
    case Tie.partner:
      // Une famille sans enfant et sans second conjoint n'attendait que lui.
      final open = [...?pb?.families, ...?pa?.families].where((f) => f.partners.length == 1 && f.children.isEmpty).firstOrNull;
      if (open == null) return e.family(partners: [b, a]);
      e.addPartnerTo(open.id, open.partners.single.id == a ? b : a);
      return open.id;
    case Tie.sibling:
      final of = pb?.parentFamilies.firstOrNull ?? pa?.parentFamilies.firstOrNull;
      if (of == null) return e.family(children: [b, a]);
      e.addChildTo(of.id, of.children.contains(pb) ? a : b);
      return of.id;
    case Tie.parent:
      return _raise(e, a, b, other, bond);
    case Tie.child:
      return _raise(e, b, a, other, bond);
  }
}

String _raise(TreeEdit e, String parentId, String childId, String? otherId, Bond bond) {
  final t = e.before, parent = t.persons[parentId], child = t.persons[childId];
  // La famille où l'enfant n'a encore qu'un parent, connu ou à compléter.
  final half = bond != Bond.birth ? null : child?.parentFamilies.where((f) => f.partners.length < 2 && f.partners.every((p) => f.bond(child, p) == Bond.birth && (otherId == null || p.id == otherId || p.id == parentId))).firstOrNull;
  final kept = half?.partners.where((p) => p.id != parentId).firstOrNull;
  final second = otherId ?? kept?.id, two = second == null ? null : t.persons[second];
  final pair = _couple(parent, two);
  String into;
  if (pair != null) {
    into = pair.id;
  } else if (half != null && half.children.length == 1) {
    into = half.id;
    for (final id in [parentId, second].nonNulls) {
      if (!half.partners.any((p) => p.id == id)) e.addPartnerTo(into, id);
    }
  } else if (second != null) {
    into = e.family(partners: [parentId, second]);
  } else {
    // Second parent inconnu : la famille d'un seul parent, s'il en a déjà une.
    into = parent?.families.where((f) => f.partners.length == 1 && bond == Bond.birth).firstOrNull?.id ?? e.family(partners: [parentId]);
  }
  if (half != null && half.id != into) e.unlink(half.id, childId);
  e.addChildTo(into, childId);
  if (bond != Bond.birth) {
    writeBonds(e, into, childId, {parentId: bond, if (second != null) second: child != null && two != null && child.parents.contains(two) ? child.bondWith(two) : bond});
  }
  return into;
}
