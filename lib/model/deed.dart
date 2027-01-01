/// Un acte saisi d'un seul tenant, dans l'ordre du registre.
///
/// L'acte nomme des gens ; il faut ensuite retrouver leurs fiches, créer les
/// autres et poser les liens. [Deed.apply] sert aussi à l'aperçu : ce qui est
/// annoncé est exactement ce qui sera fait.
library;

import '../assistant/relation.dart';
import '../gedcom/date.dart';
import '../gedcom/node.dart';
import '../i18n.dart';
import 'bond.dart';
import 'search.dart' show phonetic;
import 'tree.dart';
import 'witness.dart';

enum DeedKind { birth, baptism, marriage, death, burial }

enum Who { main, father, mother, spouse, spouseFather, spouseMother }

extension DeedKindInfo on DeedKind {
  String get tag => switch (this) { DeedKind.birth => 'BIRT', DeedKind.baptism => 'BAPM', DeedKind.marriage => 'MARR', DeedKind.death => 'DEAT', DeedKind.burial => 'BURI' };
  String get label => eventLabel(tag);
  bool get early => this == DeedKind.birth || this == DeedKind.baptism;
  bool get late => this == DeedKind.death || this == DeedKind.burial;
  List<Who> get people => switch (this) {
        DeedKind.birth || DeedKind.baptism => const [Who.main, Who.father, Who.mother],
        DeedKind.marriage => Who.values,
        DeedKind.death || DeedKind.burial => const [Who.main, Who.spouse, Who.father, Who.mother],
      };
  List<Role> get roles => switch (this) {
        DeedKind.birth => const [Role.informant, Role.witness],
        DeedKind.baptism => const [Role.godfather, Role.godmother],
        DeedKind.death => const [Role.informant, Role.witness],
        _ => const [Role.witness],
      };
}

/// Une personne telle que l'acte la décrit.
class Party {
  String given = '', surname = '', sex = '';

  /// Une date, ou un âge au jour de l'acte.
  String born = '';
  String birthPlace = '', job = '', home = '';

  /// Dite « feu » : morte avant l'acte.
  bool dead = false;

  /// La fiche choisie, ou la décision d'en créer une.
  String? personId;
  bool fresh = false;

  bool get isEmpty => personId == null && given.trim().isEmpty && surname.trim().isEmpty;
  void forget() {
    personId = null;
    fresh = false;
  }
}

class Present {
  Role role;
  String name, other;
  String? personId;
  Present(this.role, this.name, {this.other = '', this.personId});
}

/// Ce que l'on sait de la fiche d'une personne de l'acte.
class Found {
  /// Une seule fiche convient, et l'acte le confirme.
  final Person? person;

  /// Des fiches ressemblantes : à vous de dire.
  final List<Person> maybe;
  const Found(this.person, [this.maybe = const []]);
}

enum Effect { create, source, complete, link, warn }

/// Années d'un âge écrit « 35 », « 35 ans » ou « 8 mois », sinon null.
double? readAge(String s) {
  final m = RegExp(r'^(?:age[e]? de )?(\d{1,3})(?: et demi)? ?(ans?|a|years?|y|mois|months?|semaines?|weeks?|jours?|j|days?)?$').firstMatch(fold(s).trim());
  if (m == null) return null;
  final n = int.parse(m[1]!), u = m[2] ?? 'ans';
  final v = u.startsWith('mo') ? n / 12 : u.startsWith('se') || u.startsWith('w') ? n / 52 : u.startsWith('j') || u.startsWith('d') ? n / 365 : n.toDouble();
  return v > 120 ? null : v;
}

String _dateValue(String s) => GedDate.fromInput(s)?.gedcom ?? '(${s.trim().replaceAll(RegExp(r'^\(|\)$'), '')})';

/// Les noms de l'arbre, prêts à comparer.
class DeedIndex {
  final FamilyTree tree;
  final List<(Person, String, String, Set<String>)> _all = [];
  static final Map<String, String> _sounds = {};
  static String sound(String s) => _sounds.putIfAbsent(s, () => phonetic(s));
  static Set<String> words(String s) => fold(s).split(RegExp(r"[\s\-,']+")).where((w) => w.length > 1).toSet();

