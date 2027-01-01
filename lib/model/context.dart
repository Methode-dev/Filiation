/// Le contexte historique : événements, et pays dont dépendait un lieu.
library;

import 'dart:convert';
import 'dart:math';

import '../i18n.dart';
import 'travels.dart';
import 'tree.dart';

class Era {
  final String id;

  /// Vrai pour un pays d'appartenance, faux pour un événement.
  final bool country;
  final int from, to;

  /// Codes de lieu : « * », « FR », « 59 », « 59:Solesmes », « BE ».
  final List<String> places;
  final String source;
  final String _title, _text;
  final String? titleEn, textEn;
  const Era({required this.id, this.country = false, required this.from, required this.to, required this.places, this.source = '', required String title, String text = '', this.titleEn, this.textEn})
      : _title = title,
        _text = text;

  String get title => isFrench ? _title : titleEn ?? _title;
  String get text => isFrench ? _text : textEn ?? (titleEn == null ? _text : '');
  String get dates => from == to ? '$from' : '$from-$to';

  /// La même entrée, dont le texte de la langue affichée a été réécrit.
  Era rewrite({required bool country, required int from, required int to, required List<String> places, required String source, required String title, required String text}) {
    final english = !isFrench && titleEn != null;
    return Era(id: id, country: country, from: from, to: to, places: places, source: source, title: english ? _title : title, text: english ? _text : text, //
        titleEn: english ? title : (title == _title ? titleEn : null), textEn: english ? text : (text == _text && title == _title ? textEn : null));
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'type': country ? 'pays' : 'evenement', 'debut': from, 'fin': to, 'titre': _title, if (_text.isNotEmpty) 'texte': _text, 'lieux': places, //
        if (source.isNotEmpty) 'source': source, if (titleEn != null) 'titre_en': titleEn, if (textEn != null && textEn!.isNotEmpty) 'texte_en': textEn,
      };
}

const _format = 'filiation-contexte';
String writeEras(List<Era> l) => const JsonEncoder.withIndent('  ').convert({'format': _format, 'version': 1, 'entrees': [for (final e in l) e.toJson()]});

/// Une adresse qui s'ouvre sans risque dans un navigateur.
bool webSource(String s) {
  final u = Uri.tryParse(s.trim());
  return u != null && (u.isScheme('http') || u.isScheme('https')) && u.host.isNotEmpty;
}

/// Un code de lieu écrit proprement, ou nul s'il n'existe pas.
String? placeCode(String raw, Set<String> zones) {
  final s = raw.trim();
  if (s == '*') return s;
  final cut = s.indexOf(':'), zone = (cut < 0 ? s : s.substring(0, cut)).trim().toUpperCase();
  if (cut < 0) return zones.contains(zone) || zone == 'FR' ? zone : null;
  final town = s.substring(cut + 1).trim();
  return town.isEmpty || zone == 'FR' || !zones.contains(zone) ? null : '$zone:$town';
}

/// Lit un fichier de contexte. À la moindre erreur, la liste est vide et
/// chaque problème est décrit.
(List<Era>, List<String>) readEras(String text, Set<String> zones) {
  final Object? root;
  try {
    root = jsonDecode(text.replaceFirst('\uFEFF', ''));
  } on FormatException {
    return (const [], [tr('Ce fichier n’est pas du JSON valide.', 'This file is not valid JSON.')]);
  }
  if (root is! Map || root['format'] != _format) return (const [], [tr('Ce n’est pas un fichier de contexte : « format » doit valoir « $_format ».', 'Not a context file: “format” must be “$_format”.')]);
  if (root['version'] != 1) return (const [], [tr('Version inconnue : « version » doit valoir 1.', 'Unknown version: “version” must be 1.')]);
  final list = root['entrees'];
  if (list is! List) return (const [], [tr('La liste « entrees » est absente.', 'The “entrees” list is missing.')]);
  final out = <Era>[], errors = <String>[], ids = <String>{};
  for (final (i, r) in list.indexed) {
    final name = r is Map && r['titre'] is String && (r['titre'] as String).trim().isNotEmpty ? ' (${r['titre']})' : '';
    final before = errors.length;
    void bad(String fr, String en) => errors.add('${tr('Entrée', 'Entry')} ${i + 1}$name${tr(' :', ':')} ${tr(fr, en)}');
    if (r is! Map) {
      bad('ce n’est pas un objet.', 'not an object.');
      continue;
    }
    final type = r['type'] ?? 'evenement', from = r['debut'], to = r['fin'] ?? r['debut'];
    if (type != 'evenement' && type != 'pays') bad('« type » doit valoir evenement ou pays.', '“type” must be evenement or pays.');
    if (r['titre'] is! String || (r['titre'] as String).trim().isEmpty) bad('le titre manque.', 'the title is missing.');
    if (from is! int || to is! int) {
      bad('« debut » et « fin » doivent être des années entières.', '“debut” and “fin” must be whole years.');
    } else if (to < from) {
      bad('la fin précède le début.', 'the end comes before the start.');
    }
    final places = <String>[], raw = r['lieux'];
    if (raw is! List || raw.isEmpty) {
      bad('« lieux » doit contenir au moins un code.', '“lieux” must hold at least one code.');
    } else {
      for (final c in raw) {
        final ok = c is String ? placeCode(c, zones) : null;
        ok == null ? bad('lieu inconnu « $c ».', 'unknown place “$c”.') : places.add(ok);
      }
    }
    for (final k in const ['texte', 'titre_en', 'texte_en', 'source']) {
      if (r[k] != null && r[k] is! String) bad('« $k » doit être du texte.', '“$k” must be text.');
    }
    final source = r['source'];
    if (source is String && source.trim().isNotEmpty && !webSource(source)) bad('la source doit commencer par http:// ou https://.', 'the source must start with http:// or https://.');
    final id = r['id'];
    if (id != null && id is! String && id is! int) bad('« id » doit être du texte.', '“id” must be text.');
    final key = '${id ?? ''}'.trim();
    if (key.isNotEmpty && !ids.add(key)) bad('l’identifiant « $key » est déjà pris.', 'the id “$key” is already used.');
    if (errors.length > before) continue;
    out.add(Era(
        id: key, country: type == 'pays', from: from as int, to: to as int, places: places, source: (source as String? ?? '').trim(), //
        title: (r['titre'] as String).trim(), text: (r['texte'] as String? ?? '').trim(), titleEn: (r['titre_en'] as String?)?.trim().nonEmpty, textEn: (r['texte_en'] as String?)?.trim().nonEmpty));
  }
  if (errors.isNotEmpty) return (const [], errors);
  return ([for (final e in out) e.id.isNotEmpty ? e : _named(e, newId({...ids, for (final x in out) x.id}, ids))], const []);
}

