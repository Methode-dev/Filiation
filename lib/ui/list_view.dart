import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n.dart';
import '../model/tree.dart';
import 'arrangement.dart';
import 'batch.dart';
import 'person_card.dart';
import 'state.dart';
import 'theme.dart';

enum _Sort { sosa, ref, name, birth, marriage, death, place, job }

class PeopleList extends StatefulWidget {
  final AppState state;
  final VoidCallback onFilter;
  const PeopleList(this.state, {super.key, required this.onFilter});
  @override
  State<PeopleList> createState() => _PeopleListState();
}

class _PeopleListState extends State<PeopleList> {
  _Sort sort = _Sort.name;
  bool up = true;
  String query = '';

  /// Personnes cochées (par identifiant, pour survivre aux modifications), et la
  /// dernière touchée pour étendre avec Maj.
  final Set<String> picked = {};
  String? _last;

  void _pick(List<Person> rows, Person p) => setState(() {
        final on = !picked.contains(p.id), from = rows.indexWhere((x) => x.id == _last), to = rows.indexOf(p);
        final range = HardwareKeyboard.instance.isShiftPressed && from >= 0 ? rows.sublist(min(from, to), max(from, to) + 1) : [p];
        for (final x in range) {
          on ? picked.add(x.id) : picked.remove(x.id);
        }
        _last = p.id;
      });

  static double? _wed(Person p) => p.families.map((f) => f.marriage?.date?.ordinal).nonNulls.firstOrNull;

  List<Person> _rows() {
    final st = widget.state;
    Iterable<Person> r = query.trim().isEmpty ? st.tree.persons.values : st.index.find(query);
    if (st.highlightLabel != null) r = r.where(st.highlight.contains);
    final out = r.toList();
    int c<T extends Comparable<Object>>(T? a, T? b) => a == null ? (b == null ? 0 : 1) : (b == null ? -1 : a.compareTo(b) * (up ? 1 : -1));
    out.sort((a, b) {
      final k = switch (sort) {
        _Sort.sosa => c<BigInt>(st.sosa[a], st.sosa[b]),
        _Sort.marriage => c<num>(_wed(a), _wed(b)),
        _Sort.ref => c(a.ref, b.ref),
        _Sort.name => c(a.sortKey, b.sortKey),
        _Sort.birth => c<num>(a.birthDate?.ordinal, b.birthDate?.ordinal),
        _Sort.death => c<num>(a.deathDate?.ordinal, b.deathDate?.ordinal),
        _Sort.place => c(a.birthPlace == null ? null : fold(a.birthPlace!), b.birthPlace == null ? null : fold(b.birthPlace!)),
        _Sort.job => c(a.occupations.firstOrNull, b.occupations.firstOrNull),
      };
      return k != 0 ? k : a.sortKey.compareTo(b.sortKey);
    });
    return out;
  }

