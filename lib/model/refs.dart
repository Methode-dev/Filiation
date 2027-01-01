/// Les références lisibles des personnes : « ID_LAV_012 », trois lettres du nom
/// puis un numéro. Elles s'écrivent dans le fichier (REFN) à la première
/// modification et ne changent plus ensuite, même si le nom est corrigé.
library;

import '../i18n.dart';
import 'tree.dart';

final _form = RegExp(r'^ID_([A-Z]{3})_(\d{3,})$');
bool isPersonRef(String s) => _form.hasMatch(s);

/// Trois lettres du nom, sans la particule « de ».
String trigram(String surname) {
  final words = fold(surname).split(RegExp('[^a-z]+')).where((w) => w.isNotEmpty).toList();
  while (words.length > 1 && const {'de', 'du', 'des', 'd'}.contains(words.first)) {
    words.removeAt(0);
  }
  final s = words.join().toUpperCase();
  return (s.length > 3 ? s.substring(0, 3) : s).padRight(3, 'X');
}

/// Ce que l'utilisateur tape : « id_lav_12 », « LAV-012 » ou « lav 12 ».
String? readPersonRef(String q) {
  final m = RegExp(r'^(?:id[\s_-]*)?([a-z]{3})[\s_-]*0*(\d{1,7})$').firstMatch(fold(q.trim()));
  return m == null ? null : 'ID_${m[1]!.toUpperCase()}_${m[2]!.padLeft(3, '0')}';
}

class Refs {
  /// Fiche → référence, et référence → fiche. Après une fusion, l'ancienne
  /// référence mène encore à la fiche gardée.
  final Map<String, String> of = {}, owner = {};

  /// Celles qui ne sont pas encore dans le fichier.
  final Map<String, String> unwritten = {};

  /// Dans l'ordre du fichier : une fiche ajoutée ou importée vient après, et ne
  /// prend jamais la référence d'une autre.
  Refs(FamilyTree t) {
    final last = <String, int>{};
    for (final p in t.persons.values) {
      for (final n in p.node.all('REFN')) {
        final v = n.value.trim(), m = _form.firstMatch(v);
        if (m == null || owner.containsKey(v)) continue;
        owner[v] = p.id;
        of[p.id] ??= v;
        final i = int.parse(m[2]!);
        if (i > (last[m[1]!] ?? 0)) last[m[1]!] = i;
      }
    }
    for (final p in t.persons.values) {
      if (of.containsKey(p.id)) continue;
      final k = trigram(p.surname), i = last[k] = (last[k] ?? 0) + 1, v = 'ID_${k}_${'$i'.padLeft(3, '0')}';
      unwritten[p.id] = of[p.id] = v;
      owner[v] = p.id;
    }
  }

  /// Écrit celles qui manquent, à la fin des fiches : rien ne change de place.
  void write(TreeEdit e) {
    for (final MapEntry(key: id, value: v) in unwritten.entries) {
      final r = e.rec(id), copied = r.all('REFN').where((n) => isPersonRef(n.value.trim())).firstOrNull;
      copied == null ? r.add('REFN', v).add('TYPE', 'Filiation') : copied.value = v;
    }
  }

  /// Les fiches dont la référence est, ou commence par, ce qui est tapé.
  List<String> find(String q) {
    final exact = owner[readPersonRef(q)];
    if (exact != null) return [exact];
    final s = fold(q.trim()).toUpperCase().replaceAll(RegExp(r'[\s-]+'), '_');
    if (!RegExp(r'^ID_[A-Z]').hasMatch(s)) return const [];
    return {for (final v in owner.keys.where((v) => v.startsWith(s)).toList()..sort()) owner[v]!}.toList();
  }

  /// Une ou plusieurs références, séparées par des virgules : les fiches
  /// désignées. Nul si le texte n'en est pas. Avec [bare], « LAV » suffit pour
  /// toutes les références qui commencent ainsi.
  Set<String>? among(String text, {bool bare = false}) {
    final parts = text.split(RegExp('[,;]')).map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
    final out = <String>{};
    for (final x in parts) {
      final short = bare && RegExp(r'^[a-z]{1,3}$').hasMatch(fold(x));
      if (!short && readPersonRef(x) == null && !RegExp(r'^id[\s_-]+[a-z]').hasMatch(fold(x))) return null;
      out.addAll(find(short ? 'ID_$x' : x));
    }
    return parts.isEmpty ? null : out;
  }
}
