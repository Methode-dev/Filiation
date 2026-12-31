/// Les thèmes : une palette courte, dont toutes les couleurs de l'écran découlent.
///
/// Chaque thème respecte les WCAG 2.1 niveau AA : 4,5 pour les textes, 3 pour
/// les traits et les icônes. Un thème importé est corrigé s'il n'y arrive pas.
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter/painting.dart';

import '../i18n.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + .05) / (min(x, y) + .05);
}

const _black = Color(0xFF000000), _white = Color(0xFFFFFFFF);
Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

Color? _legible(Color c, List<Color> on, double least) => _nearest(c, (x) => on.every((b) => contrast(x, b) >= least));

/// La couleur la plus proche de [c] qui convient.
Color? _nearest(Color c, bool Function(Color) ok) {
  if (ok(c)) return c;
  for (var i = 1; i <= 50; i++) {
    for (final end in [_white, _black]) {
      // Arrondi à 8 bits, comme à l'écran et dans le fichier.
      final x = Color(_mix(c, end, i / 50).toARGB32());
      if (ok(x)) return x;
    }
  }
  return null;
}

extension on Color {
  int toARGB32() => (((a * 255).round() & 0xFF) << 24) | (((r * 255).round() & 0xFF) << 16) | (((g * 255).round() & 0xFF) << 8) | ((b * 255).round() & 0xFF);
}

String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

const _wools = [Color(0xFFC88D0C), Color(0xFF3F96D8), Color(0xFFD96A93), Color(0xFF5F9F35), Color(0xFF9A80E6), Color(0xFFB86F35)];

class Look {
  final String id, name;
  final Color ground, panel, text, text2, accent, accentText, neutral, trunk;
  final List<Color> lines;
  final bool texture;

  /// Ce qui a dû être corrigé pour rester lisible, vide si tout convenait.
  final List<String> fixes;
  final bool custom;

  Look._(this.id, this.name, this.ground, this.panel, this.text, this.text2, this.accent, this.accentText, this.neutral, this.trunk, this.lines, this.texture, this.fixes, this.custom);

  factory Look(String id, String name, Color ground, Color panel, Color text, Color accent,
      {Color? text2, Color? accentText, Color? neutral, Color? trunk, List<Color>? lines, bool texture = true, bool custom = false}) {
    final fixes = <String>[];
    Color keep(String key, Color? given, Color fallback, bool Function(Color) ok) {
      final c = _nearest(given ?? fallback, ok);
      if (c == null) throw FormatException(tr('Aucun texte n’est lisible à la fois sur « fond » et « panneau ». Rendez-les tous deux nettement clairs, ou nettement sombres.', 'No text is readable on both “fond” and “panneau”. Make them both clearly light, or both clearly dark.'));
      if (given != null && c != given) fixes.add('$key : ${_hex(given)} → ${_hex(c)}');
      return c;
    }

    Color check(String key, Color? given, Color fallback, List<Color> on, double least) => keep(key, given, fallback, (x) => on.every((b) => contrast(x, b) >= least));

    // Le texte se pose aussi sur les boutons, teintés par lui-même.
    final t = keep('texte', text, text, (x) => [panel, ground, _mix(panel, x, .11), _mix(ground, x, .05)].every((b) => contrast(x, b) >= 4.5));
    final both = [panel, ground], written = [...both, _mix(panel, t, .11), _mix(ground, t, .05)];
    return Look._(
        id, name, ground, panel, t,
        check('texteSecondaire', text2, _mix(t, panel, .3), written, 4.5),
        keep('accent', accent, accent, (x) => contrast(x, panel) >= 4.5 && written.every((b) => contrast(x, b) >= 3)),
        check('accentTexte', accentText, accent, written, 4.5),
        check('neutre', neutral, _mix(t, ground, .42), both, 3),
        check('tronc', trunk, _mix(t, ground, .14), both, 3),
        [for (var i = 0; i < 6; i++) check('lignees[$i]', lines?[i], _wools[i], both, 3)],
        texture, fixes, custom);
  }

  bool get dark => ground.computeLuminance() < .18;

