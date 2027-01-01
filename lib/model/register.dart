/// Dépouiller un registre : ce qu'il couvre, les images déjà lues, et qui y chercher.
///
/// Tout tient dans la fiche de la source, sous une ligne `_REGI` que les autres
/// logiciels gardent ou ignorent :
///
///     0 @S4@ SOUR
///     1 TITL Registre paroissial de Tournus
///     1 _REGI
///     2 _COMM Tournus, 71
///     2 _ACTS BIRT,MARR,DEAT
///     2 DATE FROM 1770 TO 1785
///     2 _IMGS 212
///     2 _MARK 48
///     3 DATE JAN 1773
///     2 _READ 40-62
///     3 _TODO Q7
library;

import 'dart:math';

import '../gedcom/date.dart';
import '../gedcom/node.dart';
import '../i18n.dart';
import 'proof.dart';
import 'research.dart';
import 'tree.dart';

const registerTag = '_REGI', researchIdTag = '_ID', soughtTag = '_EVEN';
const _mark = '_MARK', _read = '_READ', _flaw = '_FLAW', _later = '_LATE';

enum ActType { birth, baptism, marriage, death, burial, table }

extension ActTypeInfo on ActType {
  String get code => switch (this) { ActType.birth => 'BIRT', ActType.baptism => 'BAPM', ActType.marriage => 'MARR', ActType.death => 'DEAT', ActType.burial => 'BURI', ActType.table => 'TABL' };
  String get label => switch (this) {
        ActType.birth => tr('Naissances', 'Births'),
        ActType.baptism => tr('Baptêmes', 'Baptisms'),
        ActType.marriage => tr('Mariages', 'Marriages'),
        ActType.death => tr('Décès', 'Deaths'),
        ActType.burial => tr('Sépultures', 'Burials'),
        ActType.table => tr('Tables', 'Indexes'),
      };
}

/// L'acte que l'on cherche ; une naissance se trouve aussi par son baptême.
enum Sought { birth, marriage, death }

extension SoughtInfo on Sought {
  String get tag => switch (this) { Sought.birth => 'BIRT', Sought.marriage => 'MARR', Sought.death => 'DEAT' };
  Set<String> get events => switch (this) { Sought.birth => const {'BIRT', 'BAPM', 'CHR'}, Sought.marriage => const {'MARR'}, Sought.death => const {'DEAT', 'BURI', 'CREM'} };
  Set<ActType> get acts => switch (this) { Sought.birth => const {ActType.birth, ActType.baptism}, Sought.marriage => const {ActType.marriage}, Sought.death => const {ActType.death, ActType.burial} };
  String get label => switch (this) { Sought.birth => tr('Naissance ou baptême', 'Birth or baptism'), Sought.marriage => tr('Mariage', 'Marriage'), Sought.death => tr('Décès ou sépulture', 'Death or burial') };
}

/// Le premier et le dernier instant d'une date incomplète.
(double, double) spanOf(DayDate d) {
  final g = d.gregorian;
  if (g.month == 0) return (g.year.toDouble(), g.year + 1.0);
  final m = g.year + (g.month - 1) / 12;
  return g.day == 0 ? (m, m + 1 / 12) : (d.ordinal - 1 / 372, d.ordinal);
}

class Reading {
  final GedNode node;
  final int from, to;
  const Reading(this.node, this.from, this.to);

  /// Identifiants des recherches visées ; vide pour une lecture complète.
  List<String> get questions => [for (final n in node.all(researchTag)) n.value.trim()];
  bool get complete => node.text('TYPE') != 'TARGET';
  GedDate? get date => GedDate.parse(node.text('DATE'));
  String? get by => node.text('_BY');
  String? get remark => node.text('NOTE');
  bool has(int i) => i >= from && i <= to;
}

class Register {
  final Source source;
  final List<GedNode> nodes;
  Register(this.source, this.nodes);

  static Register? of(Source s) {
    final n = s.node.all(registerTag).toList();
    return n.isEmpty ? null : Register(s, n);
  }

  // Deux appareils ont pu créer la fiche en même temps : on lit les deux.
  Iterable<GedNode> _all(String tag) => nodes.expand((n) => n.all(tag));
  String? _text(String tag) => nodes.map((n) => n.text(tag)).nonNulls.firstOrNull;

