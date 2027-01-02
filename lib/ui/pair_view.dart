/// Deux personnes côte à côte : leur parenté, leurs vies, ce qu'elles partagent.
/// Sert aussi à juger un doublon.
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/kinship.dart';
import '../model/pair.dart';
import '../model/proof.dart';
import '../model/tree.dart';
import 'guide.dart';
import 'forms.dart' show PersonPicker;
import 'state.dart';
import 'theme.dart';

/// Compare [a] à [b], ou à quelqu'un que l'on choisit dans la fenêtre.
/// Avec [merge], rend vrai si l'utilisateur veut réunir les deux fiches.
Future<bool> showPair(BuildContext context, AppState st, Person a, [Person? b, bool merge = false]) async =>
    await showDialog<bool>(context: context, builder: (_) => HelpTopic('comparer', child: _Pair(st, a, b, merge))) ?? false;

class _Pair extends StatefulWidget {
  final AppState st;
  final Person a;
  final Person? b;
  final bool merge;
  const _Pair(this.st, this.a, this.b, this.merge);
  @override
  State<_Pair> createState() => _PairState();
}

/// Une ligne du tableau. Sans [like], rien n'est comparé.
typedef _Line = ({String label, String x, String y, Likeness? like});

class _PairState extends State<_Pair> {
  late Person a = widget.a;
  late Person? b = widget.b;
  bool onlyGaps = false;
  AppState get st => widget.st;
  bool get merge => widget.merge;

  static String _named(Person p) => [p.name, if (p.span.isNotEmpty) p.span].join('  ');
  static String _cut(List<String> l, [int most = 6]) => [...l.take(most), if (l.length > most) tr('et ${l.length - most} de plus', 'and ${l.length - most} more')].join('\n');

  List<_Line> _rows(Pair q) {
    final a = q.a, b = q.b, proofs = Proofs.of(st.tree), out = <_Line>[];
    void add(String label, String x, String y, [Likeness? like]) {
      if (x.isNotEmpty || y.isNotEmpty) out.add((label: label, x: x, y: y, like: x.isEmpty || y.isEmpty ? null : like));
    }

    void text(String label, String x, String y) => add(label, x, y, fold(x) == fold(y) ? Likeness.same : Likeness.different);
    void people(String label, List<Person> x, List<Person> y, [String Function(Person)? say]) {
      final m = {for (final p in x) fold(p.name)}, n = {for (final p in y) fold(p.name)};
      add(label, _cut([for (final p in x) say?.call(p) ?? _named(p)], 15), _cut([for (final p in y) say?.call(p) ?? _named(p)], 15),
          m.length == n.length && m.containsAll(n) ? Likeness.same : m.any(n.contains) ? Likeness.compatible : Likeness.different);
    }

    text(tr('Autres noms', 'Other names'), a.otherNames.join('\n'), b.otherNames.join('\n'));
    String key(Event e) => e.tag == 'EVEN' || e.tag == 'FACT' ? '${e.tag}:${e.label}' : e.tag;
    final tags = <String, String>{};
    for (final e in [...a.events, ...b.events]..sort((x, y) => lifeOrder(x).compareTo(lifeOrder(y)))) {
      tags.putIfAbsent(key(e), () => e.label);
    }
    String say(Event e) => [e.detail, e.date?.label, e.place].nonNulls.join(', ').nonEmpty ?? tr('oui, sans précision', 'yes, no details');
    for (final t in tags.entries) {
      final x = [for (final e in a.events) if (key(e) == t.key) e], y = [for (final e in b.events) if (key(e) == t.key) e];
      final all = [for (final e in x) [for (final f in y) Pair.likeness(e, f)]];
      final like = x.length == y.length && all.every((l) => l.contains(Likeness.same))
          ? Likeness.same
          : all.any((l) => l.any((k) => k != Likeness.different)) ? Likeness.compatible : Likeness.different;
      add(t.value, x.map(say).join('\n'), y.map(say).join('\n'), like);
    }
    if (!merge) {
      String old((int, bool)? age) => age == null ? '' : tr('${age.$2 ? '' : 'environ '}${count(age.$1, 'an', 'ans')}', '${age.$2 ? '' : 'about '}${age.$1}');
      void ages(String label, (int, bool)? Function(Person) f) {
        final x = f(a), y = f(b);
        if (x != null && y != null) add(label, old(x), old(y)); // seul, un âge ne se compare à rien
      }

      ages(tr('Âge à la première union', 'Age at first union'), (p) => Pair.age(p, Pair.firstUnion(p)));
      ages(tr('Âge au premier enfant', 'Age at first child'), (p) => Pair.age(p, Pair.firstChild(p)));
      ages(tr('Âge au décès', 'Age at death'), (p) => Pair.age(p, p.deathDate));
    }
    String parent(Person child, Person p) => '${_named(p)}${child.lineParents.contains(p) ? '\n${tr('lien', 'link')} ${proofs.state((child, p)).label.toLowerCase()}' : ''}';
    people(tr('Parents', 'Parents'), a.parents, b.parents, (p) => parent(a.parents.contains(p) ? a : b, p));
    String unions(Person p) => [
          for (final f in p.families)
            if (f.other(p) != null) [f.other(p)!.name, f.marriage?.date?.label, f.marriage?.place].nonNulls.join(', ')
        ].join('\n');
    final mx = {for (final p in a.partners) fold(p.name)}, my = {for (final p in b.partners) fold(p.name)};
    add(tr('Unions', 'Unions'), unions(a), unions(b), fold(unions(a)) == fold(unions(b)) ? Likeness.same : mx.any(my.contains) ? Likeness.compatible : Likeness.different);
    people(tr('Enfants', 'Children'), a.children, b.children);
    people(tr('Frères et sœurs', 'Siblings'), a.siblings, b.siblings);
    List<String> titles(Person p) => {for (final c in p.allCitations) st.tree.sources[c.sourceId]?.title ?? c.inline}.nonNulls.toList();
    add(tr('Sources citées', 'Sources cited'), _cut(titles(a)), _cut(titles(b)));
    String media(Person p) => p.media.isEmpty ? '' : count(p.media.length, tr('image ou document', 'picture or document'), tr('images ou documents', 'pictures or documents'));
    add(tr('Médias', 'Media'), media(a), media(b));
    add(tr('Note', 'Note'), a.note ?? '', b.note ?? '', fold(a.note ?? '') == fold(b.note ?? '') ? Likeness.same : null);
    return out;
  }

