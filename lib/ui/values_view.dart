/// Lieux, professions et noms : tout ce qui est écrit dans l'arbre, à corriger
/// partout d'un coup.
library;

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/bulk.dart';
import '../model/tree.dart';
import 'guide.dart';
import 'forms.dart';
import 'state.dart';
import 'theme.dart';

Future<void> showValues(BuildContext context, AppState st) => refuses(st) ? Future.value() : showDialog<void>(context: context, builder: (_) => HelpTopic('liste', child: Dialog(insetPadding: const EdgeInsets.all(28), child: _Values(st))));

class _Values extends StatefulWidget {
  final AppState st;
  const _Values(this.st);
  @override
  State<_Values> createState() => _ValuesState();
}

class _ValuesState extends State<_Values> {
  ValueKind kind = ValueKind.place;
  bool near = false;
  String query = '';
  final Set<String> picked = {};
  TextEditingController to = TextEditingController();
  AppState get st => widget.st;

  /// Dernière correction, et l'arbre qui en est sorti tant qu'on peut la défaire.
  String message = '';
  FamilyTree? _after;

  FamilyTree? _of;
  ValueKind? _kind;
  List<Value> _all = const [];
  List<List<Value>> _groups = const [];

  void _read() {
    if (_of == st.tree && _kind == kind) return;
    _of = st.tree;
    _kind = kind;
    _all = valuesOf(st.tree, kind);
    _groups = lookalikes(kind, _all);
    picked.retainAll({for (final v in _all) v.text});
  }

  @override
  void dispose() {
    to.dispose();
    super.dispose();
  }

  /// La graphie la plus fréquente sert de point de départ.
  void _suggest() {
    final old = to;
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    to = TextEditingController(text: _all.where((v) => picked.contains(v.text)).firstOrNull?.text ?? '');
  }

  void _toggle(Iterable<Value> l) => setState(() {
        final on = !l.every((v) => picked.contains(v.text));
        for (final v in l) {
          on ? picked.add(v.text) : picked.remove(v.text);
        }
        _suggest();
      });

  void _apply() {
    final text = to.text.trim(), from = {...picked};
    var n = 0;
    final town = kind == ValueKind.place ? st.gazetteer?.locate(text) : null;
    st.edit(tr('Écrit partout : $text', 'Written everywhere: $text'), (e) {
      n = replaceValue(e, st.tree, kind, from, text,
          // Une position notée reste valable si l'atlas ignore le nouveau nom, ou le place au même endroit.
          sameSpot: (pin) => town == null || ((pin.$1 - town.lat).abs() < .3 && (pin.$2 - town.lon).abs() < .4));
    });
    setState(() {
      picked.clear();
      _suggest();
      _after = st.tree;
      message = tr('« $text » écrit à ${count(n, 'endroit', 'endroits')}.', '“$text” written in ${count(n, 'place', 'places')}.');
    });
  }