  String get title => source.title;
  late final List<String> places = {for (final n in _all('_COMM')) n.value.trim()}.where((s) => s.isNotEmpty).toList();
  late final Set<ActType> acts = {for (final s in nodes.expand((n) => (n.text('_ACTS') ?? '').split(','))) for (final a in ActType.values) if (a.code == s.trim()) a};
  late final GedDate? period = GedDate.parse(_text('DATE'));
  int? get from => period?.year;
  int? get to => period?.second?.year ?? period?.year;
  String? get address => _text('WWW');

  int? get images => int.tryParse(_text('_IMGS') ?? '');

  /// La plus grande image connue, même au-delà du nombre annoncé.
  late final int last = [images ?? 0, ...marks.map((m) => m.$1), ...readings.map((r) => r.to), ...flaws.keys].reduce(max);

  late final List<(int, GedDate)> marks = [
    for (final n in _all(_mark))
      if ((int.tryParse(n.value.trim()), GedDate.parse(n.text('DATE'))) case (final int i, final GedDate d) when d.first != null) (i, d)
  ]..sort((a, b) => a.$1 - b.$1);

  late final List<Reading> readings = [for (final n in _all(_read)) if (rangeOf(n.value) case (final a, final b)) Reading(n, a, b)]..sort((a, b) => a.from - b.from);

  /// Vrai : l'image manque. Faux : elle est illisible.
  late final Map<int, bool> flaws = {for (final n in _all(_flaw)) if (int.tryParse(n.value.trim()) case final int i) i: n.text('TYPE') == 'MISSING'};

  /// Actes notés en passant, à saisir plus tard.
  late final List<(int, String)> later = [for (final n in _all(_later)) if (int.tryParse(n.value.trim()) case final int i) (i, n.text('NOTE') ?? '')]..sort((a, b) => a.$1 - b.$1);

  /// Les dates montent-elles avec les images ? Sinon elles n'aident pas.
  late final bool ordered = () {
    for (var i = 1; i < marks.length; i++) {
      if (marks[i].$1 == marks[i - 1].$1 || spanOf(marks[i].$2.first!).$1 < spanOf(marks[i - 1].$2.first!).$1) return false;
    }
    return marks.isNotEmpty;
  }();

  /// L'image où tomberait cette date, seulement entre deux repères en ordre.
  int? estimate(double at) {
    if (!ordered) return null;
    for (var i = 1; i < marks.length; i++) {
      final (a, x) = marks[i - 1];
      final (b, y) = marks[i];
      final s = spanOf(x.first!).$1, e = spanOf(y.first!).$1;
      if (at < s || at > e) continue;
      return e == s ? a : (a + (b - a) * (at - s) / (e - s)).round();
    }
    return null;
  }

  /// La date estimée d'une image, entre deux repères en ordre.
  double? dateAt(int image) {
    if (!ordered) return null;
    for (var i = 1; i < marks.length; i++) {
      final (a, x) = marks[i - 1];
      final (b, y) = marks[i];
      if (image < a || image > b) continue;
      final s = spanOf(x.first!).$1, e = spanOf(y.first!).$1;
      return s + (e - s) * (image - a) / (b - a);
    }
    return null;
  }

  /// Les images qui peuvent porter un acte de cette période. Large plutôt que
  /// juste : sans repère sûr, tout le registre. « Janvier 1773 » peut être le 31,
  /// un tel repère ne dispense donc pas de lire avant lui.
  (int, int)? useful(double a, double b) {
    if (last < 1) return null;
    if (!ordered || acts.contains(ActType.table)) return (1, last);
    var low = 1, high = last;
    for (final (i, d) in marks) {
      final (s, e) = spanOf(d.first!);
      if (e <= a + 1e-6) low = i;
      if (s > b) {
        high = i;
        break;
      }
    }
    return (low, min(high, last));
  }

  bool covers(Sought s) => acts.isEmpty || acts.contains(ActType.table) || acts.any(s.acts.contains);

  /// Lue en entier, ou lue pour l'une de ces recherches.
  bool readFor(int image, Set<String> ids) => !flaws.containsKey(image) && readings.any((r) => r.has(image) && (r.complete || r.questions.any(ids.contains)));
}

/// « 12 » ou « 12-40 ».
(int, int)? rangeOf(String s) {
  final m = RegExp(r'^\s*(\d{1,5})(?:\s*[-–]\s*(\d{1,5}))?\s*$').firstMatch(s);
  if (m == null) return null;
  final a = int.parse(m[1]!), b = int.parse(m[2] ?? m[1]!);
  return a < 1 || b < a ? null : (a, b);
}

