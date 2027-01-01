/// Les rapports : une même suite de blocs, que chaque format met en page.
library;

import 'dart:math';

import '../i18n.dart';
import '../model/checks.dart';
import '../model/kinship.dart';
import '../model/layout.dart';
import '../model/bond.dart';
import '../model/tree.dart';
import '../model/witness.dart';
import 'masked.dart' show maskedTree;

sealed class Block {
  const Block();
}

class Heading extends Block {
  final int level;
  final String text;
  const Heading(this.level, this.text);
}

class Span {
  final String text;
  final bool bold, italic;
  const Span(this.text, {this.bold = false, this.italic = false});
}

class Para extends Block {
  final List<Span> spans;
  final int indent;
  final bool small;
  const Para(this.spans, {this.indent = 0, this.small = false});
  String get plain => spans.map((s) => s.text).join();
}

class Grid extends Block {
  final List<String> head;
  final List<List<String>> rows;
  final List<int> widths;
  const Grid(this.head, this.rows, this.widths);
}

class Picture extends Block {
  final String path, caption;

  /// Un acte à lire : il prend la largeur de la page.
  final bool large;
  const Picture(this.path, this.caption, {this.large = false});
}

class Report {
  final String title, subtitle;
  final List<Block> blocks;
  const Report(this.title, this.subtitle, this.blocks);
  bool get hasGrid => blocks.any((b) => b is Grid);
}

enum ReportKind {
  person, family, ahnentafel, ahnenTable, story, descent, directory, surnames, places, timeline, birthdays, sources, repeats, missing, checks
}

enum Scope { ancestors, descendants, both, everyone }

extension ReportInfo on ReportKind {
  String get label => switch (this) {
        ReportKind.person => tr('Fiche individuelle', 'Person sheet'),
        ReportKind.family => tr('Fiche familiale', 'Family sheet'),
        ReportKind.ahnentafel => tr('Ascendance numérotée (Sosa)', 'Numbered ancestors (Sosa, or Ahnentafel)'),
        ReportKind.ahnenTable => tr('Tableau d’ascendance', 'Ancestor table'),
        ReportKind.story => tr('Livre de famille', 'Family book'),
        ReportKind.descent => tr('Descendance (d’Aboville)', 'Descendants (d’Aboville)'),
        ReportKind.directory => tr('Répertoire des personnes', 'Directory of people'),
        ReportKind.surnames => tr('Noms de famille', 'Surnames'),
        ReportKind.places => tr('Lieux', 'Places'),
        ReportKind.timeline => tr('Chronologie', 'Chronology'),
        ReportKind.birthdays => tr('Calendrier des anniversaires', 'Birthday calendar'),
        ReportKind.sources => tr('Sources et citations', 'Sources and citations'),
        ReportKind.repeats => tr('Implexes', 'Pedigree collapse'),
        ReportKind.missing => tr('Recherches à mener', 'Research to do'),
        ReportKind.checks => tr('Anomalies', 'Anomalies'),
      };
  String get hint => switch (this) {
        ReportKind.person => tr('Tout ce que l’on sait d’une personne, avec ses proches.', 'Everything known about one person, with close family.'),
        ReportKind.family => tr('Chaque couple de la personne et ses enfants.', 'Each couple the person formed, and the children.'),
        ReportKind.ahnentafel => tr('Le père porte le double du numéro de son enfant, la mère le double plus un.', 'A father has twice his child’s number, a mother twice plus one.'),
        ReportKind.ahnenTable => tr('Les mêmes ancêtres en colonnes, à ouvrir dans un tableur.', 'The same ancestors in columns, for a spreadsheet.'),
        ReportKind.story => tr('Des phrases à lire, génération par génération, avec les photos.', 'Sentences to read, generation by generation, with photos.'),
        ReportKind.descent => tr('Enfants, petits-enfants et au-delà, avec leurs conjoints.', 'Children, grandchildren and beyond, with partners.'),
        ReportKind.directory => tr('Par ordre alphabétique.', 'In alphabetical order.'),
        ReportKind.surnames => tr('Nombre de porteurs, période et lieux de chaque nom.', 'How many people, when and where, for each name.'),
        ReportKind.places => tr('Chaque lieu et ce qui s’y est passé.', 'Each place and what happened there.'),
        ReportKind.timeline => tr('Les faits datés, dans l’ordre.', 'Dated facts in order.'),
        ReportKind.birthdays => tr('Naissances et mariages, mois par mois.', 'Births and marriages, month by month.'),
        ReportKind.sources => tr('Chaque source et les fiches qui la citent.', 'Each source and the records citing it.'),
        ReportKind.repeats => tr('Les ancêtres atteints par plusieurs branches.', 'Ancestors reached through several branches.'),
        ReportKind.missing => tr('Ce qu’il manque sur chaque fiche, du plus proche au plus lointain.', 'What is missing on each record, closest first.'),
        ReportKind.checks => tr('Dates et liens qui se contredisent.', 'Dates and links that contradict each other.'),
      };
  bool get usesGenerations => this != ReportKind.person && this != ReportKind.family;
  bool get usesScope => !{
        ReportKind.person, ReportKind.family, ReportKind.ahnentafel, ReportKind.ahnenTable, ReportKind.story, //
        ReportKind.descent, ReportKind.repeats
      }.contains(this);
}

