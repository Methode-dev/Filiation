/// La disposition à onglets : la rangée du haut, l'ouverture d'un onglet et la
/// fiche en pleine largeur.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/tree.dart';
import 'arrangement.dart';
import 'forms.dart';
import 'guide.dart';
import 'person_card.dart';
import 'state.dart';
import 'theme.dart';

IconData viewIcon(ViewKind v) => switch (v) {
      ViewKind.thread => Icons.account_tree_outlined,
      ViewKind.up => Icons.north_west,
      ViewKind.down => Icons.south_east,
      ViewKind.hourglass => Icons.hourglass_empty,
      ViewKind.relations => Icons.hub_outlined,
      ViewKind.wheel => Icons.donut_large,
      ViewKind.time => Icons.view_timeline_outlined,
      ViewKind.map => Icons.map_outlined,
      ViewKind.list => Icons.list,
      ViewKind.frame => Icons.filter_frames_outlined,
      ViewKind.checks => Icons.rule,
      ViewKind.journal => Icons.menu_book_outlined,
      ViewKind.trip => Icons.history,
    };

class TabStrip extends StatefulWidget {
  final AppState st;
  final VoidCallback onOpen;

  /// Rend le clavier au dessin : l'onglet qui l'avait vient peut-être de partir.
  final VoidCallback onMoved;
  const TabStrip(this.st, {super.key, required this.onOpen, required this.onMoved});
  @override
  State<TabStrip> createState() => _TabStripState();
}

class _TabStripState extends State<TabStrip> {
  final _keys = Expando<GlobalKey>();
  WorkTab? _front;
  AppState get st => widget.st;

  /// L'onglet de devant reste visible quand la rangée déborde.
  void _reveal() {
    final t = st.tab;
    if (_front == t) return;
    _front = t;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _keys[t]?.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, alignment: .5);
    });
  }

  void _close(WorkTab t) {
    st.closeTab(t);
    widget.onMoved();
  }

  Widget _tab(WorkTab t) {
    final on = t == st.tab, p = st.tree.persons[t.person], fixed = t == st.tabs.first, ink = on ? C.wool : C.dim;
    // Quand les centres diffèrent, l'onglet dit autour de qui il est.
    final about = t.near ? (on ? st.shown : st.tree.persons[t.picked] ?? st.centerOf(t)) : t.centred && st.severalCenters ? st.centerOf(t) : null;
    final what = t.near ? Cover.near.label : t.view?.label ?? '';
    final name = p?.name ?? [what, about?.name].nonNulls.join(' · '), brief = p?.shortName ?? [what, about?.shortName].nonNulls.join(' · ');
    final issues = t.view == ViewKind.checks ? st.openIssues : 0;
    final face = Container(
        key: _keys[t] ??= GlobalKey(),
        decoration: BoxDecoration(
            color: on ? C.cloth : null,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(6))),
        foregroundDecoration: BoxDecoration(border: Border(top: BorderSide(width: 3, color: on ? C.red : Colors.transparent))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Tooltip(
              message: tr('$name\nPersonne centrale : ${st.centerOf(t).name}', '$name\nCentral person: ${st.centerOf(t).name}'),
              child: Semantics(
              selected: on,
              button: true,
              child: InkWell(
                  focusColor: C.veil(.25),
                  onTap: () {
                    st.goTab(t);
                    widget.onMoved();
                  },
                  child: Padding(
                      padding: EdgeInsets.fromLTRB(12, 10, fixed ? 14 : 6, 8),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (p != null) SexMark(p.sex, color: lineColor(st, p)) else Icon(t.near ? Icons.family_restroom : viewIcon(t.view!), size: 17, color: ink),
                        const SizedBox(width: 8),
                        ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: 220 * min(1.5, textGrowth(context))),
                            child: Text(brief, maxLines: 1, overflow: TextOverflow.ellipsis, style: strong.copyWith(fontSize: 14, color: ink))),
                        if (issues > 0) Padding(padding: const EdgeInsets.only(left: 6), child: Text('$issues', style: small.copyWith(color: C.redSoft, fontWeight: FontWeight.w800))),
                      ]))))),
          if (!fixed)
            Padding(
                padding: const EdgeInsets.only(right: 5),
                child: Tooltip(
                    message: tr('Fermer l’onglet $name', 'Close the $name tab'),
                    excludeFromSemantics: true,
                    child: InkWell(
                        borderRadius: BorderRadius.circular(4),
                        focusColor: C.veil(.25),
                        onTap: () => _close(t),
                        child: Padding(padding: const EdgeInsets.all(5), child: Icon(Icons.close, size: 15, color: ink, semanticLabel: tr('Fermer l’onglet $name', 'Close the $name tab')))))),
        ]));
    return fixed ? face : MiddleTap(() => _close(t), child: face);
  }

  @override
  Widget build(BuildContext context) {
    _reveal();
    return Material(
        color: C.deep,
        child: Container(
            padding: const EdgeInsets.fromLTRB(8, 5, 8, 0),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
            child: Row(children: [
              Flexible(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [for (final t in st.tabs) _tab(t)]))),
              const SizedBox(width: 6),
              Padding(padding: const EdgeInsets.only(bottom: 4), child: Btn(icon: Icons.add, tip: tr('Ouvrir un onglet', 'Open a tab'), onTap: widget.onOpen)),
            ])));
  }
}