  void _open(Person p) {
    Navigator.pop(context);
    st.select(p);
  }

  Widget _box(List<Widget> l) => Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
      decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: l));

  String _who(List<Person> l) => l.map((p) => p.name).join(tr(' et ', ' and '));

  // ------------------------------------------------------------------- parenté

  List<Widget> _kin(Pair q) {
    final a = q.a, b = q.b, k = Kinship(b), lines = q.lines, way = k.path(a);
    final colon = isFrench ? ' :' : ':';
    return [
      _box([
        Text('${a.firstName}$colon ${k.relation(a)}', style: strong),
        Text('${b.firstName}$colon ${Kinship(a).relation(b)}', style: strong),
        if (lines == null && way.length > 2)
          Text(tr('En passant par ${way.sublist(1, way.length - 1).map((p) => p.name).join(', ')}', 'Through ${way.sublist(1, way.length - 1).map((p) => p.name).join(', ')}'), style: small),
        for (final l in q.otherLines.take(4))
          Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr('Aussi parents par ${_who(l)}', 'Also related through ${_who(l)}'), style: small)),
        if (q.otherLines.length > 4) Text(tr('et par ${q.otherLines.length - 4} autres ancêtres communs', 'and through ${q.otherLines.length - 4} other common ancestors'), style: small),
      ]),
      if (lines != null && lines.$2.length + lines.$3.length > 1) ...[const SizedBox(height: 12), _lines(lines)],
    ];
  }

  /// L'ancêtre commun en haut, puis une génération par ligne.
  Widget _lines((List<Person>, List<Person>, List<Person>) l) {
    final (heads, left, right) = l;
    Widget tile(Person p, Color line, {bool end = false}) => Semantics(
        button: true,
        child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => _open(p),
            child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(border: Border(left: BorderSide(color: line, width: 3))),
                child: Text.rich(TextSpan(children: [TextSpan(text: p.name, style: end ? strong : null), TextSpan(text: '   ${p.span}', style: small)])))));
    Widget column(List<Person> l, Color c) => Column(children: [for (final p in l) tile(p, c, end: p == l.last)]);
    final top = Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(heads.length > 1 ? tr('Ancêtres communs', 'Common ancestors') : tr('Ancêtre commun', 'Common ancestor'), style: small),
          Wrap(children: [for (final p in heads) ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: IntrinsicWidth(child: tile(p, C.trunk, end: true)))]),
        ]));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (left.isNotEmpty && right.isNotEmpty) top else tile(heads.first, C.trunk, end: true),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (left.isNotEmpty) Expanded(child: column(left, _inkA)),
        if (left.isNotEmpty && right.isNotEmpty) const SizedBox(width: 20),
        if (right.isNotEmpty) Expanded(child: column(right, _inkB)),
      ]),
    ]);
  }

  static Color get _inkA => C.lines[1 % C.lines.length];
  static Color get _inkB => C.lines[5 % C.lines.length];

  // ---------------------------------------------------------------------- vies

  List<Widget> _lives(Pair q) {
    final (x, y) = q.lives;
    if (x == null || y == null) return const [];
    final both = q.together, now = DateTime.now().year, gap = q.gap;
    final (elder, younger) = (gap ?? 0) >= 0 ? (q.a, q.b) : (q.b, q.a);
    final lines = [
      if (gap == 0) tr('Nés la même année.', 'Born in the same year.'),
      if (gap != null && gap != 0) tr('${elder.firstName} naît ${count(gap.abs(), 'an', 'ans')} avant ${younger.firstName}.', '${elder.firstName} was born ${count(gap.abs(), 'year', 'years')} before ${younger.firstName}.'),
      both == null
          ? tr('Leurs vies ne se recouvrent pas.', 'Their lives do not overlap.')
          : both.$2 > now
              ? tr('Ils ont pu se connaître depuis ${both.$1}.', 'They may have known each other since ${both.$1}.')
              : both.$1 == both.$2
                  ? tr('Ils n’ont pu se connaître qu’en ${both.$1}.', 'They can only have known each other in ${both.$1}.')
                  : tr('Ils ont pu se connaître de ${both.$1} à ${both.$2}.', 'They may have known each other from ${both.$1} to ${both.$2}.'),
    ].join(' ');
    _Life life(Person p, (int, int) r) {
      final known = [for (final (_, e) in Pair.moments(p)) e.date?.year].nonNulls.where((n) => n >= r.$1 && n <= r.$2).toList()..sort();
      final end = min(r.$2, now);
      return (from: r.$1, to: end, sure: p.deathYear != null || p.maybeLiving ? end : known.lastOrNull ?? r.$1, marks: known);
    }

    final l = life(q.a, x), m = life(q.b, y);
    return [
      Section(tr('Leurs vies', 'Their lives')),
      Text(lines),
      const SizedBox(height: 10),
      Semantics(
          label: lines,
          child: ExcludeSemantics(
              child: SizedBox(
                  width: double.infinity,
                  height: 46 + 22 * textGrowth(context),
                  child: CustomPaint(painter: _Spans(l, m, _inkA, _inkB, both == null ? null : (both.$1, min(both.$2, now)), MediaQuery.textScalerOf(context)))))),
    ];
  }

  // ----------------------------------------------------------------- en commun

  List<Widget> _shared(Pair q) {
    final rows = [
      for (final s in q.places.take(12))
        _row(s.name, s.a.isEmpty ? tr('sans date', 'no date') : s.a.join(', '), s.b.isEmpty ? tr('sans date', 'no date') : s.b.join(', '),
            s.together ? Tooltip(message: tr('La même année', 'The same year'), child: Icon(Icons.link, size: 19, color: C.redSoft, semanticLabel: tr('la même année', 'the same year'))) : const SizedBox()),
      if (q.jobs.isNotEmpty) _wideRow(tr('Professions', 'Occupations'), [Text(q.jobs.join(', '))]),
      if (q.records.isNotEmpty)
        _wideRow(tr('Mêmes actes', 'Same records'), [
          for (final (r, e) in q.records.take(8)) Text([e.label, if (r is Person && r != q.a && r != q.b) r.name, if (r is Family && !(r.partners.contains(q.a) && r.partners.contains(q.b))) _who(r.partners), e.date?.label, e.place].nonNulls.join(', ')),
        ]),
      if (q.people.isNotEmpty)
        _wideRow(tr('Entourage', 'People around'), [
          for (final (p, how) in q.people.take(10)) InkWell(onTap: () => _open(p), child: Text.rich(TextSpan(children: [TextSpan(text: p.name), TextSpan(text: '   $how', style: small)]))),
        ]),
      if (q.sources.isNotEmpty) _wideRow(tr('Mêmes sources', 'Same sources'), [Text(_cut([for (final s in q.sources) s.title]))]),
    ];
    return [
      Section(tr('En commun', 'In common')),
      if (rows.isEmpty) Text(tr('Aucun lieu, acte, métier ou source en commun.', 'No place, record, occupation or source in common.'), style: small) else ...rows,
    ];
  }

  Widget _framed(Widget child) => Container(padding: const EdgeInsets.symmetric(vertical: 8), decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line))), child: child);
  Widget _across(Widget l, Widget x, Widget mark, Widget y) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 148, child: Padding(padding: const EdgeInsets.only(right: 10), child: l)), Expanded(child: x), SizedBox(width: 50, child: Center(child: mark)), Expanded(child: y), //
      ]);
  Widget _row(String label, String x, String y, Widget mark) => _framed(_across(Text(label, style: small), _cell(x), mark, _cell(y)));
  Widget _wideRow(String label, List<Widget> l) => _framed(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 148, child: Text(label, style: small)),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: l)),
      ]));
  Widget _cell(String s) => s.isEmpty ? Text(tr('non renseigné', 'not recorded'), style: small) : Text(s, style: const TextStyle(height: 1.4), maxLines: 24, overflow: TextOverflow.ellipsis);

  /// Un doublon se juge aux différences ; deux parents, à ce qu'ils partagent.
  Widget _mark(Likeness? k) {
    if (k == null || !merge && k != Likeness.same) return const SizedBox();
    final (sign, say) = switch (k) {
      Likeness.same => ('=', tr('Identique', 'Same')),
      Likeness.compatible => ('≈', tr('Peut concorder', 'May agree')),
      Likeness.different => ('≠', tr('Différent', 'Different')),
    };
    return Tooltip(message: say, child: Text(sign, semanticsLabel: say.toLowerCase(), style: strong.copyWith(color: k == Likeness.different ? C.redSoft : C.dim)));
  }

  Widget _head(Person p) {
    final face = st.portrait(p);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (face != null)
          Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ClipRRect(borderRadius: BorderRadius.circular(5), child: Image.file(File(face), width: 54, height: 66, cacheHeight: 200, fit: BoxFit.cover, excludeFromSemantics: true, errorBuilder: (_, __, ___) => const SizedBox()))),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [SexMark(p.sex, color: C.dim), const SizedBox(width: 9), Expanded(child: Text(p.name, style: h3))]),
          const SizedBox(height: 3),
          Text([p.vitals, if (st.sosa[p] != null) 'Sosa ${st.sosa[p]}', p.ref].where((s) => s.isNotEmpty).join('   '), style: small),
        ])),
      ]),
      if (!merge) Padding(padding: const EdgeInsets.only(top: 7), child: Btn(label: tr('Ouvrir la fiche', 'Open record'), onTap: () => _open(p))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final other = b;
    return AlertDialog(
        title: Text(merge ? tr('Est-ce la même personne ?', 'Is this the same person?') : tr('Comparer deux personnes', 'Compare two people')),
        content: SizedBox(
            width: 940,
            height: other == null ? 330 : null,
            child: other == null
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Avec qui comparer ${a.name} ?', 'Who should ${a.name} be compared with?')),
                    const SizedBox(height: 14),
                    PersonPicker(st, autofocus: true, exclude: {a}, label: tr('Nom, lieu ou année', 'Name, place or year'), onPick: (p) => setState(() => b = p)),
                    if (a != st.root) ...[
                      const SizedBox(height: 14),
                      Btn(icon: Icons.my_location, label: st.root.name, tip: tr('La personne centrale', 'The central person'), onTap: () => setState(() => b = st.root)),
                    ],
                  ])
                : SingleChildScrollView(child: _body(Pair(a, other)))),
        actions: merge
            ? [
                TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Annuler', 'Cancel'))),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Fusionner', 'Merge'))),
              ]
            : [
                if (other != null) TextButton(onPressed: () => setState(() => b = null), child: Text(tr('Comparer avec quelqu’un d’autre', 'Compare with someone else'))),
                TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close'))),
              ]);
  }

  Widget _body(Pair q) {
    final rows = _rows(q);
    int n(Likeness k) => rows.where((r) => r.like == k).length;
    final shown = onlyGaps ? [for (final r in rows) if (r.like == Likeness.different || r.x.isEmpty || r.y.isEmpty) r] : rows;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      _across(
          const SizedBox(),
          _head(q.a),
          merge
              ? const SizedBox()
              : Btn(
                  icon: Icons.swap_horiz,
                  tip: tr('Échanger les deux côtés', 'Swap sides'),
                  onTap: () => setState(() {
                        final x = a;
                        a = b!;
                        b = x;
                      })),
          _head(q.b)),
      const SizedBox(height: 14),
      if (merge) ...[
        _box([
          if (q.clashes.isEmpty)
            Text(tr('Rien n’interdit que ce soit la même personne.', 'Nothing rules out that this is the same person.'), style: strong)
          else ...[
            Text(tr('Ce ne peut pas être la même personne, sauf erreur dans l’une des fiches.', 'This cannot be the same person, unless one of the records is wrong.'), style: strong.copyWith(color: C.redSoft)),
            for (final s in q.clashes) Text(s),
          ],
          const SizedBox(height: 4),
          Text(
              tr('${count(n(Likeness.same), 'ligne identique', 'lignes identiques')}, ${count(n(Likeness.compatible), 'qui peut concorder', 'qui peuvent concorder')}, ${count(n(Likeness.different), 'différente', 'différentes')}.',
                  '${count(n(Likeness.same), 'line', 'lines')} the same, ${n(Likeness.compatible)} that may agree, ${n(Likeness.different)} different.'),
              style: small),
        ]),
        SwitchLine(tr('Seulement les différences', 'Differences only'), tr('Et ce qui manque d’un côté', 'And what is missing on one side'), onlyGaps, (v) => setState(() => onlyGaps = v)),
      ] else ...[
        ..._kin(q),
        ..._lives(q),
        ..._shared(q),
        Section(tr('Côte à côte', 'Side by side')),
      ],
      for (final r in shown) _row(r.label, r.x, r.y, _mark(r.like)),
      if (shown.isEmpty) Text(tr('Aucune différence.', 'No differences.'), style: small),
      if (merge) ...[
        ..._shared(q),
        Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(tr('La fusion garde la fiche de gauche et y ajoute les faits, sources, médias et liens de celle de droite. Vous pourrez l’annuler.',
                'Merging keeps the left record and adds the facts, sources, media and links of the right one. You can undo it.'), style: small)),
      ],
    ]);
  }
}

