/// Conditions avancées : « né à Cluny avant 1800, sauf la lignée Tessier ».
library;

import '../i18n.dart';
import 'research.dart';
import 'search.dart';
import 'tree.dart';

enum Field { surname, given, ref, place, bornAt, marriedAt, diedAt, job, born, married, died, sex, line, source, words, lacks, being }

/// Façon de saisir la valeur.
enum Entry { text, years, choice }

extension FieldInfo on Field {
  String get label => switch (this) {
        Field.surname => tr('Nom', 'Surname'),
        Field.given => tr('Prénom', 'Given name'),
        Field.ref => tr('Référence', 'Reference'),
        Field.place => tr('Lieu, tous faits', 'Place, any event'),
        Field.bornAt => tr('Lieu de naissance', 'Birthplace'),
        Field.marriedAt => tr('Lieu de mariage', 'Place of marriage'),
        Field.diedAt => tr('Lieu de décès', 'Place of death'),
        Field.job => tr('Profession', 'Occupation'),
        Field.born => tr('Année de naissance', 'Birth year'),
        Field.married => tr('Année de mariage', 'Marriage year'),
        Field.died => tr('Année de décès', 'Death year'),
        Field.sex => tr('Sexe', 'Sex'),
        Field.line => tr('Lignée', 'Line'),
        Field.source => tr('Source citée', 'Cited source'),
        Field.words => tr('Notes et transcriptions', 'Notes and transcripts'),
        Field.lacks => tr('Il manque', 'Missing'),
        Field.being => tr('La personne est', 'The person is'),
      };
  Entry get entry => switch (this) {
        Field.born || Field.married || Field.died => Entry.years,
        Field.sex || Field.line || Field.lacks || Field.being => Entry.choice,
        _ => Entry.text,
      };

  /// Choix fixes ; ceux des lignées dépendent de l'arbre.
  List<(String, String)> get choices => switch (this) {
        Field.sex => [('F', tr('femme', 'woman')), ('M', tr('homme', 'man'))],
        Field.lacks => [for (final g in Gap.values) (g.name, PeopleFilter.gapLabel(g))],
        Field.being => [
            ('direct', tr('ancêtre direct', 'a direct ancestor')), ('living', tr('peut-être en vie', 'possibly living')), ('media', tr('avec média', 'with media')), //
            ('childless', tr('sans enfant connu', 'without known children')), ('witness', tr('témoin ou parrain', 'a witness or godparent')), ('sought', tr('à rechercher dans le journal', 'being researched'))
          ],
        _ => const [],
      };
}

/// Ce que le filtre doit savoir de l'arbre affiché.
typedef Around = ({String? Function(Person) lineHead, bool Function(Person) direct, bool Function(Person, Gap) lacks, bool Function(Person, String) named});

class Condition {
  Field field;
  String value;

  /// Nom de la lignée au moment du choix, pour la nommer même absente.
  String? shown;
  Condition(this.field, [this.value = '', this.shown]);

  Map<String, dynamic> toJson() => {'field': field.name, 'value': value, if (shown != null) 'shown': shown};
  static Condition? fromJson(Object? j) {
    if (j is! Map || j['value'] is! String) return null;
    final f = Field.values.where((f) => f.name == j['field']).firstOrNull;
    return f == null ? null : Condition(f, j['value'] as String, j['shown'] is String ? j['shown'] as String : null);
  }

  Condition copy() => Condition(field, value, shown);

  /// « 1700-1800 », « 1700- » ou « -1800 ».
  (int?, int?) get years {
    final m = RegExp(r'^(\d*)-(\d*)$').firstMatch(value);
    return m == null ? (null, null) : (int.tryParse(m[1]!), int.tryParse(m[2]!));
  }

  bool get isEmpty => field.entry == Entry.years ? years == (null, null) : value.trim().isEmpty;

  String get text {
    final v = value.trim(), c = field.choices.where((c) => c.$1 == value).firstOrNull?.$2;
    final (a, b) = years;
    final when = a != null && b != null ? tr('entre $a et $b', 'between $a and $b') : a != null ? tr('après $a', 'after $a') : tr('avant $b', 'before $b');
    return switch (field) {
      Field.surname || Field.given => v,
      Field.ref => tr('référence $v', 'reference $v'),
      Field.place => tr('à $v', 'in $v'),
      Field.bornAt => tr('naissance à $v', 'born in $v'),
      Field.marriedAt => tr('mariage à $v', 'married in $v'),
      Field.diedAt => tr('décès à $v', 'died in $v'),
      Field.job => v,
      Field.born => tr('naissance $when', 'born $when'),
      Field.married => tr('mariage $when', 'married $when'),
      Field.died => tr('décès $when', 'died $when'),
      Field.line => tr('lignée ${shown ?? v}', '${shown ?? v} line'),
      Field.source => tr('source « $v »', 'source “$v”'),
      Field.words => '« $v »',
      _ => c ?? v,
    };
  }

