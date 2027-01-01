/// Les anniversaires de naissance d'un jour donné.
library;

import 'tree.dart';

/// Ceux nés ce jour-là, le plus récent en premier. Il faut le jour et le mois
/// exacts ; une date républicaine compte pour son jour grégorien.
List<Person> birthdaysOn(DateTime day, Iterable<Person> people) {
  // Nés un 29 février : le 28 les années ordinaires.
  final leap = day.month == 2 && day.day == 28 && DateTime(day.year, 3, 0).day == 28;
  final out = <Person>[];
  for (final p in people) {
    final d = p.birth?.date;
    if (d == null || !d.exact) continue;
    final g = d.first!.gregorian;
    if (g.month == day.month && (g.day == day.day || (leap && g.day == 29)) && g.year <= day.year) out.add(p);
  }
  return out..sort((a, b) => b.birth!.date!.ordinal!.compareTo(a.birth!.date!.ordinal!));
}