/// [sure] : dernière année attestée ; au-delà, la vie n'est que supposée.
typedef _Life = ({int from, int to, int sure, List<int> marks});

/// Deux vies sur la même échelle d'années ; la bande montre les années communes.
class _Spans extends CustomPainter {
  final _Life x, y;
  final Color a, b;
  final (int, int)? both;
  final TextScaler scaler;
  const _Spans(this.x, this.y, this.a, this.b, this.both, this.scaler);

  @override
  void paint(Canvas c, Size s) {
    final from = min(x.from, y.from), to = max(max(x.to, y.to), from + 1);
    double at(num year) => 6 + (year - from) / (to - from) * (s.width - 12);
    const first = 10.0, second = 34.0;
    if (both != null) c.drawRect(Rect.fromLTRB(at(both!.$1) - 1, 0, at(both!.$2) + 1, 46), Paint()..color = C.veil(.09));
    for (final (l, h, ink) in [(x, first, a), (y, second, b)]) {
      final p = Paint()..strokeWidth = 5..strokeCap = StrokeCap.round;
      if (l.to > l.sure) c.drawLine(Offset(at(l.sure), h), Offset(at(l.to), h), p..color = ink.withValues(alpha: .3));
      c.drawLine(Offset(at(l.from), h), Offset(at(l.sure), h), p..color = ink);
      for (final m in l.marks) {
        c.drawCircle(Offset(at(m), h), 5.5, Paint()..color = C.deep);
        c.drawCircle(Offset(at(m), h), 4, Paint()..color = ink);
      }
    }
    // Les années qui comptent, sans se chevaucher.
    final taken = <Rect>[];
    for (final year in {from, to, if (both != null) ...[both!.$1, both!.$2], x.from, y.from, x.to, y.to}) {
      final t = TextPainter(text: TextSpan(text: '$year', style: small.copyWith(fontSize: 12, fontFamily: 'Bricolage')), textDirection: TextDirection.ltr, textScaler: scaler)..layout();
      final left = (at(year) - t.width / 2).clamp(0.0, max(0.0, s.width - t.width)), r = Rect.fromLTWH(left.toDouble(), 48, t.width, t.height);
      if (!taken.any((q) => q.inflate(6).overlaps(r))) {
        t.paint(c, r.topLeft);
        taken.add(r);
      }
      t.dispose();
    }
  }

  @override
  bool shouldRepaint(_) => true;
}