  Widget _row(Value v) {
    final on = picked.contains(v.text), lost = kind == ValueKind.place && st.gazetteer != null && st.gazetteer!.locate(v.text) == null;
    return Semantics(
        checked: on,
        child: RowTap(
            onTap: () => _toggle([v]),
            on: on,
            child: Row(children: [
              Icon(on ? Icons.check_box : Icons.check_box_outline_blank, size: 21, color: on ? C.red : C.dim),
              const SizedBox(width: 10),
              Expanded(child: Text(v.text, style: strong, maxLines: 2, overflow: TextOverflow.ellipsis)),
              if (kind == ValueKind.place)
                Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Btn(
                        icon: lost ? Icons.add_location_alt : Icons.place_outlined,
                        tip: lost ? tr('L’atlas ne connaît pas ce lieu : le situer', 'The atlas does not know this place: locate it') : tr('Corriger sa position sur la carte', 'Correct its position on the map'),
                        onTap: () => locatePlace(context, st, v.text))),
              SizedBox(width: 60, child: Text('${v.uses}', textAlign: TextAlign.right, style: small)),
              const SizedBox(width: 8),
              Btn(
                  icon: Icons.people_outline,
                  tip: tr('Montrer ces personnes dans la Liste', 'Show these people in the List'),
                  onTap: () {
                    Navigator.pop(context);
                    st.emphasize(v.text, v.people);
                    st.show(ViewKind.list);
                  }),
            ])));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: st,
      builder: (_, __) {
        if (!st.isOpen) return const SizedBox();
        _read();
        final q = fold(query.trim());
        bool fits(Value v) => fold(v.text).contains(q);
        final rows = [for (final v in _all) if (fits(v)) v];
        final groups = [for (final g in _groups) if (g.any(fits)) g];
        if (_groups.isEmpty) near = false;
        final chosen = [for (final v in _all) if (picked.contains(v.text)) v];
        return ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760, maxHeight: 780),
            child: Padding(
                padding: const EdgeInsets.fromLTRB(26, 22, 26, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(tr('Lieux, professions et noms', 'Places, occupations and surnames'), style: h2),
                  const SizedBox(height: 6),
                  Text(tr('Cochez une ou plusieurs façons d’écrire la même chose, puis choisissez celle à garder partout.', 'Tick one or more ways of writing the same thing, then choose the one to keep everywhere.'), style: small),
                  const SizedBox(height: 14),
                  Wrap(spacing: 7, runSpacing: 7, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    for (final k in ValueKind.values)
                      Btn(
                          label: k.label,
                          on: kind == k,
                          onTap: () => setState(() {
                                kind = k;
                                near = false;
                                picked.clear();
                                _suggest();
                              })),
                    const SizedBox(width: 8),
                    SizedBox(
                        width: 210,
                        child: TextField(
                            onChanged: (v) => setState(() => query = v), decoration: InputDecoration(prefixIcon: Icon(Icons.search, size: 19, color: C.dim), hintText: tr('Chercher', 'Search')))),
                    if (_groups.isNotEmpty) Btn(icon: Icons.join_full_outlined, label: tr('Écritures proches  ${_groups.length}', 'Similar spellings  ${_groups.length}'), on: near, onTap: () => setState(() => near = !near)),
                  ]),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  Expanded(
                      child: (near ? groups.isEmpty : rows.isEmpty)
                          ? Padding(padding: const EdgeInsets.only(top: 18), child: Text(tr('Rien à montrer ici.', 'Nothing to show here.')))
                          : near
                              ? ListView.builder(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  itemCount: groups.length,
                                  itemBuilder: (_, i) => Container(
                                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Expanded(child: Column(children: groups[i].map(_row).toList())),
                                        const SizedBox(width: 8),
                                        Btn(label: tr('Tout cocher', 'Tick all'), onTap: () => _toggle(groups[i])),
                                      ])))
                              : ListView.builder(padding: const EdgeInsets.symmetric(vertical: 6), itemCount: rows.length, itemBuilder: (_, i) => _row(rows[i]))),
                  const Divider(height: 1),
                  const SizedBox(height: 14),
                  if (chosen.isNotEmpty)
                    KeyedSubtree(
                        key: ObjectKey(to),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                          Expanded(
                              child: kind == ValueKind.place
                                  ? PlaceField(st, to, tr('Écrire partout', 'Write everywhere'))
                                  : SuggestField(to, tr('Écrire partout', 'Write everywhere'), [for (final v in _all) v.text])),
                          const SizedBox(width: 12),
                          ListenableBuilder(
                              listenable: to,
                              builder: (_, __) {
                                final text = to.text.trim(), n = chosen.where((v) => v.text != text).fold(0, (s, v) => s + v.uses);
                                return FilledButton(
                                    onPressed: text.isEmpty || n == 0 ? null : _apply,
                                    child: Text(n == 0 ? tr('Rien à changer', 'Nothing to change') : tr('Corriger ${count(n, 'endroit', 'endroits')}', 'Correct ${count(n, 'place', 'places')}')));
                              }),
                        ])),
                  const SizedBox(height: 6),
                  Row(children: [
                    if (chosen.isEmpty && _after == st.tree) ...[
                      Btn(icon: Icons.undo, label: tr('Annuler', 'Undo'), onTap: st.undo),
                      const SizedBox(width: 10),
                      Expanded(child: Semantics(liveRegion: true, child: Text(message, style: strong))),
                    ] else Expanded(child: Text(chosen.isEmpty ? count(_all.length, tr('écriture', 'spelling'), tr('écritures', 'spellings')) : count(chosen.length, tr('cochée', 'ticked'), tr('cochées', 'ticked')), style: small)),
                    TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close'))),
                  ]),
                ])));
      });
}