// --------------------------------------------------------------- qui chercher

/// Un acte qui manque, quand il a pu être écrit, et où.
class Missing {
  final Rec owner;
  final Sought sought;
  final double from, to;

  /// Lieux possibles, le plus sûr d'abord, avec ce qui les désigne.
  final List<(String, String)> places;
  final String why;
  const Missing(this.owner, this.sought, this.from, this.to, this.places, this.why);

  String get name => switch (owner) { Family f => f.partners.map((p) => p.name).join(tr(' et ', ' and ')), final Rec r => (r as Person).name };
  List<Person> get people => switch (owner) { Family f => f.partners, final Rec r => [r as Person] };
  String get period => from.floor() == (to - .001).floor() ? '${from.floor()}' : '${from.floor()}–${(to - .001).floor()}';
}

/// Une recherche dans un registre : où elle en est.
class Expected {
  final Missing missing;
  final Register register;

  /// Rang du lieu parmi les lieux possibles : 0 pour le plus sûr.
  final int rank;
  final String place, placeWhy;
  final (int, int)? useful;
  final int read, flawed;
  const Expected(this.missing, this.register, this.rank, this.place, this.placeWhy, this.useful, this.read, this.flawed);

  int? get total => useful == null ? null : useful!.$2 - useful!.$1 + 1;
  int? get left => total == null || register.images == null || register.images! < register.last ? null : total! - read - flawed;

  /// Plus rien à lire ici pour cette recherche.
  bool get done => left == 0;

  /// Toutes les images utiles ont été lues, et elles sont toutes lisibles.
  bool get absent => done && flawed == 0;
  String get status => absent
      ? tr('Absent du registre', 'Not in this register')
      : total == null || read + flawed == 0
          ? tr('Pas encore cherché ici', 'Not searched here yet')
          : '${read == 0 ? tr('Pas encore cherché ici', 'Not searched here yet') : tr('Non trouvé dans ${count(read, 'image', 'images')} sur $total', 'Not found in $read of ${count(total!, 'image', 'images')}')}'
              '${flawed > 0 ? tr(', ${count(flawed, 'image illisible ou manquante', 'images illisibles ou manquantes')}', ', ${count(flawed, 'image unreadable or missing', 'images unreadable or missing')}') : ''}';
  String get why => [missing.why, placeWhy].where((s) => s.isNotEmpty).join(', ');
}

class Registers {
  final FamilyTree tree;
  Registers(this.tree);
  static final Expando<Registers> _known = Expando();
  static Registers of(FamilyTree t) => _known[t] ??= Registers(t);

  late final List<Register> all = [for (final s in tree.sources.values) if (Register.of(s) case final r?) r]..sort((a, b) => fold(a.title).compareTo(fold(b.title)));
  Register? operator [](String sourceId) => all.where((r) => r.source.id == sourceId).firstOrNull;

  late final List<Missing> missing = [
    for (final p in tree.persons.values) ...[
      if (_open(p, Sought.birth)) ..._birth(p),
      if (!p.maybeLiving && _open(p, Sought.death)) ..._death(p),
    ],
    for (final f in tree.families.values)
      if (f.partners.length == 2 && _open(f, Sought.marriage)) ..._marriage(f),
  ];

  /// Aucun acte original, copie ou relevé n'est cité.
  static bool _open(Rec r, Sought s) => !r.events.any((e) => s.events.contains(e.tag) && e.citations.any((c) => (c.quality ?? 3) >= 2));

  /// Identifiants des recherches du journal qui portent sur cet acte.
  late final Map<(String, Sought), Set<String>> _asked = () {
    final out = <(String, Sought), Set<String>>{};
    for (final r in tree.research) {
      final id = r.node.text(researchIdTag), s = soughtBy(r);
      if (id != null && s != null) (out[(r.owner.id, s)] ??= {}).add(id);
    }
    return out;
  }();
  Set<String> asked(Missing m) => _asked[(m.owner.id, m.sought)] ?? const {};

  final Map<(String, bool), List<Expected>> _expected = {};