  // ------------------------------------------------------ couleurs déduites

  late final Color inkDim = _legible(_mix(panel, text, .32), [text], 4.5)!;
  late final Color accentInk = _legible(accent, [text], 4.5)!;
  late final Color banner = _mix(ground, text, .05);
  late final Color land = _mix(ground, neutral, .2);
  late final Color shadow = dark ? _mix(ground, _black, .8) : _black;
  double get shade => dark ? 1 : .35;

  /// Le texte le plus lisible sur une couleur quelconque, dans les tons du thème si possible.
  Color on(Color background) {
    double c(Color x) => contrast(x, background);
    final best = c(panel) >= c(text) ? panel : text;
    return c(best) >= 4.5 ? best : c(_black) >= c(_white) ? _black : _white;
  }

  // --------------------------------------------------------------- fichier

  static const _help = [
    'Couleurs au format #RRVVBB. Seuls nom, fond, panneau, texte et accent sont obligatoires : le reste est calculé si vous le retirez.',
    'fond : derrière les arbres et la carte. panneau : colonne de gauche, fenêtres et texte posé sur les boutons clairs.',
    'accent : fil rouge, icônes, personne choisie. accentTexte : la même idée, pour du texte. neutre : personnes hors lignée. tronc : fil commun aux lignées.',
    'lignees : six couleurs, une par lignée. texture : true pour le tissu en fond, false pour un aplat.',
    'Contraste demandé (WCAG AA) : 4,5 pour les textes et l’accent, 3 pour les lignées, neutre et tronc. À l’import, une couleur trop faible est ajustée et Filiation vous dit laquelle.',
    'English: only nom (name), fond (background), panneau (panel), texte (text) and accent are required. Colours that lack contrast are adjusted on import.',
  ];

  String toJson({String? as}) => '${const JsonEncoder.withIndent('  ').convert({
            '_aide': _help,
            'nom': as ?? name,
            'fond': _hex(ground), 'panneau': _hex(panel), 'texte': _hex(text), 'accent': _hex(accent), //
            'texteSecondaire': _hex(text2), 'accentTexte': _hex(accentText), 'neutre': _hex(neutral), 'tronc': _hex(trunk),
            'lignees': [for (final c in lines) _hex(c)],
            'texture': texture,
          })}\n';

  /// Lit un thème. Le message d'erreur nomme la ligne à reprendre.
  factory Look.parse(String source, String id) {
    Object? j;
    try {
      j = jsonDecode(source.replaceFirst('\uFEFF', ''));
    } on FormatException catch (e) {
      final at = e.offset == null ? '' : tr(', ligne ${'\n'.allMatches(source.substring(0, min(e.offset!, source.length))).length + 1}', ', line ${'\n'.allMatches(source.substring(0, min(e.offset!, source.length))).length + 1}');
      throw FormatException(tr('Ce fichier n’est pas un JSON valide$at. Une virgule ou un guillemet manque peut-être.', 'This file is not valid JSON$at. A comma or quote may be missing.'));
    }
    if (j is! Map) throw FormatException(tr('Ce fichier ne contient pas un thème.', 'This file does not contain a theme.'));
    Color? colour(String key, Object? v) {
      if (v == null) return null;
      final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch('$v'.trim());
      if (m == null) throw FormatException(tr('« $key » doit être une couleur comme #0D2F2D, pas « $v ».', '“$key” must be a colour such as #0D2F2D, not “$v”.'));
      return Color(0xFF000000 | int.parse(m[1]!, radix: 16));
    }

    Color need(String key) => colour(key, (j as Map)[key]) ?? (throw FormatException(tr('La couleur « $key » manque.', 'The colour “$key” is missing.')));
    final name = '${j['nom'] ?? ''}'.trim();
    if (name.isEmpty) throw FormatException(tr('Le thème n’a pas de « nom ».', 'The theme has no “nom” (name).'));
    final l = j['lignees'];
    if (l != null && (l is! List || l.length != 6)) throw FormatException(tr('« lignees » doit contenir six couleurs.', '“lignees” must hold six colours.'));
    final texture = j['texture'] ?? true;
    if (texture is! bool) throw FormatException(tr('« texture » doit valoir true ou false.', '“texture” must be true or false.'));
    return Look(id, name.length > 40 ? name.substring(0, 40) : name, need('fond'), need('panneau'), need('texte'), need('accent'),
        text2: colour('texteSecondaire', j['texteSecondaire']), accentText: colour('accentTexte', j['accentTexte']),
        neutral: colour('neutre', j['neutre']), trunk: colour('tronc', j['tronc']), //
        lines: l == null ? null : [for (var i = 0; i < 6; i++) colour('lignees[$i]', (l as List)[i]) ?? (throw FormatException(tr('« lignees » a une couleur vide.', '“lignees” has an empty colour.')))],
        texture: texture, custom: true);
  }
}