class ReportOptions {
  int generations; // 0 : toutes
  Scope scope;
  bool notes, witnesses, sources, photos, hideLiving, symbols;
  ReportOptions({this.generations = 5, this.scope = Scope.ancestors, this.notes = true, this.witnesses = true, this.sources = true, this.photos = true, this.hideLiving = false, this.symbols = true});
  int get depth => generations == 0 ? 60 : generations;
}

class ReportBuilder {
  /// La personne de départ ; dans une copie sans les vivants s'il faut les taire.
  final Person center;
  final ReportOptions o;
  final String? Function(Person) portrait;
  final List<Block> _out = [];
  ReportBuilder(Person center, this.o, {String? Function(Person)? portrait})
      : center = o.hideLiving ? maskedTree(center.tree).persons[center.id]! : center,
        portrait = portrait ?? ((_) => null);
  FamilyTree get tree => center.tree;

  Report build(ReportKind kind) {
    _out.clear();
    switch (kind) {
      case ReportKind.person:
        _person(center);
      case ReportKind.family:
        _families();
      case ReportKind.ahnentafel:
        _ahnentafel();
      case ReportKind.ahnenTable:
        _ahnenTable();
      case ReportKind.story:
        _story();
      case ReportKind.descent:
        _descent(center, '1', 0, {});
      case ReportKind.directory:
        _directory();
      case ReportKind.surnames:
        _surnames();
      case ReportKind.places:
        _places();
      case ReportKind.timeline:
        _timeline();
      case ReportKind.birthdays:
        _birthdays();
      case ReportKind.sources:
        _sources();
      case ReportKind.repeats:
        _repeats();
      case ReportKind.missing:
        _missing();
      case ReportKind.checks:
        _checks();
    }
    if (_out.isEmpty) _p([Span(tr('Rien à signaler pour ce choix.', 'Nothing to report for this selection.'))]);
    if (o.symbols && kind != ReportKind.story && _out.any((b) => b is Para && RegExp(r'(^|\s)[°~x+]\s?\S').hasMatch(b.plain))) {
      _p([Span([for (final (s, w) in symbolLegend.take(9)) '$s $w'].join(',  '))], small: true);
    }
    final who = name(center);
    final gens = o.generations == 0 ? tr('toutes les générations', 'all generations') : count(o.generations, tr('génération', 'generation'), tr('générations', 'generations'));
    final sub = !kind.usesGenerations || (kind.usesScope && o.scope == Scope.everyone)
        ? (kind.usesGenerations ? tr('Toutes les personnes de l’arbre', 'Everyone in the tree') : '')
        : kind.usesScope
            ? switch (o.scope) {
                Scope.ancestors => tr('Ancêtres de $who, $gens', 'Ancestors of $who, $gens'),
                Scope.descendants => tr('Descendants de $who, $gens', 'Descendants of $who, $gens'),
                _ => tr('Ancêtres et descendants de $who, $gens', 'Ancestors and descendants of $who, $gens')
              }
            : '$who, $gens';
    return Report(kind == ReportKind.person || kind == ReportKind.family ? '${kind.label} : $who'.replaceFirst(isFrench ? '' : ' :', isFrench ? '' : ':') : kind.label, sub, [..._out]);
  }