  /// Les actes manquants qui peuvent se trouver dans ce registre, terminés ou non.
  /// [wide] : les mariages sont aussi cherchés après le premier enfant.
  List<Expected> expected(Register r, {bool wide = false}) => _expected[(r.source.id, wide)] ??= () {
        final towns = {for (final p in r.places) fold(shortPlace(p)): p};
        final a = r.from?.toDouble() ?? double.negativeInfinity, b = (r.to ?? 9998) + 1.0;
        final out = <Expected>[];
        for (final m in missing) {
          if (!r.covers(m.sought)) continue;
          final to = wide && m.sought == Sought.marriage ? m.to + 20 : m.to;
          if (m.from >= b || to <= a) continue;
          final at = m.places.indexWhere((p) => towns.containsKey(fold(shortPlace(p.$1))));
          if (at < 0) continue;
          final u = r.useful(max(m.from, a), min(to, b)), ids = asked(m);
          var read = 0, flawed = 0;
          if (u != null) {
            for (var i = u.$1; i <= u.$2; i++) {
              if (r.flaws.containsKey(i)) {
                flawed++;
              } else if (r.readFor(i, ids)) {
                read++;
              }
            }
          }
          out.add(Expected(m, r, at, towns[fold(shortPlace(m.places[at].$1))]!, m.places[at].$2, u, read, flawed));
        }
        return out..sort((x, y) => x.rank != y.rank ? x.rank - y.rank : x.missing.from.compareTo(y.missing.from));
      }();

  late final Map<(String, Sought), List<Expected>> _where = () {
    final out = <(String, Sought), List<Expected>>{};
    for (final r in all) {
      for (final e in expected(r)) {
        if (!e.done) (out[(e.missing.owner.id, e.missing.sought)] ??= []).add(e);
      }
    }
    for (final l in out.values) {
      l.sort((a, b) => a.rank != b.rank ? a.rank - b.rank : (a.left ?? 99999) - (b.left ?? 99999));
    }
    return out;
  }();

  /// Les registres où il reste à chercher cet acte, le plus prometteur d'abord.
  List<Expected> whereToLook(ActWanted w) => _where[(w.owner.id, w.tag == 'MARR' ? Sought.marriage : Sought.birth)] ?? const [];

  // ------------------------------------------------------------------ périodes

  static (double, double)? _dated(GedDate? d, {double late = 0}) {
    if (d?.first == null) return null;
    final (a, b) = spanOf(d!.first!);
    return switch (d.qualifier) {
      'BEF' || 'TO' || 'AFT' || 'FROM' => null,
      'ABT' || 'CAL' || 'EST' || 'INT' => (a - 5, b + 5 + late),
      'BET' || 'FROMTO' => (a, spanOf(d.second!).$2 + late),
      _ => (a, b + late),
    };
  }

  static GedDate? _date(Rec r, Sought s) => r.events.where((e) => s.events.contains(e.tag)).map((e) => e.date).nonNulls.where((d) => d.first != null).firstOrNull;

  static List<(String, String)> _places(List<(String?, String)> l) {
    final seen = <String>{};
    return [for (final (p, why) in l) if (p != null && p.trim().isNotEmpty && seen.add(fold(shortPlace(p)))) (p, why)];
  }

  static String? _placeOf(Rec r, Set<String> tags) => r.events.where((e) => tags.contains(e.tag)).map((e) => e.place).nonNulls.firstOrNull;
  static List<(String?, String)> _homes(Person p, String why) => [for (final e in p.events) if (e.tag == 'RESI' || e.tag == 'CENS') (e.place, why)];

  /// Bornes de naissance : la date connue, sinon ce que disent les proches.
  (double, double, String)? _bornIn(Person p) {
    final told = _date(p, Sought.birth);
    final known = _dated(told, late: .1);
    if (known != null) return (known.$1, known.$2, told!.exact ? tr('né le ${told.label}', 'born ${told.label}') : tr('naissance : ${told.label}', 'birth: ${told.label}'));
    var low = double.negativeInfinity, high = double.infinity, why = '';
    void before(double at, String w) {
      if (at < high) {
        high = at;
        why = w;
      }
    }

    if (told != null) {
      final (a, b) = spanOf(told.first!);
      told.qualifier == 'BEF' || told.qualifier == 'TO' ? before(b, tr('naissance ${told.label}', 'birth ${told.label}')) : low = a;
    }
    for (final f in p.families) {
      if (f.marriage?.date?.first case final d?) before(spanOf(d).$2 - 15, tr('mariage en ${d.gregorian.year}', 'married in ${d.gregorian.year}'));
      for (final c in f.children) {
        if (c.birthDate?.first case final d?) before(spanOf(d).$2 - 15, tr('enfant né en ${d.gregorian.year}', 'child born in ${d.gregorian.year}'));
      }
    }
    for (final q in p.lineParents) {
      if (q.birthDate?.first case final d?) {
        low = max(low, spanOf(d).$1 + 14);
        if (high == double.infinity) before(spanOf(d).$2 + (q.isFemale ? 50 : 70), tr('${q.firstName}, son parent, né en ${d.gregorian.year}', '${q.firstName}, a parent, born in ${d.gregorian.year}'));
      }
      if (q.isFemale) {
        if (q.deathDate case final d? when d.first != null && d.qualifier != 'AFT') high = min(high, spanOf(d.first!).$2);
      }
    }
    if (high == double.infinity) {
      final d = p.deathDate?.first;
      if (d == null) return null;
      high = spanOf(d).$2;
      why = tr('décès en ${d.gregorian.year}', 'died in ${d.gregorian.year}');
      low = max(low, high - 105);
    }
    return (max(low, high - 40), high, why);
  }