  Widget _head(_Sort s, String label, int flex) => Expanded(
      flex: flex,
      child: Semantics(
          button: true,
          child: InkWell(
              onTap: () => setState(() => sort == s ? up = !up : (sort = s, up = true)),
              child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(children: [
                    Flexible(child: Text(label, style: strong.copyWith(color: sort == s ? C.wool : C.dim), overflow: TextOverflow.ellipsis)),
                    if (sort == s) Icon(up ? Icons.arrow_drop_up : Icons.arrow_drop_down, size: 20),
                  ])))));

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) => _table(box.maxWidth));

  /// Les colonnes les moins utiles cèdent la place dans une fenêtre étroite.
  Widget _table(double width) {
    final places = width > 640, jobs = width > 820, refs = width > 980;
    final d = places ? 11 : 16;
    final st = widget.state, rows = _rows();
    picked.retainAll(st.tree.persons.keys.toSet());
    Widget cell(String t, int flex, {bool bold = false}) => Expanded(
        flex: flex,
        child: Padding(padding: const EdgeInsets.only(right: 10), child: Text(t, style: bold ? strong : TextStyle(color: C.dim), maxLines: 1, overflow: TextOverflow.ellipsis)));
    return Padding(
        padding: const EdgeInsets.fromLTRB(24, 76, 24, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 330),
                child: TextField(
                    onChanged: (v) => setState(() => query = v),
                    decoration: InputDecoration(
                        prefixIcon: Icon(Icons.search, size: 19, color: C.dim),
                        hintText: tr('Nom, lieu, profession, référence', 'Name, place, occupation, reference')))),
            Btn(icon: Icons.tune, label: tr('Filtrer', 'Filter'), on: !st.filter.isEmpty, onTap: widget.onFilter),
            Text(count(rows.length, tr('personne', 'person'), tr('personnes', 'people')), style: TextStyle(color: C.dim)),
          ]),
          const SizedBox(height: 10),
          BatchBar(st,
              rows: rows,
              chosen: [for (final id in picked) st.tree.persons[id]!],
              onAll: () => setState(() => picked.addAll([for (final p in rows) p.id])),
              onNone: () => setState(picked.clear)),
          const SizedBox(height: 6),
          Padding(
              padding: const EdgeInsets.fromLTRB(66, 0, 48, 0),
              child: Row(children: [
                _head(_Sort.name, tr('Nom', 'Name'), 34),
                if (refs) _head(_Sort.ref, tr('Référence', 'Reference'), 16),
                _head(_Sort.sosa, 'Sosa', 11),
                _head(_Sort.birth, '°', d),
                _head(_Sort.marriage, 'x', d),
                _head(_Sort.death, '+', d),
                if (places) _head(_Sort.place, tr('Lieu de naissance', 'Birthplace'), 24),
                if (jobs) _head(_Sort.job, tr('Profession', 'Occupation'), 20),
              ])),
          const Divider(height: 1),
          Expanded(
              child: rows.isEmpty
                  ? Padding(padding: const EdgeInsets.all(24), child: Text(tr('Personne ne correspond. Retirez un critère ou raccourcissez la recherche.', 'Nobody matches. Remove a criterion or shorten the search.')))
                  : ListView.builder(
                      padding: const EdgeInsets.only(top: 4, bottom: 76),
                      itemExtent: 16 + 22 * max(1, textGrowth(context)),
                      itemCount: rows.length,
                      itemBuilder: (_, i) {
                        final p = rows[i];
                        final ticked = picked.contains(p.id);
                        return Row(children: [
                          Semantics(
                              checked: ticked,
                              label: p.name,
                              child: InkWell(
                                  onTap: () => _pick(rows, p),
                                  child: Padding(
                                      padding: const EdgeInsets.fromLTRB(4, 8, 11, 8),
                                      child: Icon(ticked ? Icons.check_box : Icons.check_box_outline_blank, size: 21, color: ticked ? C.red : C.dim)))),
                          Expanded(child: RowTap(
                            on: p == st.selected,
                            onTap: () => pick(st, p),
                            onMiddle: st.arrangement == Arrangement.onglets ? () => st.openPerson(p) : null,
                            child: Row(children: [
                              SexMark(p.sex, color: lineColor(st, p)),
                              const SizedBox(width: 12),
                              cell(p.surname.isEmpty ? p.name : '${p.surname} ${p.given}', 34, bold: true),
                              if (refs) cell(p.ref, 16),
                              cell(st.sosa[p]?.toString() ?? '', 11),
                              cell(p.birthDate?.short ?? '', d),
                              cell(p.families.map((f) => f.marriage?.date?.short).nonNulls.join(', '), d),
                              cell(p.deathDate?.short ?? (p.isDead ? '?' : ''), d),
                              if (places) cell(p.birthPlace == null ? '' : shortPlace(p.birthPlace!), 24),
                              if (jobs) cell(p.occupations.firstOrNull ?? '', 20),
                              SizedBox(
                                  width: 34,
                                  child: IconButton(
                                      padding: EdgeInsets.zero,
                                      iconSize: 18,
                                      tooltip: p == st.root ? tr('Personne centrale', 'Central person') : tr('Mettre au centre', 'Make central'),
                                      color: p == st.root ? C.red : C.dim,
                                      onPressed: () => st.center(p),
                                      icon: Icon(p == st.root ? Icons.my_location : Icons.location_searching)))
                            ])))
                        ]);
                      })),
        ]));
  }
}