  // ---------------------------------------------------------------- briques

  void _h(int l, String t) => _out.add(Heading(l, t));
  void _p(List<Span> s, {int indent = 0, bool small = false}) => _out.add(Para(s, indent: indent, small: small));

  String _sign(String s, String word) => o.symbols ? '$s $word' : word;

  bool hidden(Person p) => o.hideLiving && p.maybeLiving;
  String name(Person p) => hidden(p) ? tr('${p.surname} (en vie)', '${p.surname} (living)').trim() : p.name;
  String span(Person p) => hidden(p) ? '' : p.span;
  String named(Person p) => span(p).isEmpty ? name(p) : '${name(p)} (${span(p)})';

  List<Person> _scope() {
    final set = switch (o.scope) {
      Scope.ancestors => ancestorsWithin(center, o.depth),
      Scope.descendants => descendantsOf(center, o.depth),
      Scope.both => {...ancestorsWithin(center, o.depth), ...descendantsOf(center, o.depth)},
      Scope.everyone => tree.persons.values.toSet(),
    };
    return [for (final p in set) if (!hidden(p)) p];
  }

  String _fact(Event e) => [e.detail, e.date?.label, e.place].nonNulls.join(', ');

  /// « Témoins : Jean Morel (°1820), Paul Petit ». Les vivants sont tus si demandé.
  List<String> _present(Rec r, Event? e, {bool dates = true}) => !o.witnesses
      ? const []
      : [
          for (final (role, who) in byRole([for (final w in r.witnesses(e)) if (!o.hideLiving || !witnessMaybeLiving(tree, w, r, e)) w]))
            '$role${isFrench ? ' ' : ''}: ${who.map((w) => dates && w.person != null ? named(w.person!) : w.name).join(', ')}'
        ];

  void _presentLines(Rec r, Event? e, int indent) {
    for (final l in _present(r, e)) {
      _p([Span(l)], indent: indent, small: true);
    }
  }

  void _facts(Rec r, {int indent = 0}) {
    final born = r is Person ? r.birth?.date : null;
    for (final e in [...r.events]..sort((a, b) => lifeOrder(a, born).compareTo(lifeOrder(b, born)))) {
      final t = _fact(e);
      final sign = o.symbols ? e.symbol : null;
      _p([Span(sign == null ? '${e.label}${isFrench ? ' ' : ''}: ' : '$sign ', bold: true), Span(t.isEmpty ? tr('sans précision', 'no details') : t)], indent: indent);
      _presentLines(r, e, indent + 1);
      if (o.notes && e.note != null) _p([Span(e.note!, italic: true)], indent: indent + 1, small: true);
      if (o.sources) _cites(e.citations, indent + 1);
    }
  }

  static String _quality(Citation c) => c.quality == null ? '' : ' (${qualityLabel(c.quality!).toLowerCase()})';

  void _cites(List<Citation> c, int indent) {
    for (final x in c) {
      final src = tree.sources[x.sourceId];
      final s = [src?.title ?? x.inline, src?.where, x.page].nonNulls.join(', ');
      if (s.isNotEmpty) _p([Span('${tr('Source :', 'Source:')} $s${_quality(x)}')], indent: indent, small: true);
      if (o.notes && x.quote != null) _p([Span('« ${x.quote} »', italic: true)], indent: indent + 1, small: true);
    }
  }

  void _photo(Person p) {
    if (!o.photos || hidden(p)) return;
    final f = portrait(p);
    if (f != null) _out.add(Picture(f, named(p)));
  }

  // ---------------------------------------------------------------- rapports

