/// Le journal de recherches : toutes celles de l'arbre, à filtrer.
library;

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/research.dart';
import '../model/tree.dart';
import 'guide_spots.dart';
import 'event_picker.dart';
import 'forms.dart';
import 'person_card.dart' show Linked, MenuBtn;
import 'proof_view.dart';
import 'register_view.dart';
import 'state.dart';
import 'theme.dart';

/// La fiche seule, ou le choix entre elle et ses unions.
Future<void> noteResearch(BuildContext context, AppState st, Person p) async {
  if (refuses(st)) return;
  final couples = p.families.where((f) => f.partners.length == 2).toList();
  if (couples.isEmpty) return editResearch(context, st, p);
  final Rec? owner = await showDialog<Rec>(
      context: context,
      builder: (ctx) => SimpleDialog(title: Text(tr('Sur qui porte la recherche ?', 'Who is this search about?')), children: [
            for (final Rec r in [p, ...couples])
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, r),
                  child: Text(r is Family ? tr('${p.firstName} et ${r.other(p)!.name}', '${p.firstName} and ${r.other(p)!.name}') : p.name, style: strong))
          ]));
  if (owner != null && context.mounted) await editResearch(context, st, owner);
}

Color stateColor(ResearchState s) => switch (s) { ResearchState.todo => C.wool, ResearchState.asked => C.redSoft, _ => C.dim };
IconData _icon(ResearchState s) =>
    switch (s) { ResearchState.todo => Icons.radio_button_unchecked, ResearchState.asked => Icons.schedule, ResearchState.found => Icons.check_circle_outline, ResearchState.nothing => Icons.search_off };

class ResearchRow extends StatelessWidget {
  final AppState st;
  final Research r;

  /// Dans la liste d'ensemble, le nom de la personne et les actions sont à côté.
  final bool wide;
  const ResearchRow(this.st, this.r, {super.key, this.wide = false});

  @override
  Widget build(BuildContext context) {
    final when = r.date?.label;
    return RowTap(
        onTap: () => editResearch(context, st, r.owner, r),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 2, right: 10), child: Icon(_icon(r.state), size: 19, color: stateColor(r.state))),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.question, style: strong),
            Text([r.state.label, when].nonNulls.join(', '), style: small.copyWith(color: r.state == ResearchState.asked ? C.redSoft : null)),
            if (r.where != null) Linked(r.where!),
            if (r.result != null) Text(r.result!, style: small, maxLines: wide ? 6 : 3, overflow: TextOverflow.ellipsis),
          ])),
          if (r.state == ResearchState.found) CiteResearch(st, r),
        ]));
  }
}

/// Fait de la recherche aboutie la source d'une étape de vie.
class CiteResearch extends StatelessWidget {
  final AppState st;
  final Research r;
  const CiteResearch(this.st, this.r, {super.key});
  @override
  Widget build(BuildContext context) => MenuBtn(icon: Icons.menu_book, tip: tr('En faire la source d’un fait', 'Use as the source of a fact'), items: [
        for (final e in r.owner.events) ([e.label, e.date?.label].nonNulls.join(', '), () => editEvent(context, st, r.owner, e, found: r)),
        if (r.owner.event(r.owner is Family ? 'MARR' : 'BIRT') == null)
          (r.owner is Family ? tr('Nouveau mariage', 'New marriage') : tr('Nouvelle naissance', 'New birth'), () => editEvent(context, st, r.owner, null, tag: r.owner is Family ? 'MARR' : 'BIRT', found: r)),
        if (r.owner is Person && r.owner.event('DEAT') == null) (tr('Nouveau décès', 'New death'), () => editEvent(context, st, r.owner, null, tag: 'DEAT', found: r)),
        (tr('Autre étape de vie', 'Another life event'), () => addEvent(context, st, r.owner, found: r)),
      ]);
}

class JournalView extends StatefulWidget {
  final AppState st;
  const JournalView(this.st, {super.key});
  @override
  State<JournalView> createState() => _JournalViewState();
}

class _JournalViewState extends State<JournalView> {
  ResearchState? only;
  String? place;
  AppState get st => widget.st;

  Future<void> _new() async {
    final p = await showDialog<Person>(
        context: context,
        builder: (ctx) => AlertDialog(
            title: Text(tr('Sur qui porte la recherche ?', 'Who is this search about?')),
            content: SizedBox(
                width: 440,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const SizedBox(height: 6),
                  PersonPicker(st, autofocus: true, label: tr('Nom, lieu ou année', 'Name, place or year'), onPick: (p) => Navigator.pop(ctx, p)),
                ])),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Annuler', 'Cancel')))]));
    if (p != null && mounted) await noteResearch(context, st, p);
  }