  Iterable<Missing> _birth(Person p) {
    final b = _bornIn(p);
    if (b == null || b.$2 <= b.$1) return const [];
    final places = _places([
      (_placeOf(p, Sought.birth.events), tr('lieu de naissance connu', 'known birthplace')),
      for (final q in p.lineParents) ..._homes(q, tr('domicile de ses parents', 'parents’ home')),
      for (final f in p.lineFamilies) ...[
        for (final s in f.children) if (s != p) (_placeOf(s, Sought.birth.events), tr('${s.firstName}, même fratrie, né ici', '${s.firstName}, a sibling, born here')),
        (f.marriage?.place, tr('ses parents s’y sont mariés', 'parents married here')),
      ],
    ]);
    return [if (places.isNotEmpty) Missing(p, Sought.birth, b.$1, b.$2, places, b.$3)];
  }

  Iterable<Missing> _marriage(Family f) {
    final told = f.marriage?.date, known = _dated(told);
    final kids = [for (final c in f.children) if (c.birthDate?.first != null) c]..sort((a, b) => a.birthDate!.ordinal!.compareTo(b.birthDate!.ordinal!));
    final first = kids.firstOrNull;
    double low, high;
    String why;
    if (known != null) {
      (low, high) = known;
      why = told!.exact ? tr('mariés le ${told.label}', 'married ${told.label}') : tr('mariage : ${told.label}', 'marriage: ${told.label}');
    } else {
      // Le plus jeune des deux avait au moins quinze ans.
      final born = [for (final p in f.partners) if (_bornIn(p) case final b?) b.$1];
      final end = [for (final p in f.partners) if (p.deathDate case final d? when d.first != null && d.qualifier != 'AFT') spanOf(d.first!).$2];
      high = [if (first != null) spanOf(first.birthDate!.first!).$2, ...end].fold(double.infinity, min);
      if (high == double.infinity) {
        if (born.isEmpty) return const [];
        high = born.reduce(max) + 50;
      }
      low = born.isEmpty ? high - 30 : max(born.reduce(max) + 15, high - 50);
      why = first == null ? tr('mariage avant ${high.ceil()}', 'married before ${high.ceil()}') : tr('mariage avant ${first.birthDate!.first!.label}', 'married before ${first.birthDate!.first!.label}');
    }
    if (high <= low) return const [];
    final wife = f.partners.where((p) => p.isFemale).firstOrNull ?? f.partners.last, man = f.partners.firstWhere((p) => p != wife);
    String? town(Person p) => _placeOf(p, Sought.birth.events) ?? p.lineParents.expand((q) => q.events).map((e) => e.place).nonNulls.firstOrNull;
    final places = _places([
      (f.marriage?.place, tr('lieu du mariage connu', 'known marriage place')),
      (town(wife), tr('commune de l’épouse', 'the wife’s town')),
      if (first != null) (_placeOf(first, Sought.birth.events), tr('premier enfant né ici', 'first child born here')),
      (town(man), tr('commune de l’époux', 'the husband’s town')),
    ]);
    return [if (places.isNotEmpty) Missing(f, Sought.marriage, low, high, places, why)];
  }