  void _person(Person p) {
    if (hidden(p)) return;
    _photo(p);
    for (final n in p.otherNames) {
      _p([Span('${tr('Autre nom :', 'Other name:')} $n')]);
    }
    _facts(p);
    if (o.notes && p.note != null) {
      _h(2, tr('Notes', 'Notes'));
      _p([Span(p.note!)]);
    }
    if (o.sources && p.citations.isNotEmpty) {
      _h(2, tr('Sources de la fiche', 'Sources of this record'));
      _cites(p.citations, 0);
    }
    void group(String title, List<Person> l) {
      if (l.isEmpty) return;
      _h(2, title);
      for (final q in l) {
        _p([Span(named(q))]);
      }
    }

    if (p.parents.isNotEmpty) {
      _h(2, tr('Parents', 'Parents'));
      for (final q in p.parents) {
        _p([Span('${named(q)}${_tie(p, q)}')]);
      }
    }
    for (final f in p.families) {
      final q = f.other(p);
      _h(2, q == null ? tr('Enfants', 'Children') : tr('Avec ${named(q)}', 'With ${named(q)}'));
      _facts(f);
      for (final c in f.children) {
        _p([Span('${named(c)}${_kid(f, c, p)}')], indent: 1);
      }
    }
    group(tr('Frères et sœurs', 'Siblings'), p.siblings);
    if (!o.witnesses) return;
    if (_present(p, null).isNotEmpty) {
      _h(2, tr('Personnes liées', 'Associated people'));
      _presentLines(p, null, 0);
    }
    final seen = [
      for (final (r, e, w) in p.appearances)
        if (!switch (r) { Person q => hidden(q), Family f => f.partners.any(hidden), _ => false }) (r, e, w)
    ]..sort((a, b) => (a.$2?.date?.ordinal ?? 9999).compareTo(b.$2?.date?.ordinal ?? 9999));
    if (seen.isEmpty) return;
    _h(2, tr('Présent${p.isFemale ? 'e' : ''} dans les actes', 'Named in records'));
    for (final (r, e, w) in seen) {
      _p([Span('${w.label}${isFrench ? ' ' : ''}: ', bold: true), Span([recordTitle(r, e, name), e?.date?.label, e?.place].nonNulls.join(', '))]);
    }
  }

  /// « , père adoptif », rien pour un parent de sang sans autre parent déclaré.
  String _tie(Person child, Person parent) {
    if (hidden(child) || hidden(parent)) return '';
    final b = child.bondWith(parent);
    return b == Bond.birth && !child.parentFamilies.any((f) => f.explained(child)) ? '' : ', ${b.parent(parent)}';
  }

  String _kid(Family f, Person c, Person parent) {
    final w = hidden(c) || hidden(parent) ? '' : f.bond(c, parent).child(c);
    return w.isEmpty ? '' : ', $w';
  }

  void _families() {
    for (final f in center.families) {
      _h(1, f.partners.map(name).join(tr(' et ', ' and ')));
      for (final p in f.partners) {
        if (hidden(p)) continue;
        _h(2, name(p));
        _photo(p);
        _facts(p);
        if (p.parents.isNotEmpty) _p([Span('${tr('Parents :', 'Parents:')} ${p.parents.map((q) => '${named(q)}${_tie(p, q)}').join(', ')}')]);
      }
      if (f.partners.any(hidden)) continue;
      if (f.events.isNotEmpty) {
        _h(2, tr('Le couple', 'The couple'));
        _facts(f);
      }
      if (f.children.isEmpty) continue;
      _h(2, tr('Enfants', 'Children'));
      _out.add(Grid([tr('Nom', 'Name'), _sign('°', tr('Naissance', 'Birth')), tr('Lieu', 'Place'), _sign('+', tr('Décès', 'Death'))], [
        for (final c in [...f.children]..sort(byBirth))
          hidden(c) ? [name(c), '', '', ''] : [c.name, c.birthDate?.label ?? '', c.birthPlace ?? '', c.deathDate?.label ?? '']
      ], const [34, 26, 24, 22]));
    }
  }