  DeedIndex(this.tree) {
    for (final p in tree.persons.values) {
      final last = fold(p.surname);
      _all.add((p, last, sound(last), words(p.given)));
    }
  }
}

class Deed {
  DeedKind kind;
  String date = '', place = '';
  final Map<Who, Party> people = {for (final w in Who.values) w: Party()};
  List<Present> present = [];
  String title = '', page = '', repository = '', callNumber = '', transcript = '';
  int? quality = 3;

  /// La fiche de la personne principale, une fois l'acte enregistré.
  String? mainId;

  /// Les fiches de tous ceux que l'acte nomme, une fois enregistré.
  Map<Who, String> saved = const {};
  Deed(this.kind);

  Party operator [](Who w) => people[w]!;
  GedDate? get day => GedDate.fromInput(date);

  String sexOf(Who w) => switch (w) {
        Who.father || Who.spouseFather => 'M',
        Who.mother || Who.spouseMother => 'F',
        Who.main => this[w].sex.nonEmpty ?? (kind == DeedKind.marriage ? 'M' : 'U'),
        Who.spouse => this[w].sex.nonEmpty ?? switch (sexOf(Who.main)) { 'M' => 'F', 'F' => 'M', _ => 'U' },
      };

  /// Un père et son enfant partagent leur nom quand l'acte ne l'écrit qu'une fois.
  String surnameOf(Who w) {
    final own = this[w].surname.trim();
    if (own.isNotEmpty || this[w].given.trim().isEmpty) return own;
    return switch (w) { Who.father => this[Who.main].surname.trim(), Who.main => this[Who.father].surname.trim(), Who.spouseFather => this[Who.spouse].surname.trim(), Who.spouse => this[Who.spouseFather].surname.trim(), _ => '' };
  }

  String nameOf(Who w) => '${this[w].given.trim()} ${surnameOf(w)}'.trim();

  String roleOf(Who w) {
    final f = sexOf(w) == 'F', m = sexOf(w) == 'M';
    return switch (w) {
      Who.main => switch (kind) {
          DeedKind.birth || DeedKind.baptism => tr('Enfant', 'Child'),
          DeedKind.marriage => f ? tr('Épouse', 'Bride') : tr('Époux', 'Groom'),
          _ => f ? tr('Défunte', 'Deceased') : tr('Défunt', 'Deceased'),
        },
      Who.father => tr('Père', 'Father'),
      Who.mother => tr('Mère', 'Mother'),
      Who.spouse => kind == DeedKind.marriage ? (m ? tr('Époux', 'Groom') : tr('Épouse', 'Bride')) : tr('Conjoint', 'Partner'),
      Who.spouseFather => tr('Son père', 'Their father'),
      Who.spouseMother => tr('Sa mère', 'Their mother'),
    };
  }

  // ------------------------------------------------------------ retrouver les fiches

  static const _family = {
    Who.main: [(Who.father, 'p'), (Who.mother, 'p'), (Who.spouse, 'c')],
    Who.father: [(Who.main, 'e'), (Who.mother, 'c')],
    Who.mother: [(Who.main, 'e'), (Who.father, 'c')],
    Who.spouse: [(Who.main, 'c'), (Who.spouseFather, 'p'), (Who.spouseMother, 'p')],
    Who.spouseFather: [(Who.spouse, 'e'), (Who.spouseMother, 'c')],
    Who.spouseMother: [(Who.spouse, 'e'), (Who.spouseFather, 'c')],
  };

  bool _named(Who w, String last, String sound, Set<String> given, {bool alone = false}) {
    final g = DeedIndex.words(this[w].given), s = fold(surnameOf(w));
    if (g.isEmpty || !g.any(given.contains)) return false;
    if (s.isEmpty || last.isEmpty) return alone;
    return s == last || (sound.isNotEmpty && DeedIndex.sound(s) == sound);
  }

  bool _namedAs(Who w, Person p) => _named(w, fold(p.surname), DeedIndex.sound(fold(p.surname)), DeedIndex.words(p.given), alone: true);

