/// Dates GEDCOM : lecture, affichage en clair et saisie libre
/// (« vers 1850 », « 12/03/1874 », « 3 brumaire an XII »).
library;

import '../i18n.dart';

const _gm = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
const _fm = [
  'VEND', 'BRUM', 'FRIM', 'NIVO', 'PLUV', 'VENT', 'GERM', 'FLOR', 'PRAI', 'MESS', 'THER', 'FRUC', 'COMP' //
];
const _frMonths = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin', //
  'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'
];
const _enMonths = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December'
];
const _republican = [
  'vendémiaire', 'brumaire', 'frimaire', 'nivôse', 'pluviôse', 'ventôse', 'germinal', //
  'floréal', 'prairial', 'messidor', 'thermidor', 'fructidor', 'jour complémentaire'
];

enum Calendar { gregorian, julian, french }

/// Un jour, éventuellement incomplet.
class DayDate {
  final int year;
  final int month; // 0 si inconnu
  final int day; // 0 si inconnu
  final Calendar calendar;
  const DayDate(this.year, [this.month = 0, this.day = 0, this.calendar = Calendar.gregorian]);

  /// Le même jour en grégorien. Une date julienne garde son année d'usage.
  DayDate get gregorian {
    if (calendar != Calendar.french) return this;
    // L'an I commence le 22 septembre 1792.
    if (month == 0) return DayDate(year + 1792);
    // Années sextiles pendant l'usage du calendrier : III, VII et XI.
    final leaps = (year > 3 ? 1 : 0) + (year > 7 ? 1 : 0) + (year > 11 ? 1 : 0);
    final d = DateTime.utc(1792, 9, 22).add(Duration(
        days: (year - 1) * 365 + leaps + (month - 1) * 30 + (day == 0 ? 0 : day - 1)));
    return DayDate(d.year, d.month, day == 0 ? 0 : d.day);
  }

  /// Rang approché en jours, pour trier et comparer.
  double get ordinal {
    final g = gregorian;
    return g.year + (g.month == 0 ? 0.5 : (g.month - 1) / 12 + (g.day == 0 ? 0.04 : g.day / 372));
  }

  String get gedcom {
    final m = month == 0 ? '' : '${calendar == Calendar.french ? _fm[month - 1] : _gm[month - 1]} ';
    final d = day == 0 || month == 0 ? '' : '$day ';
    final esc = switch (calendar) {
      Calendar.french => '@#DFRENCH R@ ',
      Calendar.julian => '@#DJULIAN@ ',
      _ => ''
    };
    return '$esc$d$m$year';
  }

  String get label {
    if (calendar == Calendar.french) {
      final d = day == 0 ? '' : '${day == 1 ? '1er' : day} ';
      final m = month == 0 ? '' : '${_republican[month - 1]} ';
      final g = gregorian;
      return '$d${m}an ${roman(year)}${month == 0 ? '' : ' (${g.label})'}';
    }
    if (month == 0) return '$year';
    if (!isFrench) return '${day == 0 ? '' : '$day '}${_enMonths[month - 1]} $year';
    return '${day == 0 ? '' : day == 1 ? '1er ' : '$day '}${_frMonths[month - 1]} $year';
  }
}

String roman(int n) {
  const v = [10, 9, 5, 4, 1], s = ['X', 'IX', 'V', 'IV', 'I'];
  final b = StringBuffer();
  for (var i = 0; i < v.length; i++) {
    while (n >= v[i]) {
      b.write(s[i]);
      n -= v[i];
    }
  }
  return b.toString();
}

int? _fromRoman(String s) {
  const v = {'i': 1, 'v': 5, 'x': 10};
  var total = 0, last = 0;
  for (final c in s.toLowerCase().split('').reversed) {
    final n = v[c];
    if (n == null) return null;
    total += n < last ? -n : n;
    if (n > last) last = n;
  }
  return total == 0 ? null : total;
}

class GedDate {
  /// '', ABT, CAL, EST, BEF, AFT, BET, FROM, TO, FROMTO, INT
  final String qualifier;
  final DayDate? first;
  final DayDate? second;
  final String raw;
  const GedDate(this.qualifier, this.first, this.second, this.raw);

  int? get year => first?.gregorian.year;
  double? get ordinal => first?.ordinal;
  bool get exact => qualifier.isEmpty && first != null && first!.day > 0;

  String get gedcom => switch (qualifier) {
        _ when first == null => raw,
        'BET' => 'BET ${first!.gedcom} AND ${second!.gedcom}',
        'FROMTO' => 'FROM ${first!.gedcom} TO ${second!.gedcom}',
        '' => first!.gedcom,
        _ => '$qualifier ${first!.gedcom}'
      };

