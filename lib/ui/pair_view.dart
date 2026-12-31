/// Deux personnes côte à côte, avec leur parenté. Sert aussi à juger un doublon.
library;

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/kinship.dart';
import '../model/tree.dart';
import 'forms.dart' show PersonPicker;
import 'state.dart';
import 'theme.dart';

/// Compare [a] à [b], ou à quelqu'un que l'on choisit dans la fenêtre.
/// Avec [merge], rend vrai si l'utilisateur veut réunir les deux fiches.
Future<bool> showPair(BuildContext context, AppState st, Person a, [Person? b, bool merge = false]) async =>
    await showDialog<bool>(context: context, builder: (_) => _Pair(st, a, b, merge)) ?? false;

class _Pair extends StatefulWidget {
  final AppState st;
  final Person a;
  final Person? b;
  final bool merge;
  const _Pair(this.st, this.a, this.b, this.merge);
  @override
  State<_Pair> createState() => _PairState();
}

class _PairState extends State<_Pair> {
  Person get a => widget.a;
  late Person? b = widget.b;

  static String _names(Iterable<Person> l) => l.map((p) => [p.name, if (p.span.isNotEmpty) p.span].join('  ')).join('\n');

  List<(String, String, String)> _rows(Person a, Person b) {
    final tags = <String, String>{};
    for (final e in [...a.events, ...b.events]..sort((x, y) => lifeOrder(x).compareTo(lifeOrder(y)))) {
      tags.putIfAbsent(e.tag == 'EVEN' || e.tag == 'FACT' ? '${e.tag}:${e.label}' : e.tag, () => e.label);
    }
    String facts(Person p, String k) => [
          for (final e in p.events)
            if (k == e.tag || k == '${e.tag}:${e.label}') [e.detail, e.date?.label, e.place].nonNulls.join(', ')
        ].where((s) => s.isNotEmpty).join('\n');
    String unions(Person p) => [
          for (final f in p.families)
            if (f.other(p) != null) [f.other(p)!.name, f.marriage?.date?.label, f.marriage?.place].nonNulls.join(', ')
        ].join('\n');
    String known(Person p, String k) => facts(p, k).isEmpty && p.events.any((e) => k == e.tag || k == '${e.tag}:${e.label}') ? tr('oui, sans précision', 'yes, no details') : facts(p, k);
    return [
      (tr('Autres noms', 'Other names'), a.otherNames.join('\n'), b.otherNames.join('\n')),
      for (final t in tags.entries) (t.value, known(a, t.key), known(b, t.key)),
      (tr('Parents', 'Parents'), _names(a.parents), _names(b.parents)),
      (tr('Unions', 'Unions'), unions(a), unions(b)),
      (tr('Enfants', 'Children'), _names(a.children), _names(b.children)),
      (tr('Frères et sœurs', 'Siblings'), _names(a.siblings), _names(b.siblings)),
      (tr('Sources citées', 'Sources cited'), a.allCitations.isEmpty ? '' : '${a.allCitations.length}', b.allCitations.isEmpty ? '' : '${b.allCitations.length}'),
    ].where((r) => r.$2.isNotEmpty || r.$3.isNotEmpty).toList();
  }