  int? _bornYear(Who w) {
    final d = day?.ordinal, a = readAge(this[w].born);
    if (w == Who.main && kind == DeedKind.birth) return day?.year;
    if (a != null) return d == null ? null : (d - a).floor();
    return GedDate.fromInput(this[w].born)?.year ?? (w == Who.main && kind == DeedKind.baptism ? day?.year : null);
  }

  bool _possible(Who w, Person p) {
    final sex = sexOf(w);
    if (sex != 'U' && (p.isMale || p.isFemale) && p.sex != sex) return false;
    final y = day?.year, born = p.birthYear, died = p.deathYear, told = _bornYear(w);
    if (told != null && born != null && (told - born).abs() > (readAge(this[w].born) != null ? 5 : 2)) return false;
    if (y == null) return true;
    final parent = w != Who.main && w != Who.spouse;
    if (born != null) {
      final age = y - born;
      final (low, high) = parent ? (kind.early ? (12, 80) : (kind.late ? (12, 200) : (25, 160))) : kind == DeedKind.marriage ? (11, 100) : kind.late ? (0, 115) : (-1, 2);
      if (age < low || age > high) return false;
    }
    if (died != null) {
      if (w == Who.main && kind.late && (died - y).abs() > 1) return false;
      if (kind.early && died < y - 1) return false;
      if (kind == DeedKind.marriage && !parent && died < y) return false;
      if (parent && this[w].dead && died > y) return false;
    }
    return true;
  }

  Found find(DeedIndex index, Who w) {
    if (this[w].isEmpty) return const Found(null);
    final id = this[w].personId;
    if (id != null) return Found(index.tree.persons[id]);
    if (this[w].fresh) return const Found(null);
    final taken = {for (final o in kind.people) if (o != w) this[o].personId}.nonNulls.toSet();
    final near = _family[w]!.where((r) => kind.people.contains(r.$1) && !this[r.$1].isEmpty).toList();
    final sure = <Person>[], maybe = <Person>[];
    var best = 0;
    for (final (p, last, sound, given) in index._all) {
      if (!_named(w, last, sound, given, alone: near.isNotEmpty) || taken.contains(p.id) || !_possible(w, p)) continue;
      var proof = 0, against = false;
      for (final (o, rel) in near) {
        final kin = rel == 'p' ? p.parents : rel == 'c' ? p.partners : p.children;
        final chosen = this[o].personId;
        if (kin.any((k) => chosen != null ? k.id == chosen : _namedAs(o, k))) {
          proof++;
        } else if (rel == 'p') {
          final known = p.parents.where((k) => k.sex == sexOf(o) && p.bondWith(k) == Bond.birth).firstOrNull;
          // Une mère sans nom de famille connu ne contredit rien.
          if (known != null && known.surname.isNotEmpty && surnameOf(o).isNotEmpty) against = true;
        }
      }
      if (against) continue;
      final whole = last.isNotEmpty && surnameOf(w).isNotEmpty;
      if (proof == 0 && !whole) continue;
      if (proof > best) {
        best = proof;
        maybe.addAll(sure);
        sure.clear();
      }
      if (proof > 0 && proof == best) {
        sure.add(p);
      } else {
        maybe.add(p);
      }
    }
    if (sure.length == 1) return Found(sure.single);
    final all = [...sure, ...maybe];
    if (all.length == 1) {
      // Même nom complet et même naissance : cela suffit.
      final p = all.single, told = _bornYear(w);
      if (told != null && p.birthYear != null && fold(p.surname) == fold(surnameOf(w)) && fold(p.given) == fold(this[w].given.trim())) return Found(p);
    }
    return Found(null, all);
  }