  /// Numéros Sosa. Un ancêtre atteint deux fois n'est décrit qu'au premier.
  List<(BigInt, Person, BigInt?)> _sosa() {
    final first = <Person, BigInt>{center: BigInt.one};
    final out = <(BigInt, Person, BigInt?)>[(BigInt.one, center, null)];
    var level = [(BigInt.one, center)];
    for (var g = 0; g < o.depth && level.isNotEmpty; g++) {
      final next = <(BigInt, Person)>[];
      for (final (n, p) in level) {
        final f = p.father ?? (p.mother == null ? p.lineParents.firstOrNull : null);
        for (final (q, k) in [(f, n * BigInt.two), (p.mother, n * BigInt.two + BigInt.one)]) {
          if (q == null) continue;
          final seen = first[q];
          out.add((k, q, seen));
          if (seen == null) {
            first[q] = k;
            next.add((k, q));
          }
        }
      }
      level = next;
    }
    return out;
  }

  String _generation(int g) => g == 0
      ? tr('Point de départ', 'Starting point')
      : tr('Génération $g', 'Generation $g') +
          switch (g) { 1 => tr(', les parents', ', parents'), 2 => tr(', les grands-parents', ', grandparents'), 3 => tr(', les arrière-grands-parents', ', great-grandparents'), _ => '' };

  void _byGeneration(void Function(BigInt n, Person p, BigInt? same) each) {
    var g = -1;
    for (final (n, p, same) in _sosa()) {
      if (n.bitLength - 1 != g) _h(1, _generation(g = n.bitLength - 1));
      each(n, p, same);
    }
  }

  void _ahnentafel() => _byGeneration((n, p, same) {
        if (same != null) return _p([Span('$n  '), Span(name(p), bold: true), Span(tr(' : voir le n° $same', ': see no. $same'))]);
        _p([Span('$n  '), Span(name(p), bold: true)]);
        if (hidden(p)) return;
        final ties = [for (final q in p.lineParents) if (p.bondWith(q) != Bond.birth) '${name(q)}${_tie(p, q)}'].where((x) => x.contains(',')).join(' ; ');
        if (ties.isNotEmpty) _p([Span('${tr('Filiation :', 'Parentage:')} $ties')], indent: 1);
        _facts(p, indent: 1);
        if (n.isEven || n == BigInt.one) {
          for (final f in p.families) {
            final m = f.marriage, q = f.other(p);
            if (m == null || q == null) continue;
            final rank = p.families.length > 1 ? p.families.indexOf(f) + 1 : 1;
            _p([
              Span(o.symbols ? '${'x' * min(rank, 4)} ' : tr('Mariage avec ', 'Married '), bold: true),
              Span(name(q), bold: true),
              Span(_fact(m).isEmpty ? '' : ', ${_fact(m)}')
            ], indent: 1);
            if (!hidden(q)) _presentLines(f, m, 2);
          }
        }
        if (o.notes && p.note != null) _p([Span(p.note!, italic: true)], indent: 1, small: true);
        if (o.sources) _cites(p.citations, 1);
      });

  void _ahnenTable() => _out.add(Grid(
      ['Sosa', tr('Nom', 'Name'), _sign('°', tr('Naissance', 'Birth')), tr('Lieu', 'Place'), _sign('+', tr('Décès', 'Death')), tr('Lieu', 'Place'), tr('Profession', 'Occupation')],
      [
        for (final (n, p, same) in _sosa())
          same != null || hidden(p)
              ? ['$n', same != null ? tr('${name(p)}, voir $same', '${name(p)}, see $same') : name(p), '', '', '', '', '']
              : ['$n', p.name, p.birthDate?.label ?? '', p.birthPlace ?? '', p.deathDate?.label ?? '', p.death?.place ?? '', p.occupations.join(', ')]
      ],
      const [10, 28, 20, 20, 20, 20, 18]));

  static String _on(Event e) {
    final d = e.date;
    if (d == null) return '';
    if (!isFrench) return d.exact ? ' on ${d.label}' : (d.qualifier.isEmpty ? ' in ${d.label}' : ' ${d.label}');
    if (d.exact) return ' le ${d.label}';
    return d.qualifier.isEmpty && d.first != null ? ' en ${d.label}' : ' ${d.label}';
  }

  static String _in(String? place) => place == null ? '' : tr(' à ${shortPlace(place)}', ' in ${shortPlace(place)}');