  Widget _kin(Person a, Person b) {
    final k = Kinship(b), common = k.common(a);
    final way = k.path(a);
    return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
        decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${a.firstName}${isFrench ? ' ' : ''}: ${k.relation(a)}', style: strong),
          Text('${b.firstName}${isFrench ? ' ' : ''}: ${Kinship(a).relation(b)}', style: strong),
          if (common != null && common.$1.first != a && common.$1.first != b)
            Text(
                tr('Ancêtre${common.$1.length > 1 ? 's' : ''} commun${common.$1.length > 1 ? 's' : ''} : ${common.$1.map((p) => p.name).join(' et ')}, à ${count(common.$2, 'génération', 'générations')} de ${a.firstName} et ${common.$3} de ${b.firstName}',
                    'Common ancestor${common.$1.length > 1 ? 's' : ''}: ${common.$1.map((p) => p.name).join(' and ')}, ${count(common.$2, 'generation', 'generations')} from ${a.firstName} and ${common.$3} from ${b.firstName}'),
                style: small),
          if (way.length > 2) Text(tr('En passant par ${way.sublist(1, way.length - 1).map((p) => p.name).join(', ')}', 'Through ${way.sublist(1, way.length - 1).map((p) => p.name).join(', ')}'), style: small, maxLines: 3, overflow: TextOverflow.ellipsis),
        ]));
  }

  Widget _head(Person p) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [SexMark(p.sex, color: C.dim), const SizedBox(width: 9), Expanded(child: Text(p.name, style: h3))]),
        Padding(padding: const EdgeInsets.only(top: 3, bottom: 7), child: Text([p.vitals, if (widget.st.sosa[p] != null) 'Sosa ${widget.st.sosa[p]}'].where((s) => s.isNotEmpty).join('   '), style: small)),
        if (!widget.merge)
          Btn(
              label: tr('Ouvrir la fiche', 'Open record'),
              onTap: () {
                Navigator.pop(context);
                widget.st.select(p);
              }),
      ]);

  @override
  Widget build(BuildContext context) {
    final other = b;
    return AlertDialog(
        title: Text(widget.merge ? tr('Est-ce la même personne ?', 'Is this the same person?') : tr('Comparer deux personnes', 'Compare two people')),
        content: SizedBox(
            width: 860,
            height: other == null ? 330 : null,
            child: other == null
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Avec qui comparer ${a.name} ?', 'Who should ${a.name} be compared with?')),
                    const SizedBox(height: 14),
                    PersonPicker(widget.st, autofocus: true, exclude: {a}, label: tr('Nom, lieu ou année', 'Name, place or year'), onPick: (p) => setState(() => b = p)),
                    if (a != widget.st.root) ...[
                      const SizedBox(height: 14),
                      Btn(icon: Icons.my_location, label: widget.st.root.name, tip: tr('La personne centrale', 'The central person'), onTap: () => setState(() => b = widget.st.root)),
                    ],
                  ])
                : SingleChildScrollView(child: _table(a, other))),
        actions: widget.merge
            ? [
                TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Annuler', 'Cancel'))),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Fusionner', 'Merge'))),
              ]
            : [
                if (other != null) TextButton(onPressed: () => setState(() => b = null), child: Text(tr('Comparer avec quelqu’un d’autre', 'Compare with someone else'))),
                TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close'))),
              ]);
  }

  Widget _table(Person a, Person b) {
    Widget line(Widget l, Widget x, Widget mark, Widget y) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 128, child: l), Expanded(child: x), SizedBox(width: 34, child: Center(child: mark)), Expanded(child: y), //
        ]);
    // Un doublon se juge aux différences ; deux parents, à ce qu'ils partagent.
    Widget mark(String x, String y) {
      if (x.isEmpty || y.isEmpty) return const SizedBox();
      final same = fold(x) == fold(y);
      if (!same && !widget.merge) return const SizedBox();
      return Tooltip(
          message: same ? tr('Identique', 'Same') : tr('Différent', 'Different'),
          child: Text(same ? '=' : '≠', semanticsLabel: same ? tr('identique', 'same') : tr('différent', 'different'), style: strong.copyWith(color: same ? C.dim : C.redSoft)));
    }

    Widget cell(String s) => s.isEmpty ? Text(tr('non renseigné', 'not recorded'), style: small) : Text(s, style: const TextStyle(height: 1.4));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (!widget.merge) ...[_kin(a, b), const SizedBox(height: 18)],
      line(const SizedBox(), _head(a), const SizedBox(), _head(b)),
      const SizedBox(height: 8),
      for (final (l, x, y) in _rows(a, b))
        Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line))),
            child: line(Text(l, style: small), cell(x), l == tr('Sources citées', 'Sources cited') ? const SizedBox() : mark(x, y), cell(y))),
      if (widget.merge)
        Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(tr('La fusion garde la fiche de gauche et y ajoute les faits, sources, médias et liens de celle de droite. Vous pourrez l’annuler.',
                'Merging keeps the left record and adds the facts, sources, media and links of the right one. You can undo it.'), style: small)),
    ]);
  }
}