  /// Pourquoi l'acte ne peut pas encore s'enregistrer.
  List<String> problems(DeedIndex index) {
    final out = <String>[], who = {for (final w in kind.people) w: find(index, w)};
    if (this[Who.main].isEmpty) out.add(tr('Indiquez de qui parle l’acte.', 'Say whom the record is about.'));
    if (kind == DeedKind.marriage && this[Who.spouse].isEmpty) out.add(tr('Indiquez les deux époux.', 'Name both spouses.'));
    for (final w in kind.people) {
      if (this[w].personId != null && who[w]!.person == null) out.add(tr('${nameOf(w)} n’a plus de fiche dans l’arbre. Choisissez-en une autre.', '${nameOf(w)} no longer has a record in the tree. Choose another one.'));
      if (who[w]!.maybe.isNotEmpty) out.add(tr('Déjà dans l’arbre ? Choisissez une fiche pour ${nameOf(w)}.', 'Already in the tree? Choose a record for ${nameOf(w)}.'));
    }
    final used = <Person>{};
    for (final f in who.values) {
      if (f.person != null && !used.add(f.person!)) out.add(tr('${f.person!.name} figure deux fois dans l’acte.', '${f.person!.name} appears twice in this record.'));
    }
    for (final (c, f, m) in houses) {
      final child = who[c]!.person;
      if (child == null) continue;
      for (final w in [f, m]) {
        if (this[w].isEmpty || who[w]!.maybe.isNotEmpty) continue;
        final p = who[w]!.person;
        if (p != null && child.parents.contains(p)) continue;
        final other = child.parents.where((k) => k.sex == sexOf(w) && child.bondWith(k) == Bond.birth).firstOrNull;
        if (other != null) {
          out.add(tr('Dans l’arbre, ${child.name} a déjà ${other.name} pour ${sexOf(w) == 'M' ? 'père' : 'mère'}.', 'In the tree, ${child.name} already has ${other.name} as ${sexOf(w) == 'M' ? 'father' : 'mother'}.'));
        } else {
          final stop = tieProblem(Tie.parent, p, child);
          if (stop != null) out.add('${child.name}${tr(' : ', ': ')}$stop');
        }
      }
    }
    return out;
  }

  Iterable<(Who, Who, Who)> get houses => [
        (Who.main, Who.father, Who.mother),
        if (kind == DeedKind.marriage) (Who.spouse, Who.spouseFather, Who.spouseMother),
      ];

  // -------------------------------------------------------------------- enregistrer

  bool get sourced => [title, page, transcript].any((s) => s.trim().isNotEmpty);

  /// Ce qui va changer, sans rien changer.
  List<(Effect, String)> preview(DeedIndex index, {int images = 0}) {
    final out = <(Effect, String)>[];
    index.tree.rehearse((e) => out.addAll(apply(e, index, images: images == 0 ? null : (_) => [for (var i = 0; i < images; i++) '@VOID@'])));
    return out;
  }