  String get label {
    if (first == null) return raw.replaceAll(RegExp(r'^\(|\)$'), '');
    final a = first!.label;
    final onDay = first!.day > 0;
    return switch (qualifier) {
      'ABT' => tr('vers $a', 'about $a'),
      'CAL' => tr('$a (calculé)', '$a (calculated)'),
      'EST' => tr('$a (estimé)', '$a (estimated)'),
      'INT' => tr('$a (interprété)', '$a (interpreted)'),
      'BEF' => tr(onDay ? 'avant le $a' : 'avant $a', 'before $a'),
      'AFT' => tr(onDay ? 'après le $a' : 'après $a', 'after $a'),
      'FROM' => tr(onDay ? 'à partir du $a' : 'à partir de $a', 'from $a'),
      'TO' => tr(onDay ? 'jusqu’au $a' : 'jusqu’à $a', 'until $a'),
      'BET' => tr('entre $a et ${second!.label}', 'between $a and ${second!.label}'),
      'FROMTO' => tr('de $a à ${second!.label}', 'from $a to ${second!.label}'),
      _ => a
    };
  }

  /// « v. 1850 », « < 1900 » : pour les étiquettes de l'arbre.
  String get short {
    final y = year;
    if (y == null) return '';
    return switch (qualifier) {
      'ABT' || 'CAL' || 'EST' || 'INT' => 'ca $y',
      'BET' || 'FROMTO' => '$y/${second!.gregorian.year}',
      'BEF' || 'TO' => '<$y',
      'AFT' || 'FROM' => '>$y',
      _ => '$y'
    };
  }

  static GedDate? parse(String? value) {
    final raw = value?.trim() ?? '';
    if (raw.isEmpty) return null;
    final s = raw.toUpperCase();
    GedDate one(String q, String rest) => GedDate(q, _day(rest), null, raw);
    RegExpMatch? m;
    if ((m = RegExp(r'^BET\.? (.+) AND (.+)$').firstMatch(s)) != null) {
      final a = _day(m![1]!), b = _day(m[2]!);
      return a == null || b == null ? GedDate('', a, null, raw) : GedDate('BET', a, b, raw);
    }
    if ((m = RegExp(r'^FROM (.+) TO (.+)$').firstMatch(s)) != null) {
      final a = _day(m![1]!), b = _day(m[2]!);
      return a == null || b == null ? GedDate('', a, null, raw) : GedDate('FROMTO', a, b, raw);
    }
    if ((m = RegExp(r'^(ABT|CAL|EST|BEF|AFT|FROM|TO|INT)\.? (.+)$').firstMatch(s)) != null) {
      return one(m![1]!, m[2]!.replaceAll(RegExp(r'\s*\(.*\)$'), ''));
    }
    return one('', s);
  }

  static DayDate? _day(String s) {
    var cal = Calendar.gregorian;
    s = s.trim();
    final esc = RegExp(r'^@#D([A-Z ]+)@\s*').firstMatch(s);
    if (esc != null) {
      if (esc[1]!.startsWith('FRENCH')) cal = Calendar.french;
      if (esc[1]!.startsWith('JULIAN')) cal = Calendar.julian;
      s = s.substring(esc.end);
    } else if (s.startsWith('FRENCH_R ')) {
      cal = Calendar.french;
      s = s.substring(9);
    } else if (s.startsWith('JULIAN ')) {
      cal = Calendar.julian;
      s = s.substring(7);
    } else if (s.startsWith('GREGORIAN ')) {
      s = s.substring(10);
    }
    final m = RegExp(r'^(?:(?:(\d{1,2}) )?([A-Z]{3,4}) )?(\d{1,4})(?:/\d{1,4})?$').firstMatch(s);
    if (m == null) return null;
    var month = 0;
    if (m[2] != null) {
      month = (cal == Calendar.french ? _fm : _gm).indexOf(m[2]!) + 1;
      if (month == 0 && cal == Calendar.gregorian) {
        month = _fm.indexOf(m[2]!) + 1;
        if (month > 0) cal = Calendar.french;
      }
      if (month == 0) return null;
    }
    return DayDate(int.parse(m[3]!), month, int.parse(m[1] ?? '0'), cal);
  }