  Iterable<Missing> _death(Person p) {
    final told = _date(p, Sought.death), known = _dated(told, late: .1);
    final kids = [for (final c in p.children) if (c.birthDate?.first != null) c]..sort((a, b) => b.birthDate!.ordinal!.compareTo(a.birthDate!.ordinal!));
    double low, high;
    String why;
    if (known != null) {
      (low, high) = known;
      why = told!.exact ? tr('décès le ${told.label}', 'died ${told.label}') : tr('décès : ${told.label}', 'death: ${told.label}');
    } else {
      final born = _bornIn(p), seen = <(double, String)>[];
      for (final e in [...p.events, for (final f in p.families) ...f.events]) {
        if (Sought.death.events.contains(e.tag) || e.date?.first == null || const {'BEF', 'TO'}.contains(e.date!.qualifier)) continue;
        seen.add((spanOf(e.date!.first!).$1, tr('vivant en ${e.date!.first!.gregorian.year}', 'alive in ${e.date!.first!.gregorian.year}')));
      }
      // Un père peut mourir avant la naissance.
      for (final c in kids) {
        seen.add((spanOf(c.birthDate!.first!).$1 - (p.isFemale ? 0 : .75), tr('enfant né en ${c.birthYear}', 'child born in ${c.birthYear}')));
      }
      if (seen.isEmpty && born == null) return const [];
      seen.sort((a, b) => b.$1.compareTo(a.$1));
      low = seen.isEmpty ? born!.$1 : seen.first.$1;
      high = (born?.$2 ?? low - 15) + 105;
      why = seen.firstOrNull?.$2 ?? '';
      if (told != null && const {'BEF', 'TO'}.contains(told.qualifier)) {
        high = min(high, spanOf(told.first!).$2);
        why = [why, tr('défunt ${told.label}', 'deceased ${told.label}')].where((s) => s.isNotEmpty).join(', ');
      }
    }
    if (high <= low) return const [];
    final homes = [for (final e in p.events) if (e.tag == 'RESI' || e.tag == 'CENS') e]..sort((a, b) => (b.date?.ordinal ?? 0).compareTo(a.date?.ordinal ?? 0));
    final places = _places([
      (_placeOf(p, Sought.death.events), tr('lieu de décès connu', 'known place of death')),
      for (final e in homes) (e.place, tr('dernier domicile', 'last home')),
      for (final q in p.partners) (_placeOf(q, Sought.death.events), tr('${q.firstName} y est mort${q.isFemale ? 'e' : ''}', '${q.firstName} died here')),
      for (final c in kids) (_placeOf(c, Sought.birth.events), tr('${c.firstName}, son enfant, né ici', '${c.firstName}, their child, born here')),
    ]);
    return [if (places.isNotEmpty) Missing(p, Sought.death, low, high, places, why)];
  }
}

/// L'acte visé par une recherche du journal : écrit, sinon lu dans la question.
Sought? soughtBy(Research r) {
  final tag = r.node.text(soughtTag);
  if (tag != null) return Sought.values.where((s) => s.events.contains(tag)).firstOrNull;
  final said = fold(r.question);
  for (final (s, w) in const [(Sought.marriage, r'mariage|marie|marriage|married'), (Sought.birth, r'naissance|bapteme|birth|baptism'), (Sought.death, r'deces|sepulture|inhumation|death|burial')]) {
    if (RegExp(w).hasMatch(said)) return s == Sought.marriage && r.owner is! Family ? null : s != Sought.marriage && r.owner is! Person ? null : s;
  }
  return null;
}

/// Les façons dont le nom est déjà écrit dans l'arbre, chez lui et ses proches.
List<String> spellings(Missing m) {
  final out = <String>{};
  for (final p in m.people) {
    for (final q in [p, ...p.parents, ...p.siblings, ...p.children]) {
      if (q.surname.isNotEmpty && (q == p || q.surname != p.surname)) {
        // La belle-famille porte un autre nom ; une variante lui ressemble.
        if (q == p || fold(q.surname)[0] == fold(p.surname.isEmpty ? '?' : p.surname)[0]) out.add(q.surname);
      }
    }
    for (final n in p.otherNames) {
      out.add(n);
    }
  }
  return out.toList();
}

// ------------------------------------------------------------------- écriture

GedNode _node(TreeEdit e, String sourceId) {
  final s = e.rec(sourceId), all = s.all(registerTag).toList();
  final n = all.firstOrNull ?? s.add(registerTag);
  for (final x in all.skip(1)) {
    for (final c in x.children) {
      if (!n.children.any((k) => k.tag == c.tag && k.value == c.value && const {'_COMM', _mark, _flaw, '_ACTS', 'DATE', '_IMGS', 'WWW'}.contains(k.tag))) n.children.add(c);
    }
    s.children.remove(x);
  }
  return n;
}