  Widget _parts() => Wrap(spacing: 7, runSpacing: 7, children: [
        for (final x in JournalPart.values) Semantics(selected: st.journalPart == x, child: Btn(label: x.label, on: st.journalPart == x, onTap: () => st.openJournal(x)))
      ]);

  @override
  Widget build(BuildContext context) {
    final near = st.matching;
    final all = [
      for (final r in st.tree.research)
        if (near == null || switch (r.owner) { Person p => near.contains(p), Family f => f.partners.any(near.contains), _ => false }) r
    ];
    final places = {for (final r in all) r.repository}.nonNulls.toList()..sort((a, b) => fold(a).compareTo(fold(b)));
    if (!places.contains(place)) place = null;
    final here = [for (final r in all) if (place == null || r.repository == place) r];
    final counts = {for (final s in ResearchState.values) s: here.where((r) => r.state == s).length};
    if (only != null && counts[only] == 0) only = null;
    final rows = [for (final r in here) if (only == null || r.state == only) r];
    final open = here.where((r) => r.state.open).length;
    final top = [GuideSpot('journal', child: _parts()), const SizedBox(height: 14)];
    final head = [
          Text(
              all.isEmpty
                  ? near != null && st.tree.research.isNotEmpty
                      ? tr('Aucune recherche pour les personnes du filtre.', 'No research for the people in the filter.')
                      : tr('Notez ici ce que vous cherchez et où vous avez déjà regardé, même sans résultat. Vous ne referez pas deux fois le même registre.',
                          'Note what you are looking for and where you have already looked, even when it gave nothing. You won’t go through the same register twice.')
                  : tr('${count(open, 'recherche en cours', 'recherches en cours')}, ${count(here.length - open, 'terminée', 'terminées')}.', '$open open, ${here.length - open} finished.'),
              style: const TextStyle(fontSize: 17)),
          const SizedBox(height: 12),
          Wrap(spacing: 7, runSpacing: 7, children: [
            Btn(icon: Icons.add, label: tr('Noter une recherche', 'Note a search'), onTap: _new),
            if (all.isNotEmpty) Btn(label: tr('Tout  ${here.length}', 'All  ${here.length}'), on: only == null, onTap: () => setState(() => only = null)),
            for (final s in [ResearchState.asked, ResearchState.todo, ResearchState.nothing, ResearchState.found])
              if (counts[s]! > 0) Btn(label: '${s.label}  ${counts[s]}', on: only == s, onTap: () => setState(() => only = s)),
            if (places.isNotEmpty)
              MenuBtn(icon: Icons.account_balance_outlined, label: place ?? tr('Tous les dépôts', 'All repositories'), tip: tr('Préparer une visite aux archives', 'Prepare a visit to an archive'), items: [
                (tr('Tous les dépôts', 'All repositories'), () => setState(() => place = null)),
                for (final x in places) (x, () => setState(() => place = x)),
              ]),
          ]),
          const SizedBox(height: 14),
          const Divider(height: 1),
    ];
    Widget row(int i) {
                    final r = rows[i], p = r.person;
                    final who = RowTap(
                        onTap: () => st.select(p),
                        on: p != null && p == st.selected,
                        child: Row(children: [
                          SexMark(r.owner is Family ? 'U' : p?.sex ?? 'U'),
                          const SizedBox(width: 10),
                          Expanded(child: Text(r.subject, style: strong)),
                          if (r.owner is Person) Padding(padding: const EdgeInsets.only(left: 10), child: Text(p!.span, style: small)),
                        ]));
                    final what = ResearchRow(st, r, wide: true);
                    return Container(
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: LayoutBuilder(
                            builder: (_, box) => box.maxWidth < 620
                                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [who, what])
                                : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 280, child: who), const SizedBox(width: 12), Expanded(child: what)])));
    }

    return Padding(
        padding: const EdgeInsets.fromLTRB(24, 78, 24, 0),
        child: LayoutBuilder(builder: (context, box) {
          final part = switch (st.journalPart) { JournalPart.strengthen => ConsolidateView(st), JournalPart.registers => RegistersView(st), _ => null };
          if (part != null) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [...top, Expanded(child: part)]);
          // Dans une fenêtre basse au texte agrandi, l'en-tête défile avec la liste.
          final low = box.maxHeight < 300 * textGrowth(context);
          final list = ListView.builder(
              padding: const EdgeInsets.only(top: 6, bottom: 76),
              itemCount: rows.length + (low ? 1 : 0),
              itemBuilder: (_, i) => !low ? row(i) : i > 0 ? row(i - 1) : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [...top, ...head]));
          return low ? list : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [...top, ...head, Expanded(child: list)]);
        }));
  }
}