  bool fits(Person p, Around at) {
    final q = fold(value.trim());
    bool has(String? s) => s != null && fold(s).contains(q);
    // Bornes comprises ; une date inconnue ne répond à aucune période.
    bool within(int? y) => y != null && y >= (years.$1 ?? 0) && y <= (years.$2 ?? 9999);
    final own = [p.events, for (final f in p.families) f.events].expand((e) => e);
    return switch (field) {
      Field.surname => has(p.surname) || (q.length > 3 && phonetic(q) == phonetic(p.surname)),
      Field.given => has(p.given),
      Field.ref => at.named(p, value),
      Field.place => own.any((e) => has(e.place)),
      Field.bornAt => has(p.birthPlace),
      Field.marriedAt => p.families.any((f) => has(f.marriage?.place)),
      Field.diedAt => has(p.death?.place ?? p.burial?.place),
      Field.job => p.occupations.any(has),
      Field.born => within(p.birthYear),
      Field.married => p.families.any((f) => within(f.marriage?.date?.year)),
      Field.died => within(p.deathYear),
      Field.sex => p.sex == value,
      Field.line => at.lineHead(p) == value,
      Field.source => p.allCitations.any((c) => has(p.tree.sources[c.sourceId]?.title ?? c.inline)),
      Field.words => has(p.note) || own.any((e) => has(e.note)) || p.allCitations.any((c) => has(c.quote)),
      Field.lacks => Gap.values.any((g) => g.name == value && at.lacks(p, g)),
      Field.being => switch (value) {
          'direct' => at.direct(p),
          'living' => p.maybeLiving,
          'media' => p.media.isNotEmpty || p.allCitations.any((c) => c.hasImage),
          'childless' => p.families.every((f) => f.children.isEmpty),
          'witness' => p.appearances.isNotEmpty,
          'sought' => [p.research, for (final f in p.families) f.research].expand((r) => r).any((r) => r.state.open),
          _ => false,
        },
    };
  }
}

/// Trois listes : toutes, au moins une, aucune.
class Conditions {
  final List<Condition> all, any, none;
  Conditions({List<Condition>? all, List<Condition>? any, List<Condition>? none}) : all = all ?? [], any = any ?? [], none = none ?? [];

  bool get isEmpty => [...all, ...any, ...none].every((c) => c.isEmpty);
  static List<Condition> _full(List<Condition> l) => [for (final c in l) if (!c.isEmpty) c];
  Conditions copy() => Conditions(all: [for (final c in all) c.copy()], any: [for (final c in any) c.copy()], none: [for (final c in none) c.copy()]);

  /// Sans les lignes laissées vides.
  Conditions tidy() => Conditions(all: _full(all), any: _full(any), none: _full(none));

  bool fits(Person p, Around at) {
    final some = _full(any);
    return _full(all).every((c) => c.fits(p, at)) && (some.isEmpty || some.any((c) => c.fits(p, at))) && !_full(none).any((c) => c.fits(p, at));
  }

  String get text {
    final some = _full(any), not = _full(none);
    return [
      ..._full(all).map((c) => c.text),
      if (some.isNotEmpty) some.map((c) => c.text).join(tr(' ou ', ' or ')),
      if (not.isNotEmpty) tr('sauf ${not.map((c) => c.text).join(', ')}', 'except ${not.map((c) => c.text).join(', ')}'),
    ].join(', ');
  }

  Map<String, dynamic> toJson() => {for (final (k, l) in [('all', all), ('any', any), ('none', none)]) k: [for (final c in _full(l)) c.toJson()]};
  static Conditions fromJson(Object? j) {
    List<Condition> read(String k) => j is Map && j[k] is List ? (j[k] as List).map(Condition.fromJson).nonNulls.toList() : [];
    return Conditions(all: read('all'), any: read('any'), none: read('none'));
  }
}