  void _story() => _byGeneration((n, p, same) {
        if (same != null || hidden(p)) return;
        final il = p.isFemale ? tr('Elle', 'She') : p.isMale ? tr('Il', 'He') : p.firstName;
        final s = <String>[];
        final b = p.birth ?? p.baptism;
        if (b != null && (b.date != null || b.place != null)) {
          s.add(b.tag == 'BIRT'
              ? tr(' naît${_on(b)}${_in(b.place)}.', ' was born${_on(b)}${_in(b.place)}.')
              : tr(' reçoit le baptême${_on(b)}${_in(b.place)}.', ' was baptised${_on(b)}${_in(b.place)}.'));
        } else {
          s.add(tr(' figure dans l’arbre sans date de naissance connue.', ' has no known birth date.'));
        }
        void present(Rec r, Event? e) {
          if (e != null) s.addAll(_present(r, e, dates: false).map((l) => ' $l.'));
        }

        present(p, p.baptism);
        if (p.parents.isNotEmpty) {
          final l = [for (final q in p.parents) '${name(q)}${_tie(p, q).replaceFirst(', ', ' (')}${_tie(p, q).isEmpty ? '' : ')'}'];
          s.add(tr(' Ses parents sont ${l.join(' et ')}.', ' The parents were ${l.join(' and ')}.'));
        }
        final jobs = p.occupations.toSet().toList();
        if (jobs.isNotEmpty) s.add(tr(' On lui connaît ${jobs.length == 1 ? 'un métier' : 'plusieurs métiers'} : ${jobs.join(', ').toLowerCase()}.', ' Known occupation: ${jobs.join(', ').toLowerCase()}.'));
        for (final f in p.families) {
          final q = f.other(p), m = f.marriage;
          if (q != null) {
            s.add(m != null
                ? tr(' $il épouse ${name(q)}${_on(m)}${_in(m.place)}.', ' $il married ${name(q)}${_on(m)}${_in(m.place)}.')
                : tr(' $il forme un couple avec ${name(q)}.', ' $il had a family with ${name(q)}.'));
            if (!hidden(q)) present(f, m);
          }
          final k = f.children.length;
          if (k > 0) s.add(tr(' ${k == 1 ? 'Un enfant est connu' : '${const ['', '', 'Deux', 'Trois', 'Quatre', 'Cinq', 'Six', 'Sept', 'Huit', 'Neuf', 'Dix'].elementAtOrNull(k) ?? k} enfants sont connus'} : ${f.children.map((c) => hidden(c) ? name(c) : c.firstName).join(', ')}.', ' ${k == 1 ? 'One known child' : '$k known children'}: ${f.children.map((c) => hidden(c) ? name(c) : c.firstName).join(', ')}.'));
        }
        final d = p.death;
        if (d != null) {
          final y = p.birthDate?.year, z = d.date?.year;
          final age = p.birthDate?.exact == true && d.date?.exact == true ? (d.date!.ordinal! - p.birthDate!.ordinal!).floor() : null;
          final about = age ?? (y != null && z != null ? z - y : null);
          s.add(tr(' $il meurt${_on(d)}${_in(d.place)}${about == null ? '' : age != null ? ', à $about ans' : ', vers $about ans'}.',
              ' $il died${_on(d)}${_in(d.place)}${about == null ? '' : age != null ? ', aged $about' : ', aged about $about'}.'));
        }
        _photo(p);
        _p([Span('${p.name} ', bold: true), Span('($n)'), Span(s.join())]);
        if (o.notes && p.note != null) _p([Span(p.note!, italic: true)], indent: 1);
        if (o.sources) {
          final all = {for (final c in [...p.citations, ...p.events.expand((e) => e.citations)]) [tree.sources[c.sourceId]?.title ?? c.inline, c.page].nonNulls.join(', ')}..remove('');
          if (all.isNotEmpty) _p([Span(tr('Sources : ${all.join(' ; ')}', 'Sources: ${all.join('; ')}'))], indent: 1, small: true);
        }
      });