/// Une personne ou une vue, à mettre dans son onglet.
Future<void> showOpenTab(BuildContext context, AppState st) {
  var tree = false; // l'arbre de la personne, ou sa fiche
  return showDialog<void>(
    context: context,
    builder: (ctx) => HelpTopic('onglets', child: AlertDialog(
            title: Text(tr('Ouvrir un onglet', 'Open a tab')),
            content: SizedBox(
                width: 480,
                child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SizedBox(height: 6),
                  StatefulBuilder(
                      builder: (_, set) => Wrap(spacing: 7, runSpacing: 7, children: [
                            for (final (on, icon, label) in [(false, Icons.badge_outlined, tr('La fiche de quelqu’un', 'Someone’s record')), (true, Icons.account_tree_outlined, tr('L’arbre de quelqu’un', 'Someone’s tree'))])
                              Semantics(selected: tree == on, child: Btn(icon: icon, label: label, on: tree == on, onTap: () => set(() => tree = on))),
                          ])),
                  const SizedBox(height: 10),
                  PersonPicker(st, autofocus: true, label: tr('Nom, lieu ou année', 'Name, place or year'), onPick: (p) {
                    Navigator.pop(ctx);
                    tree ? st.openTree(p) : st.openPerson(p);
                  }),
                  Section(tr('Ou une vue', 'Or a view')),
                  const SizedBox(height: 4),
                  Wrap(spacing: 7, runSpacing: 7, children: [
                    if (!st.tabs.any((t) => t.near && st.centerOf(t) == st.root))
                      Btn(icon: Icons.family_restroom, label: Cover.near.label, onTap: () {
                        Navigator.pop(ctx);
                        st.showCover(Cover.near);
                      }),
                    for (final v in ViewKind.values)
                      if (!st.tabs.any((t) => t.view == v && (!v.centred || st.centerOf(t) == st.root)))
                        Btn(icon: viewIcon(v), label: v.label, onTap: () {
                          Navigator.pop(ctx);
                          st.show(v);
                        }),
                  ]),
                ]))),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Fermer', 'Close')))])));
}

/// La fiche de la personne affichée : par-dessus, comme la comparaison, ou à sa
/// place dans un onglet et dans les trois volets.
void openRecord(BuildContext context, AppState st) {
  if (st.cover == Cover.data) return;
  if (st.arrangement != Arrangement.fil) return st.showCover(Cover.data);
  st.select(st.shown);
  showDialog<void>(context: context, builder: (_) => HelpTopic('fiche', child: _RecordDialog(st)));
}

/// Suit la personne choisie : un clic sur un proche passe à sa fiche.
class _RecordDialog extends StatefulWidget {
  final AppState st;
  const _RecordDialog(this.st);
  @override
  State<_RecordDialog> createState() => _RecordDialogState();
}

class _RecordDialogState extends State<_RecordDialog> {
  AppState get st => widget.st;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    st.addListener(_follow);
  }

  @override
  void dispose() {
    st.removeListener(_follow);
    super.dispose();
  }

  /// La fiche a été supprimée : la fenêtre s'efface.
  void _follow() {
    if (_gone || !mounted) return;
    if (st.isOpen && st.selected != null) return setState(() {});
    _gone = true;
    final route = ModalRoute.of(context);
    if (route == null) return;
    route.isCurrent ? Navigator.pop(context) : Navigator.of(context).removeRoute(route);
  }

  @override
  Widget build(BuildContext context) {
    final p = st.isOpen ? st.selected : null, s = MediaQuery.sizeOf(context);
    return Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
            width: min(1120, s.width),
            height: min(900, s.height),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: p == null ? const SizedBox.shrink() : RecordPage(st, p, top: 24)),
              const Divider(height: 1),
              Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close'))))),
            ])));
  }
}

/// La fiche entière, sur deux colonnes quand la place le permet.
class RecordPage extends StatefulWidget {
  final AppState st;
  final Person person;
  final double top;

  /// Nul, la fiche ne se ferme pas : elle a toujours sa place.
  final VoidCallback? onClose;
  const RecordPage(this.st, this.person, {super.key, this.top = 16, this.onClose});
  @override
  State<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<RecordPage> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(RecordPage old) {
    super.didUpdateWidget(old);
    if (old.person.id != widget.person.id && _scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (_, box) => Scrollbar(
          controller: _scroll,
          child: SingleChildScrollView(
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(26, widget.top, 26, 60),
              child: Align(
                  alignment: Alignment.topLeft,
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1180),
                      child: PersonCard(widget.st, widget.person, wide: box.maxWidth > 720 * textGrowth(context), page: true, closes: widget.onClose != null, onClose: widget.onClose))))));
}