  /// [images] crée les fiches des images et rend leurs liens.
  List<(Effect, String)> apply(TreeEdit e, DeedIndex index, {List<String> Function(TreeEdit e)? images}) {
    final log = <(Effect, String)>[], t = index.tree, v7 = isVersion7(t.roots);
    final found = {for (final w in kind.people) if (!this[w].isEmpty) w: find(index, w).person};
    final pics = images?.call(e) ?? const <String>[];
    final when = day?.gedcom ?? (date.trim().isEmpty ? null : _dateValue(date));
    String? source;

    void cite(GedNode n, {bool whole = false}) {
      if (!sourced && pics.isEmpty) return;
      final name = title.trim().nonEmpty ?? tr('Source sans titre', 'Untitled source');
      var id = source ??= t.sources.values.where((s) => fold(s.title) == fold(name)).firstOrNull?.id;
      if (id == null) {
        id = source = e.create('SOUR');
        e.rec(id).add('TITL', name);
        e.keptAt(id, repository, callNumber);
        log.add((Effect.source, tr('Nouvelle source : $name', 'New source: $name')));
      }
      final old = n.all('SOUR').where((c) => c.pointer == id && (c.text('PAGE') ?? '') == page.trim()).firstOrNull;
      final c = old ?? n.add('SOUR', '@$id@');
      if (old == null && page.trim().isNotEmpty) c.add('PAGE', page.trim());
      if (quality != null && c.child('QUAY') == null) c.setText('QUAY', '$quality');
      for (final p in pics) {
        if (!c.all('OBJE').any((o) => o.value == p)) c.add('OBJE', p);
      }
      if (whole && transcript.trim().isNotEmpty && Citation(c).quote == null) writeQuote(c, transcript.trim());
    }

    // Les fiches.
    final ids = <Who, String>{}, made = <String>{}, cited = <String>{};
    for (final w in found.keys) {
      final p = found[w];
      if (p != null) {
        ids[w] = p.id;
        if (p.sex != 'M' && p.sex != 'F' && sexOf(w) != 'U') e.rec(p.id).setText('SEX', sexOf(w));
        continue;
      }
      final id = ids[w] = e.person(given: this[w].given, surname: surnameOf(w), sex: sexOf(w));
      made.add(id);
      log.add((Effect.create, '${nameOf(w)}, ${roleOf(w).toLowerCase()}'));
    }
    mainId = ids[Who.main];
    saved = ids;
    String name(Who w) => found[w]?.name ?? nameOf(w);

    /// Complète le fait déjà noté ; en cas de désaccord, garde les deux.
    GedNode fact(GedNode r, String tag, String who, {String? on, String? at}) {
      final label = eventLabel(tag);
      var n = r.child(tag);
      if (n == null && tag == 'BAPM') n = r.child('CHR');
      if (n == null && tag == 'BURI') n = r.child('CREM');
      final now = GedDate.parse(n?.text('DATE')), next = GedDate.parse(on), was = n?.text('PLAC');
      final said = [next?.label, at].nonNulls.join(', ');
      if (n == null) {
        n = r.add(tag);
        if (on != null) n.setText('DATE', on);
        if (at != null) n.setText('PLAC', at);
        if (n.children.isEmpty) n.value = 'Y';
        log.add((Effect.complete, '$who${tr(' : ', ': ')}${label.toLowerCase()}${said.isEmpty ? '' : ', $said'}'));
        return n;
      }
      final elsewhere = at != null && was != null && fold(shortPlace(at)) != fold(shortPlace(was));
      if (elsewhere || !_agree(now, next)) {
        n = GedNode(tag);
        if (on != null) n.setText('DATE', on);
        if (at != null) n.setText('PLAC', at);
        r.children.insert(r.children.lastIndexWhere((c) => c.tag == tag || c.tag == 'CHR' || c.tag == 'CREM') + 1, n);
        final before = [now?.label, was].nonNulls.join(', ');
        log.add((Effect.warn, tr('$who : ${label.toLowerCase()}, l’acte dit $said, l’arbre dit $before. Les deux seront gardés.', '$who: ${label.toLowerCase()}, the record says $said, the tree says $before. Both will be kept.')));
        return n;
      }
      var better = false;
      if (on != null && (now == null || (next!.exact && !now.exact))) {
        n.setText('DATE', on);
        better = true;
      }
      if (at != null && was == null) {
        n.setText('PLAC', at);
        better = true;
      }
      if (n.value == 'Y' && n.children.isNotEmpty) n.value = '';
      if (better) log.add((Effect.complete, '$who${tr(' : ', ': ')}${label.toLowerCase()}, $said'));
      return n;
    }

    // Les liens. Une source sur l'enfant prouve sa filiation.
    for (final (c, f, m) in houses) {
      final child = ids[c], both = [ids[f], ids[m]].nonNulls.toList();
      if (child == null || both.isEmpty) continue;
      final known = found[c]?.parents.map((p) => p.id).toSet() ?? const <String>{};
      if (both.every(known.contains)) continue;
      tieTogether(e, Tie.parent, both.first, child, other: both.elementAtOrNull(1));
      log.add((Effect.link, tr('${name(c)}, enfant de ${[for (final w in [f, m]) if (ids[w] != null) name(w)].join(' et de ')}', '${name(c)}, child of ${[for (final w in [f, m]) if (ids[w] != null) name(w)].join(' and ')}')));
      if (c != Who.main || !kind.early) {
        cite(e.rec(child));
        cited.add(child);
      }
    }
    String? couple;
    if (ids[Who.main] != null && ids[Who.spouse] != null) {
      final a = found[Who.main], b = found[Who.spouse];
      couple = a == null || b == null ? null : a.families.where((f) => f.other(a) == b).firstOrNull?.id;
      if (couple == null) {
        couple = tieTogether(e, Tie.partner, ids[Who.spouse]!, ids[Who.main]!);
        log.add((Effect.link, tr('${name(Who.main)} et ${name(Who.spouse)}, en couple', '${name(Who.main)} and ${name(Who.spouse)}, partners')));
        if (kind != DeedKind.marriage) cite(e.rec(couple));
      }
    }

    // Le fait que l'acte rapporte.
    final onCouple = kind == DeedKind.marriage && couple != null, owner = onCouple ? couple : ids[Who.main];
    if (owner == null) return log;
    final main = fact(e.rec(owner), kind.tag, onCouple ? '${name(Who.main)}${tr(' et ', ' and ')}${name(Who.spouse)}' : name(Who.main), on: when, at: place.trim().nonEmpty);
    cite(main, whole: true);
    if (main.value == 'Y' && main.children.isNotEmpty) main.value = '';
    cited.add(owner);
    var named = 0;
    for (final x in present) {
      final n = x.personId == null ? x.name.trim() : t.persons[x.personId]?.name ?? x.name.trim();
      if (n.isEmpty) continue;
      if (witnessesIn(t, main).any((w) => w.role == x.role && fold(w.name) == fold(n))) continue;
      final a = main.add('ASSO');
      writeWho(a, id: t.persons.containsKey(x.personId) ? x.personId : null, name: n, v7: v7);
      writeRole(a, x.role, x.other, v7: v7);
      named++;
    }
    if (main.value == 'Y' && main.children.isNotEmpty) main.value = '';
    if (named > 0) log.add((Effect.complete, tr(count(named, 'personne présente notée dans l’acte', 'personnes présentes notées dans l’acte'), count(named, 'person noted as present', 'people noted as present'))));

    // Ce que l'acte dit en passant de chacun.
    for (final w in ids.keys) {
      final id = ids[w]!, p = this[w], r = e.rec(id), age = readAge(p.born), dated = day;
      if (!(w == Who.main && kind == DeedKind.birth)) {
        final hasBirth = r.child('BIRT')?.text('DATE') != null;
        String? on;
        if (age != null) {
          // Un âge ne corrige jamais une date déjà connue.
          if (!hasBirth && dated?.ordinal != null) on = GedDate('ABT', DayDate((dated!.ordinal! - age).floor()), null, '').gedcom;
        } else if (p.born.trim().isNotEmpty) {
          on = _dateValue(p.born);
        }
        if (on != null || p.birthPlace.trim().isNotEmpty) {
          cite(fact(r, 'BIRT', name(w), on: on, at: p.birthPlace.trim().nonEmpty));
          cited.add(id);
        }
      }
      if (p.job.trim().isNotEmpty && !r.all('OCCU').any((o) => fold(o.value) == fold(p.job.trim()))) {
        final n = r.add('OCCU', p.job.trim());
        if (when != null) n.setText('DATE', when);
        cite(n);
        cited.add(id);
        log.add((Effect.complete, '${name(w)}${tr(' : ', ': ')}${p.job.trim()}'));
      }
      if (p.home.trim().isNotEmpty && !r.all('RESI').any((o) => o.text('DATE') == when && fold(o.text('PLAC') ?? '') == fold(p.home.trim()))) {
        final n = r.add('RESI');
        if (when != null) n.setText('DATE', when);
        n.setText('PLAC', p.home);
        cite(n);
        cited.add(id);
        log.add((Effect.complete, tr('${name(w)} : domicile, ${p.home.trim()}', '${name(w)}: home, ${p.home.trim()}')));
      }
      if (p.dead && !(w == Who.main && kind.late) && !const ['DEAT', 'BURI', 'CREM'].any((x) => r.child(x) != null)) {
        final n = r.add('DEAT');
        final d = dated?.first;
        d == null ? n.value = 'Y' : n.setText('DATE', 'BEF ${d.gedcom}');
        cite(n);
        if (n.value == 'Y' && n.children.isNotEmpty) n.value = '';
        cited.add(id);
        log.add((Effect.complete, d == null ? tr('${name(w)} : décès', '${name(w)}: death') : tr('${name(w)} : décès avant ${d.gregorian.year}', '${name(w)}: death before ${d.gregorian.year}')));
      }
    }
    for (final id in made) {
      if (!cited.contains(id)) cite(e.rec(id));
    }
    return log;
  }