/// Celui des nouveaux utilisateurs.
Look get defaultLook => builtInLooks.firstWhere((l) => l.id == 'lin');

/// Les thèmes fournis. Le premier est celui d'origine.
List<Look> get builtInLooks => _builtIn ??= [
      Look('fil', 'Laine', const Color(0xFF0D2F2D), const Color(0xFF092422), const Color(0xFFF3EFE4), const Color(0xFFFF4B33),
          text2: const Color(0xFFA9BDB4), accentText: const Color(0xFFFF7F6B), neutral: const Color(0xFF8EA39A), trunk: const Color(0xFFD9D3C1), lines: _wools),
      Look('lin', 'Lin', const Color(0xFFF1ECE0), const Color(0xFFFBF8F1), const Color(0xFF1F2B29), const Color(0xFFB3280F),
          lines: const [Color(0xFF946200), Color(0xFF1F6FAE), Color(0xFFB03A6A), Color(0xFF437A1F), Color(0xFF6A4FC4), Color(0xFF94501C)]),
      Look('nuit', 'Nuit', const Color(0xFF1A1D24), const Color(0xFF12141A), const Color(0xFFECEDF1), const Color(0xFFFF9457),
          lines: const [Color(0xFFD9A528), Color(0xFF5AA9E6), Color(0xFFE57FA5), Color(0xFF79B851), Color(0xFFAB95F0), Color(0xFFCB8650)]),
      Look('bordeaux', 'Bordeaux', const Color(0xFF3A1420), const Color(0xFF2A0D16), const Color(0xFFF8EBE4), const Color(0xFFF2B441),
          lines: const [Color(0xFFE08A3C), Color(0xFF6FB1DE), Color(0xFFEE8FB0), Color(0xFF8DBB5C), Color(0xFFB7A0F2), Color(0xFFC9A27C)]),
      Look('sepia', 'Sépia', const Color(0xFFEBDDC3), const Color(0xFFF6ECD9), const Color(0xFF36230F), const Color(0xFF8F2F10),
          lines: const [Color(0xFF7E5600), Color(0xFF2A648F), Color(0xFF9B3560), Color(0xFF446B22), Color(0xFF654BA6), Color(0xFF8A4A1A)]),
      // Aplat noir, et des teintes que les daltoniens séparent (d'après Okabe et Ito).
      Look('contraste', 'Contraste élevé', const Color(0xFF000000), const Color(0xFF000000), const Color(0xFFFFFFFF), const Color(0xFFFFD60A),
          text2: const Color(0xFFD6D6D6), neutral: const Color(0xFFA8A8A8), trunk: const Color(0xFFFFFFFF), texture: false,
          lines: const [Color(0xFFE69F00), Color(0xFF56B4E9), Color(0xFFCC79A7), Color(0xFF00B383), Color(0xFFF0E442), Color(0xFFF07030)]),
    ];
List<Look>? _builtIn;

String lookName(Look l) => l.custom
    ? l.name
    : switch (l.id) { 'fil' => tr('Laine', 'Wool'), 'lin' => tr('Lin', 'Linen'), 'nuit' => tr('Nuit', 'Night'), 'sepia' => tr('Sépia', 'Sepia'), 'contraste' => tr('Contraste élevé', 'High contrast'), _ => l.name };