  void _descent(Person p, String n, int g, Set<Person> seen, [String tie = '']) {
    final again = !seen.add(p);
    _p([Span('$n  '), Span(name(p), bold: true), if (span(p).isNotEmpty) Span('  ${span(p)}'), Span(tie), if (again) Span(tr(', déjà cité', ', already listed'))], indent: min(g, 8));
    if (again) return;
    if (!hidden(p)) {
      final b = [
        if (p.birthPlace != null) o.symbols ? '° ${p.birthPlace}' : tr('Naissance à ${p.birthPlace}', 'Born in ${p.birthPlace}'),
        if (p.death?.place != null) o.symbols ? '+ ${p.death!.place}' : tr('décès à ${p.death!.place}', 'died in ${p.death!.place}'),
        ...p.occupations
      ].join(', ');
      if (b.isNotEmpty) _p([Span(b)], indent: min(g, 8) + 1, small: true);
    }
    var i = 0;
    for (final f in p.families) {
      final q = f.other(p);
      if (q != null) {
        final m = f.marriage == null || hidden(p) || hidden(q) ? '' : _fact(f.marriage!);
        _p([Span(tr('Avec ', 'With ')), Span(named(q), italic: true), if (m.isNotEmpty) Span(o.symbols ? ', x $m' : tr(', mariage : $m', ', married: $m'))], indent: min(g, 8) + 1);
      }
      for (final c in [...f.children]..sort(byBirth)) {
        i++;
        if (g < o.depth) _descent(c, '$n.$i', g + 1, seen, _kid(f, c, p));
      }
    }
  }

  void _directory() {
    final l = _scope()..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    _out.add(Grid([tr('Nom', 'Surname'), tr('Prénoms', 'Given names'), _sign('°', tr('Naissance', 'Birth')), tr('Lieu', 'Place'), _sign('+', tr('Décès', 'Death')), tr('Profession', 'Occupation')], [
      for (final p in l) [p.surname, p.given, p.birthDate?.label ?? '', p.birthPlace ?? '', p.deathDate?.label ?? '', p.occupations.join(', ')]
    ], const [20, 24, 20, 22, 20, 20]));
  }

  void _surnames() {
    final rows = tally(_scope(), (p) => [p.surname], top: 1 << 30);
    if (rows.isEmpty) return;
    _out.add(Grid([tr('Nom', 'Surname'), tr('Personnes', 'People'), tr('Période', 'Period'), tr('Lieux principaux', 'Main places')], [
      for (final (n, l) in rows)
        () {
          final y = [for (final p in l) ...[p.birthYear, p.deathYear]].nonNulls.toList();
          final pl = tally(l, (p) => [p.birthPlace, p.death?.place].nonNulls.map(shortPlace), top: 3);
          return [n, '${l.length}', y.isEmpty ? '' : '${y.reduce(min)} – ${y.reduce(max)}', pl.map((x) => x.$1).join(', ')];
        }()
    ], const [26, 14, 20, 40]));
  }

  List<(Event, List<Person>)> _events() {
    final who = _scope().toSet();
    final fams = {for (final p in who) ...p.families};
    return [
      for (final p in who) for (final e in p.events) (e, [p]),
      for (final f in fams)
        if (f.partners.every((p) => !hidden(p))) for (final e in f.events) (e, f.partners)
    ];
  }

  void _places() {
    final m = <String, List<(Event, List<Person>)>>{};
    for (final x in _events()) {
      if (x.$1.place != null) (m[x.$1.place!] ??= []).add(x);
    }
    final keys = m.keys.toList()..sort((a, b) => fold(a).compareTo(fold(b)));
    for (final k in keys) {
      _h(2, k);
      for (final (e, who) in m[k]!..sort((a, b) => lifeOrder(a.$1).compareTo(lifeOrder(b.$1)))) {
        _p([Span([e.label, if (e.date != null) e.date!.label, who.map((p) => p.name).join(tr(' et ', ' and '))].join(', '))], indent: 1);
      }
    }
  }

  void _timeline() {
    final l = _events().where((x) => x.$1.date?.ordinal != null).toList()..sort((a, b) => a.$1.date!.ordinal!.compareTo(b.$1.date!.ordinal!));
    if (l.isEmpty) return;
    _out.add(Grid([tr('Date', 'Date'), tr('Fait', 'Fact'), tr('Personnes', 'People'), tr('Lieu', 'Place')], [
      for (final (e, who) in l) [e.date!.label, [e.label, e.detail].nonNulls.join(', '), who.map((p) => p.name).join(tr(' et ', ' and ')), e.place ?? '']
    ], const [24, 20, 34, 24]));
  }