void writeRegister(TreeEdit e, String sourceId, {List<String>? places, Set<ActType>? acts, int? from, int? to, int? images, String? address}) {
  final n = _node(e, sourceId);
  if (places != null) {
    n.children.removeWhere((c) => c.tag == '_COMM');
    n.children.insertAll(0, [for (final p in places) if (p.trim().isNotEmpty) GedNode('_COMM', value: plainText(p))]);
  }
  if (acts != null) n.setText('_ACTS', [for (final a in ActType.values) if (acts.contains(a)) a.code].join(','));
  if (from != null || to != null) n.setText('DATE', from != null && to != null && from != to ? 'FROM $from TO $to' : '${from ?? to}');
  if (images != null) n.setText('_IMGS', images > 0 ? '$images' : '');
  if (address != null) n.setText('WWW', plainText(address));
}

void setMark(TreeEdit e, String sourceId, int image, String date) {
  final n = _node(e, sourceId);
  n.children.removeWhere((c) => c.tag == _mark && c.value.trim() == '$image');
  if (date.isNotEmpty) n.add(_mark, '$image').setText('DATE', date);
}

/// Note des images lues. [questions] : les recherches visées ; vide si chaque
/// acte a été regardé.
void addReading(TreeEdit e, String sourceId, int from, int to, {Iterable<String> questions = const [], String date = '', String by = '', String remark = ''}) {
  final n = _node(e, sourceId).add(_read, from == to ? '$from' : '$from-$to');
  n.add('TYPE', questions.isEmpty ? 'FULL' : 'TARGET');
  for (final q in questions) {
    n.add(researchTag, q);
  }
  n.setText('DATE', date);
  n.setText('_BY', plainText(by));
  n.setText('NOTE', plainText(remark));
}

String _flat(GedNode n) => '${n.tag} ${n.value}[${n.children.map(_flat).join('|')}]';

void dropReading(TreeEdit e, String sourceId, Reading r) {
  final n = _node(e, sourceId), text = _flat(r.node);
  final at = n.children.indexWhere((c) => c.tag == _read && _flat(c) == text);
  if (at >= 0) n.children.removeAt(at);
}

/// [missing] nul : l'image se lit finalement.
void setFlaw(TreeEdit e, String sourceId, int image, bool? missing) {
  final n = _node(e, sourceId);
  n.children.removeWhere((c) => c.tag == _flaw && c.value.trim() == '$image');
  if (missing != null) n.add(_flaw, '$image').add('TYPE', missing ? 'MISSING' : 'ILLEGIBLE');
}

void addLater(TreeEdit e, String sourceId, int image, String note) => _node(e, sourceId).add(_later, '$image').setText('NOTE', plainText(note));
void dropLater(TreeEdit e, String sourceId, (int, String) x) {
  final n = _node(e, sourceId);
  final at = n.children.indexWhere((c) => c.tag == _later && c.value.trim() == '${x.$1}' && (c.text('NOTE') ?? '') == x.$2);
  if (at >= 0) n.children.removeAt(at);
}

void dropRegister(TreeEdit e, String sourceId) => e.rec(sourceId).children.removeWhere((c) => c.tag == registerTag);

/// L'identifiant stable d'une recherche ; il est écrit s'il manque.
String researchId(TreeEdit e, Rec owner, int index) {
  final n = e.rec(owner.id).children[index];
  return n.text(researchIdTag) ?? (n..setText(researchIdTag, _newId(e))).text(researchIdTag)!;
}

/// La recherche du journal qui porte sur cet acte, créée au besoin.
String questionFor(TreeEdit e, Missing m) {
  final old = m.owner.research.where((r) => soughtBy(r) == m.sought).firstOrNull;
  if (old != null) return researchId(e, old.owner, old.index);
  final n = e.rec(m.owner.id).add(researchTag);
  writeResearch(n, question: m.sought.label, state: ResearchState.todo);
  n.setText(soughtTag, m.sought.tag);
  n.setText(researchIdTag, _newId(e));
  return n.text(researchIdTag)!;
}

final _dice = Random();
String _newId(TreeEdit e) {
  // Au hasard : deux appareils ne doivent pas choisir le même.
  const s = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  return 'Q${[for (var i = 0; i < 7; i++) s[_dice.nextInt(s.length)]].join()}';
}