Era _named(Era e, String id) => Era(id: id, country: e.country, from: e.from, to: e.to, places: e.places, source: e.source, title: e._title, text: e._text, titleEn: e.titleEn, textEn: e.textEn);

/// Un identifiant libre, aussitôt réservé dans [ids].
String newId(Iterable<String> used, [Set<String>? ids]) {
  final rnd = Random();
  while (true) {
    final id = 'x${rnd.nextInt(1 << 32).toRadixString(36)}';
    if (used.contains(id) || (ids?.contains(id) ?? false)) continue;
    ids?.add(id);
    return id;
  }
}

/// Ajoute [more] à [mine] ; à identifiant égal, la nouvelle entrée remplace l'ancienne.
List<Era> mergeEras(List<Era> mine, List<Era> more) {
  final by = {for (final e in more) e.id: e};
  return [for (final e in mine) by.remove(e.id) ?? e, ...by.values];
}

/// Un événement vécu : l'année où la personne était au bon endroit.
typedef Lived = ({Era era, int year, Presence at});

class History {
  final List<Era> eras;

  /// Codes des départements français.
  final bool Function(String zone) french;
  History(this.eras, this.french);

  final Map<(Spot, int), Era?> _country = {};

  static bool _named(String code, Spot s) {
    final cut = code.indexOf(':');
    if (cut < 0) return code == s.zone;
    return code.substring(0, cut) == s.zone && fold(code.substring(cut + 1)) == fold(s.name);
  }

  /// Le pays dont dépendait [s] : ce qui est dit de la commune l'emporte.
  Era? countryAt(Spot s, int year) => _country.putIfAbsent((s, year), () {
        Era? best;
        var rank = 0;
        for (final e in eras) {
          if (!e.country || year < e.from || year > e.to) continue;
          for (final c in e.places) {
            final k = c.contains(':') ? 2 : 1;
            if (k > rank && (c == '*' || _named(c, s) || (c == 'FR' && french(s.zone)))) (best, rank) = (e, k);
          }
        }
        return best;
      });

  bool touches(Era e, Spot s, int year) =>
      year >= e.from && year <= e.to && e.places.any((c) => c == '*' || _named(c, s) || (c == 'FR' && french(s.zone) && countryAt(s, year) == null));

  /// Événements de l'année, avec le nombre de personnes sur place.
  List<(Era, int)> of(int year, Iterable<Spot> where) {
    final n = <Spot, int>{};
    for (final s in where) {
      n[s] = (n[s] ?? 0) + 1;
    }
    return [
      for (final e in eras)
        if (!e.country && year >= e.from && year <= e.to) (e, n.entries.fold(0, (a, x) => a + (touches(e, x.key, year) ? x.value : 0)))
    ]..sort((a, b) => a.$2 != b.$2 ? b.$2 - a.$2 : (a.$1.to - a.$1.from) - (b.$1.to - b.$1.from));
  }

  /// Ce qui s'est passé là où vivait [p], avec l'année la plus sûre.
  List<Lived> lived(Travels t, Person p, int span) {
    final life = t.range(p, span);
    if (life == null) return const [];
    final out = <Lived>[];
    for (final e in eras) {
      if (e.country) continue;
      Lived? best;
      for (var y = max(e.from, life.$1); y <= min(e.to, life.$2); y++) {
        final w = t.at(p, y, span);
        if (w == null || !touches(e, w.spot, y)) continue;
        if (best == null || (best.at.sure == Sure.unknown && w.sure != Sure.unknown)) best = (era: e, year: y, at: w);
        if (best.at.sure != Sure.unknown) break;
      }
      if (best != null) out.add(best);
    }
    return out..sort((a, b) => a.era.from != b.era.from ? a.era.from - b.era.from : a.era.to - b.era.to);
  }
}