  /// Interprète ce qu'une personne taperait. Null si c'est incompréhensible.
  static GedDate? fromInput(String input) {
    var s = fold(input).trim().replaceAll(RegExp(r'\s+'), ' ');
    if (s.isEmpty) return null;
    GedDate? pair(String q, String a, String b) {
      final x = _inputDay(a), y = _inputDay(b);
      return x == null || y == null ? null : GedDate(q, x, y, input.trim());
    }

    RegExpMatch? m;
    if ((m = RegExp(r'^(?:entre|between) (?:le )?(.+) (?:et|and) (?:le )?(.+)$').firstMatch(s)) != null) {
      return pair('BET', m![1]!, m[2]!);
    }
    if ((m = RegExp(r'^(?:de|du|from) (.+) (?:a|au|to) (.+)$').firstMatch(s)) != null) {
      return pair('FROMTO', m![1]!, m[2]!);
    }
    const words = {
      'ABT': r'^(?:vers|env\.?|environ|circa|ca\.?|c\.|v\.|about|abt|~) ?(?:le |l.)?',
      'BEF': r'^(?:avant|av\.?|before|bef|<) ?(?:le )?',
      'AFT': r'^(?:apres|ap\.?|after|aft|>) ?(?:le )?',
      'FROM': r'^(?:a partir de|a partir du|depuis|since) (?:le )?',
      'TO': r"^(?:jusqu.au|jusqu.en|jusqu.a|until) (?:le )?",
    };
    for (final e in words.entries) {
      final w = RegExp(e.value).firstMatch(s);
      if (w == null) continue;
      final d = _inputDay(s.substring(w.end));
      // « av » ouvre aussi « avril » : sans date derrière, on continue.
      if (d != null) return GedDate(e.key, d, null, input.trim());
    }
    final d = _inputDay(s);
    if (d != null) return GedDate('', d, null, input.trim());
    final g = parse(input);
    return g?.first == null ? null : g;
  }

  static DayDate? _inputDay(String s) {
    s = s.trim().replaceAll(RegExp(r'^(le|en) '), '');
    RegExpMatch? m;
    DayDate? valid(int y, int mo, int d) {
      if (mo < 0 || mo > 12 || d < 0) return null;
      if (d > 0 && mo > 0 && d > DateTime.utc(y, mo + 1, 0).day) return null;
      return DayDate(y, mo, d);
    }

    if ((m = RegExp(r'^\d{3,4}$').firstMatch(s)) != null) return DayDate(int.parse(s));
    if ((m = RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{3,4})$').firstMatch(s)) != null) {
      return valid(int.parse(m![3]!), int.parse(m[2]!), int.parse(m[1]!));
    }
    if ((m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(s)) != null) {
      return valid(int.parse(m![1]!), int.parse(m[2]!), int.parse(m[3]!));
    }
    if ((m = RegExp(r'^(\d{1,2})[/.](\d{4})$').firstMatch(s)) != null) {
      return valid(int.parse(m![2]!), int.parse(m[1]!), 0);
    }
    if ((m = RegExp(r'^an ([ivx]+|\d{1,2})$').firstMatch(s)) != null) {
      final y = int.tryParse(m![1]!) ?? _fromRoman(m[1]!);
      return y == null ? null : DayDate(y, 0, 0, Calendar.french);
    }
    if ((m = RegExp(r'^(?:(\d{1,2})(?:er|st|nd|rd|th)? )?([a-z]+)\.?(?: complementaire)? an ([ivx]+|\d{1,2})$')
            .firstMatch(s)) !=
        null) {
      final y = int.tryParse(m![3]!) ?? _fromRoman(m[3]!);
      final mo = m[2] == 'jour' ? 13 : _month(_republican, m[2]!, 4);
      final d = int.parse(m[1] ?? '0');
      if (y == null || mo == 0 || d > (mo == 13 ? 6 : 30)) return null;
      return DayDate(y, mo, d, Calendar.french);
    }
    if ((m = RegExp(r'^(?:(\d{1,2})(?:er|st|nd|rd|th)? )?([a-z]+)\.? (\d{3,4})$').firstMatch(s)) != null) {
      var mo = _month(_frMonths, m![2]!, 3);
      if (mo == 0) mo = _month(_enMonths, m[2]!, 3);
      return mo == 0 ? null : valid(int.parse(m[3]!), mo, int.parse(m[1] ?? '0'));
    }
    return null;
  }

  static int _month(List<String> names, String s, int min) {
    if (s.length < min) return 0;
    final hits = [
      for (var i = 0; i < names.length; i++)
        if (fold(names[i]).startsWith(s)) i + 1
    ];
    return hits.length == 1 ? hits.first : 0;
  }
}