  static bool _agree(GedDate? now, GedDate? next) {
    final a = now?.first, b = next?.first;
    if (a == null || b == null) return true;
    final x = a.gregorian, y = b.gregorian, gap = (a.ordinal - b.ordinal).abs();
    if (now!.exact && next!.exact) return gap < 1e-6;
    bool open(GedDate d, double at) => switch (d.qualifier) {
          'BEF' || 'TO' => at <= d.ordinal! + 1,
          'AFT' || 'FROM' => at >= d.ordinal! - 1,
          'BET' || 'FROMTO' => at >= d.ordinal! - 1 && at <= d.second!.ordinal + 1,
          'ABT' || 'EST' || 'CAL' || 'INT' => gap <= 5,
          _ => true,
        };
    if (now.qualifier.isNotEmpty || next!.qualifier.isNotEmpty) return open(now, b.ordinal) && open(next!, a.ordinal);
    return x.year == y.year && (x.month == 0 || y.month == 0 || x.month == y.month);
  }

  // ------------------------------------------------------------------------ échanges

  static const keys = {Who.main: 'person', Who.father: 'father', Who.mother: 'mother', Who.spouse: 'spouse', Who.spouseFather: 'spouse_father', Who.spouseMother: 'spouse_mother'};

  Map<String, dynamic> toJson() => {
        'type': kind.name, 'date': date, 'place': place,
        'people': {
          for (final w in kind.people)
            if (!this[w].isEmpty)
              keys[w]!: {
                'given': this[w].given, 'surname': this[w].surname, 'sex': this[w].sex, 'born': this[w].born, 'birth_place': this[w].birthPlace, //
                'occupation': this[w].job, 'residence': this[w].home, 'deceased': this[w].dead, 'person_id': this[w].personId,
              }..removeWhere((_, v) => v == null || v == '' || v == false)
        },
        'present': [for (final x in present) {'name': x.name, 'role': x.role.name, if (x.other.isNotEmpty) 'other_role': x.other, if (x.personId != null) 'person_id': x.personId}],
        'source': {'title': title, 'page': page, 'repository': repository, 'call_number': callNumber, 'transcription': transcript, 'reliability': quality}..removeWhere((_, v) => v == null || v == ''),
      };