  void _birthdays() {
    final names = isFrench
        ? ['Janvier', 'Février', 'Mars', 'Avril', 'Mai', 'Juin', 'Juillet', 'Août', 'Septembre', 'Octobre', 'Novembre', 'Décembre']
        : ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    final l = [
      for (final x in _events())
        if ((x.$1.tag == 'BIRT' || x.$1.tag == 'MARR') && x.$1.date?.exact == true) (x.$1.date!.first!.gregorian, x)
    ]..sort((a, b) => a.$1.day.compareTo(b.$1.day));
    for (var m = 1; m <= 12; m++) {
      final day = l.where((x) => x.$1.month == m).toList();
      if (day.isEmpty) continue;
      _h(2, names[m - 1]);
      for (final (d, (e, who)) in day) {
        _p([Span('${d.day}  ', bold: true), Span('${who.map((p) => p.name).join(tr(' et ', ' and '))}, ${e.label.toLowerCase()} ${tr('en', 'in')} ${d.year}')], indent: 1);
      }
    }
  }

  void _sources() {
    final who = _scope().toSet();
    bool keeps(Rec r) => r is Person ? who.contains(r) : (r as Family).partners.any(who.contains) && !r.partners.any(hidden);
    for (final s in tree.sources.values.toList()..sort((a, b) => fold(a.title).compareTo(fold(b.title)))) {
      final uses = s.uses.where((u) => keeps(u.$1)).toList();
      if (uses.isEmpty) continue;
      _h(2, s.title);
      final about = [s.author, s.publication, s.where].nonNulls.join(', ');
      if (about.isNotEmpty) _p([Span(about, italic: true)]);
      if (o.notes && s.text != null) _p([Span(s.text!)]);
      for (final (r, c, e) in uses) {
        final n = r is Person ? r.name : (r as Family).partners.map((p) => p.name).join(tr(' et ', ' and '));
        _p([Span('${[n, e?.label.toLowerCase(), c.page].nonNulls.join(', ')}${_quality(c)}')], indent: 1);
        if (o.notes && c.quote != null) _p([Span('« ${c.quote} »', italic: true)], indent: 2, small: true);
      }
    }
  }

  void _repeats() {
    final m = <Person, List<BigInt>>{};
    for (final (n, p, _) in _sosa()) {
      (m[p] ??= []).add(n);
    }
    final rows = [for (final e in m.entries) if (e.value.length > 1 && !hidden(e.key)) e]..sort((a, b) => b.value.length.compareTo(a.value.length));
    if (rows.isEmpty) return;
    _out.add(Grid([tr('Ancêtre', 'Ancestor'), tr('Dates', 'Dates'), tr('Numéros Sosa', 'Sosa numbers')], [
      for (final e in rows) [e.key.name, e.key.span, e.value.join(', ')]
    ], const [36, 20, 40]));
  }

  void _missing() {
    final near = ancestors(center);
    final l = _scope()..sort((a, b) => (near[a] ?? 99).compareTo(near[b] ?? 99));
    final rows = [
      for (final p in l)
        if (gaps(p).isNotEmpty) [p.name, p.span, near[p] == null ? '' : '${near[p]}', gaps(p).join(', ')]
    ];
    if (rows.isNotEmpty) _out.add(Grid([tr('Personne', 'Person'), tr('Dates', 'Dates'), tr('Génération', 'Generation'), tr('À trouver', 'To find')], rows, const [32, 18, 14, 44]));
  }

  void _checks() {
    final who = _scope().toSet();
    final rows = [
      for (final i in checkTree(tree))
        if (i.persons.any(who.contains)) [i.rule.label, i.detail, i.persons.where((p) => !hidden(p)).map(named).join(' / ')]
    ];
    if (rows.isNotEmpty) _out.add(Grid([tr('Anomalie', 'Anomaly'), tr('Constat', 'Finding'), tr('Personnes', 'People')], rows, const [30, 26, 56]));
  }
}
