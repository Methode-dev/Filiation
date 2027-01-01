/// Situe les lieux sans connexion : communes françaises et villes du monde.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

import '../i18n.dart';
import 'tree.dart';

class Town {
  final String name, area, country; // area : département
  final double lat, lon;
  final int population;
  Town(this.name, this.area, this.lat, this.lon, this.population, this.country);
}

String _norm(String s) => fold(s)
    .replaceAll(RegExp(r"[-'’.]"), ' ')
    .replaceAll(RegExp(r'\bst\b'), 'saint')
    .replaceAll(RegExp(r'\bste\b'), 'sainte')
    .replaceAll(RegExp(r'\s*\(.*?\)|\b\d+(er|e|eme)\b( arrondissement)?'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

const _countries = {
  'france': 'FR', 'belgique': 'BE', 'belgium': 'BE', 'suisse': 'CH', 'switzerland': 'CH', 'allemagne': 'DE', //
  'germany': 'DE', 'italie': 'IT', 'italy': 'IT', 'espagne': 'ES', 'spain': 'ES', 'portugal': 'PT',
  'royaume uni': 'GB', 'angleterre': 'GB', 'england': 'GB', 'united kingdom': 'GB', 'ecosse': 'GB',
  'irlande': 'IE', 'ireland': 'IE', 'pays bas': 'NL', 'netherlands': 'NL', 'luxembourg': 'LU',
  'pologne': 'PL', 'poland': 'PL', 'etats unis': 'US', 'usa': 'US', 'united states': 'US', 'canada': 'CA',
  'quebec': 'CA', 'algerie': 'DZ', 'maroc': 'MA', 'tunisie': 'TN', 'autriche': 'AT', 'austria': 'AT',
  'russie': 'RU', 'ukraine': 'UA', 'roumanie': 'RO', 'hongrie': 'HU', 'grece': 'GR', 'turquie': 'TR',
  'vietnam': 'VN', 'senegal': 'SN', 'madagascar': 'MG', 'argentine': 'AR', 'bresil': 'BR', 'liban': 'LB',
};

class Gazetteer {
  final Map<String, List<Town>> _byName;
  final Map<String, String> _areas; // nom de département → code
  final Map<String, Town?> _memo = {};
  Gazetteer._(this._byName, this._areas);

  static Future<Gazetteer> load() async {
    final gz = (await rootBundle.load('assets/geo/lieux.tsv.gz')).buffer.asUint8List();
    final deps = await rootBundle.loadString('assets/geo/departements.tsv');
    return Isolate.run(() => parse(gz, deps));
  }

  static Gazetteer parse(List<int> gz, String deps) {
    final m = <String, List<Town>>{};
    for (final line in const LineSplitter().convert(utf8.decode(gzip.decode(gz)))) {
      final c = line.split('\t');
      (m[_norm(c[0])] ??= [])
          .add(Town(c[0], c[1], double.parse(c[2]), double.parse(c[3]), int.parse(c[4]), c[5]));
    }
    final areas = <String, String>{};
    for (final line in const LineSplitter().convert(deps)) {
      final c = line.split('\t');
      areas[_norm(c[1])] = c[0];
      areas[c[0].toLowerCase()] = c[0];
    }
    return Gazetteer._(m, areas);
  }

  /// Codes des départements français, puis ceux des pays connus.
  late final Set<String> departments = _areas.values.toSet();
  late final Set<String> zones = {...departments, ..._countries.values};

  Town? locate(String place) => _memo.putIfAbsent(place, () => _find(place));

  Town? _find(String place) {
    final parts = place.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return null;
    String? area, country;
    for (final raw in parts) {
      final p = _norm(raw);
      final inParens = RegExp(r'\((\w{2,3})\)').firstMatch(raw)?[1]?.toLowerCase();
      if (inParens != null) area ??= _areas[inParens];
      if (identical(raw, parts.first)) continue;
      area ??= _areas[p] ?? (RegExp(r'^\d{5}$').hasMatch(p) ? _areas[p.startsWith('97') ? p.substring(0, 3) : p.substring(0, 2)] : null);
      country ??= _countries[p];
    }
    // Un hameau ou une rue précède parfois la commune.
    for (final part in parts) {
      final towns = _byName[_norm(part)];
      if (towns == null) continue;
      final fit = [
        for (final t in towns)
          if ((area == null || t.area == area) && (country == null || t.country == country)) t
      ];
      if (fit.isEmpty) continue;
      return fit.reduce((a, b) => _rank(b) > _rank(a) ? b : a);
    }
    return area == null ? null : _nearName(_norm(parts.first), area);
  }

  /// « Solutré, 71 » pour Solutré-Pouilly, « Lille Saint Maurice, 59 » pour Lille :
  /// seulement si une seule commune du département convient.
  Town? _nearName(String name, String area) {
    if (name.length < 5) return null;
    final longer = <Town>{};
    Town? inside;
    for (final e in _byName.entries) {
      final starts = e.key.startsWith('$name '), within = e.key.length > 3 && name.startsWith('${e.key} ');
      if (!starts && !within) continue;
      for (final t in e.value.where((t) => t.area == area)) {
        if (starts) longer.add(t);
        if (within && (inside == null || t.name.length > inside.name.length)) inside = t;
      }
    }
    return longer.length == 1 ? longer.first : (longer.isEmpty ? inside : null);
  }

  /// Sans autre indice, une commune française passe avant son homonyme lointain.
  static double _rank(Town t) => (t.population + 500.0) * (t.country == 'FR' ? 20 : t.country == 'BE' || t.country == 'CH' ? 4 : 1);

  List<Town> suggest(String text) {
    final q = _norm(text);
    if (q.length < 2) return const [];
    final out = <Town>[];
    for (final e in _byName.entries) {
      if (e.key.startsWith(q)) out.addAll(e.value);
    }
    double r(Town t) => _rank(t) * (_norm(t.name) == q ? 1e6 : 1);
    out.sort((a, b) => r(b).compareTo(r(a)));
    return out.take(8).toList();
  }
}

/// Coordonnées écrites dans le fichier (`PLAC / MAP / LATI, LONG`).
(double, double)? mapOf(Event e) {
  final m = e.node.child('PLAC')?.child('MAP');
  double? read(String? s) {
    if (s == null) return null;
    final v = double.tryParse(s.replaceAll(RegExp('[NSEW]'), ''));
    return v == null ? null : (s.contains(RegExp('[SW]')) ? -v : v);
  }

  final lat = read(m?.text('LATI')), lon = read(m?.text('LONG'));
  return lat == null || lon == null ? null : (lat, lon);
}