  static Deed? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = DeedKind.values.where((k) => k.name == j['type']).firstOrNull;
    if (kind == null) return null;
    String s(Object? m, String k) => m is Map && m[k] is String ? (m[k] as String).trim() : '';
    final d = Deed(kind)
      ..date = s(j, 'date')
      ..place = s(j, 'place');
    for (final w in kind.people) {
      final m = j['people'] is Map ? (j['people'] as Map)[keys[w]] : null;
      if (m is! Map) continue;
      d[w]
        ..given = s(m, 'given')
        ..surname = s(m, 'surname')
        ..sex = const {'M', 'F'}.contains(m['sex']) ? m['sex'] as String : ''
        ..born = s(m, 'born')
        ..birthPlace = s(m, 'birth_place')
        ..job = s(m, 'occupation')
        ..home = s(m, 'residence')
        ..dead = m['deceased'] == true
        ..personId = s(m, 'person_id').nonEmpty;
    }
    if (j['present'] is List) {
      d.present = [
        for (final m in j['present'] as List)
          if (s(m, 'name').isNotEmpty) Present(Role.values.where((r) => r.name == s(m, 'role')).firstOrNull ?? Role.other, s(m, 'name'), other: s(m, 'other_role'), personId: s(m, 'person_id').nonEmpty)
      ];
    }
    final src = j['source'], q = src is Map ? src['reliability'] : null;
    return d
      ..title = s(src, 'title')
      ..page = s(src, 'page')
      ..repository = s(src, 'repository')
      ..callNumber = s(src, 'call_number')
      ..transcript = s(src, 'transcription')
      ..quality = q is int && q >= 0 && q <= 3 ? q : null;
  }

  /// L'acte suivant du même registre : la source reste, les gens changent.
  Deed next() => Deed(kind)
    ..place = place
    ..title = title
    ..repository = repository
    ..callNumber = callNumber
    ..quality = quality;
}
