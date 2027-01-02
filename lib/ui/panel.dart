import 'dart:math';

import 'package:flutter/material.dart';

import '../assistant/proposal.dart';
import '../gedcom/date.dart';
import '../i18n.dart';
import '../model/kinship.dart';
import '../model/search.dart';
import '../model/line.dart';
import '../model/birthdays.dart';
import '../model/register.dart';
import '../model/tree.dart';
import 'arrangement.dart';
import 'guide_spots.dart';
import 'panes_view.dart' show PeopleColumn;
import 'assistant_view.dart';
import 'conditions_view.dart';
import 'forms.dart';
import 'seen_menu.dart';
import 'frame.dart';
import 'person_card.dart';
import 'scenes/map_scene.dart';
import 'line_view.dart';
import 'register_view.dart';
import 'state.dart';
import 'theme.dart';
import 'trip.dart';
import 'trip_view.dart';

enum PanelTab { people, lines, filter, sources, figures }

class SidePanel extends StatefulWidget {
  final AppState state;
  final FrameOptions frame;
  final FocusNode searchFocus;
  final Widget menu;
  final VoidCallback onExport;
  final Sites? sites;
  final Trip? trip;
  final void Function(Rect)? onPlace;

  /// Plus étroit dans les trois volets ; nulle, la largeur d'origine.
  final double? width;
  const SidePanel({super.key, this.width, this.trip, this.onPlace, required this.state, required this.frame, required this.searchFocus, required this.menu, required this.onExport, this.sites});
  @override
  State<SidePanel> createState() => SidePanelState();
}

class SidePanelState extends State<SidePanel> {
  PanelTab? _tab;
  bool get volets => st.arrangement == Arrangement.volets;

  /// La liste des personnes n'existe que dans les trois volets, où elle vient d'abord.
  /// « Époques » et la carte ont leurs propres lignes, qui s'y montrent d'office.
  bool get _mapped => st.front == ViewKind.trip || st.front == ViewKind.map;
  PanelTab get tab => _tab == null || _tab == PanelTab.people && !volets ? (volets && !_mapped ? PanelTab.people : PanelTab.lines) : _tab!;
  void home() => setState(() => _tab = null);
  String? openSource;
  final query = TextEditingController();
  final scroll = ScrollController();
  AppState get st => widget.state;
  Object? _shown;

  final _clock = GlobalKey();
  void openSeen() => showSeen(context, st, _clock.currentContext!);

  void openFilter() {
    st.unpick();
    setState(() => _tab = PanelTab.filter);
  }

  @override
  void dispose() {
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // La fiche ne se répète pas quand elle occupe déjà le reste de la fenêtre.
    final p = volets || st.cover == Cover.data ? null : st.selected;
    final shown = (p?.id, tab, openSource);
    if (_shown != shown) {
      _shown = shown;
      WidgetsBinding.instance.addPostFrameCallback((_) => scroll.hasClients ? scroll.jumpTo(0) : null);
    }
    final s = st.root.surname;
    return Container(
        width: widget.width ?? 372,
        decoration: BoxDecoration(color: C.deep),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
              padding: volets ? const EdgeInsets.fromLTRB(14, 8, 8, 0) : const EdgeInsets.fromLTRB(26, 22, 18, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // Dans les trois volets, le titre et le menu sont dans la barre du haut.
                if (!volets) Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                      child: Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(s.isEmpty ? tr('Mon arbre', 'My tree') : tr('Au fil des $s', 'The $s thread'),
                              maxLines: 2, overflow: TextOverflow.ellipsis, style: h2.copyWith(fontSize: 28)))),
                  GuideSpot('menu', child: widget.menu)
                ]),
                if (!volets) const SizedBox(height: 12),
                GuideSpot('centre', child: CenterPicker(st)),
                SizedBox(height: volets ? 4 : 10),
                Padding(padding: const EdgeInsets.only(right: 8), child: GuideSpot('recherche', child: _search())),
                const SizedBox(height: 8),
                if (p == null && st.front != ViewKind.frame) _tabs(),
              ])),
          const Divider(height: 1),
          if (st.assistant.waiting.isNotEmpty)
            Container(
                color: C.banner,
                padding: const EdgeInsets.fromLTRB(26, 7, 14, 7),
                child: Row(children: [
                  Expanded(child: Text(count(st.assistant.waiting.length, tr('proposition à relire', 'proposal to review'), tr('propositions à relire', 'proposals to review')), style: strong)),
                  Btn(label: tr('Relire', 'Review'), onTap: () => showProposals(context, st)),
                ])),
          if (st.highlightLabel != null) _highlightBar(),
          Expanded(
              child: p == null && st.front != ViewKind.frame && tab == PanelTab.people ? PeopleColumn(st) : Scrollbar(
                  controller: scroll,
                  child: SingleChildScrollView(
                      controller: scroll,
                      padding: volets ? const EdgeInsets.fromLTRB(14, 12, 14, 34) : const EdgeInsets.fromLTRB(26, 16, 22, 34),
                      child: p != null
                          ? PersonCard(st, p, extra: widget.trip == null || st.front != ViewKind.trip ? null : TripInfo(widget.trip!, p, onFrame: widget.onPlace))
                          : st.front == ViewKind.frame
                              ? FramePanel(st, widget.frame, widget.onExport)
                              : switch (tab) {
                                  PanelTab.lines when st.front == ViewKind.trip && widget.trip != null => TripPanel(widget.trip!, onFrame: widget.onPlace),
                                  PanelTab.lines || PanelTab.people => _lines(),
                                  PanelTab.filter => FilterPanel(st),
                                  PanelTab.sources => _sources(),
                                  PanelTab.figures => Figures(st)
                                })))
        ]));
  }

  Widget _tabs() => Wrap(spacing: 18, children: [
        for (final (t, l) in [
          if (volets) (PanelTab.people, tr('Personnes', 'People')),
          (PanelTab.lines, volets && _mapped ? st.front!.label : tr('Lignées', 'Lines')),
          (PanelTab.filter, tr('Filtrer', 'Filter')),
          (PanelTab.sources, tr('Sources', 'Sources')),
          (PanelTab.figures, tr('Chiffres', 'Figures'))
        ])
          Semantics(
              selected: tab == t,
              child: InkWell(
                  onTap: () => setState(() {
                        _tab = t;
                        openSource = null;
                      }),
                  child: GuideSpot(t == PanelTab.filter ? 'filtrer' : t == PanelTab.lines ? 'lignees' : t.name, child: Container(
                      padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(width: 3, color: tab == t ? C.red : Colors.transparent))),
                      child: Text(l, style: strong.copyWith(color: tab == t ? C.wool : C.dim))))))
      ]);

  Widget _search() => LayoutBuilder(
      builder: (_, box) => RawAutocomplete<Object>(
            textEditingController: query,
            focusNode: widget.searchFocus,
            displayStringForOption: (_) => '',
            optionsBuilder: (v) {
              final q = v.text.trim();
              if (q.isEmpty) return const [];
              // « P_N_004 » mène à la proposition, même déjà relue.
              final asked = Proposal.readRef(q);
              if (asked != null) {
                final l = [for (final x in st.assistant.proposals) if (x.id.startsWith(asked)) x];
                if (l.isNotEmpty) return l.reversed.take(8);
              }
              final n = st.bySosa(q);
              final hits = st.index.find(q);
              return [if (n != null) n, ...hits.where((p) => p != n).take(8), if (hits.length > 1) hits];
            },
            onSelected: (o) {
              final q = query.text;
              if (o is Person) {
                st.emphasize(null, const []);
                // Depuis une fiche en onglet, on ne perd pas celle que l'on lisait.
                st.arrangement == Arrangement.onglets && st.cover == Cover.data ? st.openPerson(o) : pick(st, o);
              } else if (o is Proposal) {
                showProposals(context, st, find: o.id);
              } else {
                st.unpick();
                st.emphasize(tr('« $q »', '“$q”'), o as List<Person>);
              }
              query.clear();
              widget.searchFocus.unfocus();
            },
            fieldViewBuilder: (_, c, f, submit) => TextField(
                controller: c,
                focusNode: f,
                onSubmitted: (_) => submit(),
                style: TextStyle(color: C.deep, fontWeight: FontWeight.w600),
                cursorColor: C.deep,
                decoration: InputDecoration(
                    filled: true,
                    fillColor: C.wool,
                    hoverColor: Color.lerp(C.wool, C.look.dark ? Colors.white : Colors.black, .6),
                    hintText: tr('Nom, lieu ou référence', 'Name, place or reference'),
                    hintStyle: TextStyle(color: C.inkDim),
                    prefixIcon: Icon(Icons.search, size: 20, color: C.inkDim),
                    suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                      Builder(
                          key: _clock,
                          builder: (at) => IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: tr('Favoris et fiches vues récemment (H)', 'Favourites and recently viewed (H)'),
                              icon: Icon(Icons.schedule, size: 19, color: C.inkDim),
                              onPressed: () => showSeen(context, st, at))),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: tr('Quelqu’un au hasard', 'Someone at random'),
                        icon: Icon(Icons.shuffle, size: 19, color: C.inkDim),
                        onPressed: () {
                          final all = st.tree.persons.values.toList();
                          st.select(all[Random().nextInt(all.length)]);
                        }),
                    ]))),
            optionsViewBuilder: (_, pick, options) {
              final l = options.toList();
              return Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                      color: C.wool,
                      elevation: 14,
                      borderRadius: BorderRadius.circular(6),
                      child: SizedBox(
                          width: box.maxWidth,
                          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(5), children: [
                            for (var i = 0; i < l.length; i++)
                              Builder(builder: (ctx) {
                                final o = l[i], on = AutocompleteHighlightedOption.of(ctx) == i;
                                return InkWell(
                                    onTap: () => pick(o),
                                    child: Container(
                                        color: on ? C.deep.withValues(alpha: .13) : null,
                                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                                        child: o is Person
                                            ? Row(children: [
                                                SexMark(o.sex, color: C.cloth),
                                                const SizedBox(width: 9),
                                                Expanded(child: Text(o.name, style: strong.copyWith(color: C.deep))),
                                                Text(o.span, style: small.copyWith(color: C.inkDim))
                                              ])
                                            : o is Proposal
                                                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                                    Text('${o.id}  ${o.subject(st.tree)}', style: strong.copyWith(color: C.deep)),
                                                    Text('${o.title(st.tree)}, ${o.verdictLabel}', style: small.copyWith(color: C.inkDim))
                                                  ])
                                            : Text(tr('Montrer les ${(o as List).length} personnes trouvées', 'Show all ${o.length} people found'),
                                                style: strong.copyWith(color: C.redInk))));
                              })
                          ]))));
            },
          ));

  Widget _highlightBar() => Container(
      color: C.banner,
      padding: const EdgeInsets.fromLTRB(26, 7, 14, 7),
      child: Row(children: [
        Expanded(
            child: Text('${st.highlightLabel} : ${st.highlight.length}'.replaceFirst(' :', isFrench ? ' :' : ':'),
                style: strong, maxLines: 2, overflow: TextOverflow.ellipsis)),
        if (st.front != ViewKind.list) Btn(icon: Icons.list, tip: tr('Voir en liste', 'See as list'), onTap: () => st.show(ViewKind.list)),
        const SizedBox(width: 5),
        Btn(icon: Icons.close, tip: tr('Tout afficher', 'Show everyone'), onTap: st.clearFilter),
      ]));

  Widget _lines() {
    final n = st.tree.persons.length, who = st.root.name;
    final near = st.kinship.rootAncestors;
    final oldest = near.keys.where((p) => p.birthYear != null).fold<Person?>(null, (a, b) => a == null || b.birthYear! < a.birthYear! ? b : a);
    final walls = brickWalls(st.root).take(6).toList();
    final sites = widget.sites;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (st.highlightLabel != null && st.front != ViewKind.list) ...[
        for (final p in ([...st.highlight]..sort((a, b) => a.sortKey.compareTo(b.sortKey))).take(60)) PersonRow(st, p),
        if (st.highlight.length > 60) Padding(padding: const EdgeInsets.all(8), child: Text(tr('La liste complète est dans la vue Liste.', 'The full list is in the List view.'), style: small)),
      ] else ...[
        if (st.front == ViewKind.map && sites != null && st.gazetteer != null) ...[
          Text(tr('${count(sites.all.length, 'lieu', 'lieux')} sur la carte. Cliquez sur l’un d’eux pour voir qui y a vécu.',
              '${count(sites.all.length, 'place', 'places')} on the map. Click one to see who lived there.')),
          if (sites.unknown.isNotEmpty) ...[
            Section(tr('Lieux à situer', 'Places to locate'), note: tr('L’atlas ne les reconnaît pas. Indiquez leur commune actuelle.', 'The atlas does not know them. Give their present-day town.')),
            for (final e in (sites.unknown.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(40))
              RowTap(onTap: () => locatePlace(context, st, e.key), child: Row(children: [Expanded(child: Text(e.key, style: strong)), Text('${e.value}', style: small)])),
          ],
        ] else
          Text(n == 1
              ? tr('Votre arbre commence ici. Ouvrez la fiche de $who pour ajouter ses parents.', 'Your tree starts here. Open $who’s card to add parents.')
              : tr('$n personnes. Un clic tire le fil rouge jusqu’à $who, un double clic change la personne centrale.',
                  '$n people. Click to pull the red thread to $who, double-click to change the central person.')),
        if (n == 1) Padding(padding: const EdgeInsets.only(top: 12), child: PersonRow(st, st.root)),
        if (st.lines.isNotEmpty) ...[
          Section(tr('Les lignées', 'The lines'), note: tr('La laine change de couleur là où les branches se séparent.', 'The wool changes colour where branches part.')),
          for (final l in st.lines) LineRow(st, l),
          for (final x in st.tree.lineSheets)
            if (x.head == null) RowTap(onTap: () => showLooseLine(context, st, x), child: Row(children: [Expanded(child: Text(x.name, style: strong)), Text(tr('sans ancêtre', 'no ancestor'), style: small)])),
        ],
        if (oldest != null && oldest != st.root) ...[
          Section(tr('Le plus ancien ancêtre daté', 'Earliest dated ancestor')),
          PersonRow(st, oldest),
        ],
        if (walls.isNotEmpty && n > 1) ...[
          Section(tr('Où l’arbre peut pousser', 'Where the tree can grow'), note: tr('Les ancêtres les plus proches dont il manque un parent.', 'The closest ancestors missing a parent.')),
          for (final (p, _) in walls) PersonRow(st, p),
        ],
      ]
    ]);
  }

  Widget _sources() {
    final src = st.tree.sources[openSource];
    if (src != null) {
      final about = [src.author, src.publication, src.where].nonNulls.join('\n');
      final uses = [...src.uses];
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Btn(icon: Icons.arrow_back, label: tr('Toutes les sources', 'All sources'), onTap: () => setState(() => openSource = null)),
        const SizedBox(height: 14),
        SelectableText(src.title, style: h2.copyWith(fontSize: 22)),
        if (about.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Linked(about)),
        if (src.text != null) Padding(padding: const EdgeInsets.only(top: 10), child: Linked(src.text!, style: const TextStyle())),
        const SizedBox(height: 12),
        Wrap(spacing: 7, runSpacing: 7, children: [
          Btn(icon: Icons.edit_outlined, label: tr('Modifier', 'Edit'), onTap: () => editSource(context, st, src)),
          Btn(icon: Icons.add_photo_alternate_outlined, label: tr('Ajouter un média', 'Add media'), onTap: () => pickMedia(context, st, src)),
          Register.of(src) == null
              ? Btn(icon: Icons.menu_book, label: tr('En faire un registre', 'Make it a register'), tip: tr('Noter les images lues et voir qui y chercher', 'Record which images were read and see whom to look for'), onTap: () => editRegister(context, st, source: src))
              : Btn(icon: Icons.menu_book, label: tr('Ouvrir le registre', 'Open the register'), onTap: () => showRegister(context, st, src.id)),
          Btn(
              label: tr('Supprimer', 'Delete'),
              danger: true,
              onTap: () {
                st.edit(tr('Source supprimée', 'Source deleted'), (e) => e.delete(src.id));
                setState(() => openSource = null);
              }),
        ]),
        if (src.media.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: MediaGrid(st, src)),
        Section(tr('Citée par', 'Cited by')),
        for (final x in st.tree.lineSheets)
          if (x.citations.any((c) => c.sourceId == src.id))
            RowTap(onTap: () => x.head == null ? showLooseLine(context, st, x) : showLine(context, st, x.head!), child: Row(children: [Icon(Icons.shield_outlined, size: 16, color: C.dim), const SizedBox(width: 8), Expanded(child: Text(x.name, style: strong))])),
        if (uses.isEmpty && !st.tree.lineSheets.any((x) => x.citations.any((c) => c.sourceId == src.id))) Text(tr('Aucune fiche pour l’instant.', 'No records yet.'), style: small),
        for (final (r, c, e) in uses.take(200))
          for (final p in r is Person ? [r] : (r as Family).partners.take(1))
            RowTap(
                onTap: () => pick(st, p),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [SexMark(p.sex, color: lineColor(st, p)), const SizedBox(width: 10), Expanded(child: Text(p.name, style: strong)), Text(e?.symbol ?? '', style: strong)]),
                  if (c.page != null || e != null)
                    Padding(padding: const EdgeInsets.only(left: 20), child: Text([e?.label, c.page, if (c.hasImage) tr('image', 'image')].nonNulls.join(', '), style: small, maxLines: 2, overflow: TextOverflow.ellipsis)),
                ])),
      ]);
    }
    final all = st.tree.sources.values.toList()..sort((a, b) => b.uses.length.compareTo(a.uses.length));
    final done = st.tree.persons.values.where((p) => p.sourced).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr('$done fiches sur ${st.tree.persons.length} s’appuient sur une source.', '$done of ${st.tree.persons.length} records rest on a source.')),
      const SizedBox(height: 12),
      Btn(icon: Icons.add, label: tr('Nouvelle source', 'New source'), onTap: () => editSource(context, st, null)),
      const SizedBox(height: 10),
      for (final s in all)
        RowTap(
            onTap: () => setState(() => openSource = s.id),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: Text(s.title, style: strong)), const SizedBox(width: 8), Text('${s.uses.length}', style: small)])),
    ]);
  }
}

class _Twist extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    for (var x = -4.0; x < s.width + 6; x += 6) {
      c.drawLine(Offset(x, s.height), Offset(x + 6, 0), Paint()..color = const Color(0x44000000)..strokeWidth = 2.2);
    }
  }

  @override
  bool shouldRepaint(_) => false;
}

/// La personne centrale, toujours visible et changée en deux gestes.
class CenterPicker extends StatelessWidget {
  final AppState st;
  const CenterPicker(this.st, {super.key});

  Future<void> choose(BuildContext context) => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
          title: Text(tr('Qui mettre au centre ?', 'Who goes in the centre?')),
          content: SizedBox(
              width: 440,
              height: 380,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const SizedBox(height: 6),
                PersonPicker(st, autofocus: true, label: tr('Nom, lieu ou année', 'Name, place or year'), onPick: (p) {
                  Navigator.pop(ctx);
                  st.center(p);
                }),
                Section(tr('Autour de ${st.root.firstName}', 'Around ${st.root.firstName}')),
                Expanded(
                    child: ListView(children: [
                  for (final p in {...st.root.parents, ...st.root.partners, ...st.root.children, ...st.root.siblings})
                    PersonRow(st, p, onTap: () {
                      Navigator.pop(ctx);
                      st.center(p);
                    })
                ])),
              ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Fermer', 'Close')))]));

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
            child: Tooltip(
                message: tr('Changer la personne centrale (C)', 'Change the central person (C)'),
                child: RowTap(
                    padding: const EdgeInsets.fromLTRB(0, 6, 6, 6),
                    onTap: () => choose(context),
                    child: Row(children: [
                      Icon(Icons.my_location, size: 17, color: C.red),
                      const SizedBox(width: 9),
                      Flexible(child: Text(st.root.name, style: strong, overflow: TextOverflow.ellipsis)),
                      Icon(Icons.arrow_drop_down, color: C.dim),
                    ])))),
        if (st.canGoBack) Btn(icon: Icons.arrow_back, tip: tr('Remettre ${st.lastCenter!.name} au centre', 'Make ${st.lastCenter!.name} central again'), onTap: st.centerBack),
        const SizedBox(width: 8),
      ]);
}

class FilterPanel extends StatelessWidget {
  final AppState st;
  const FilterPanel(this.st, {super.key});
  @override
  Widget build(BuildContext context) {
    final f = st.filter;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          f.isEmpty
              ? tr('Les critères se combinent et s’appliquent à toutes les vues et aux chiffres.', 'Criteria combine and apply to every view and to the figures.')
              : count(st.highlight.length, tr('personne correspond', 'person matches'), tr('personnes correspondent', 'people match')),
          style: f.isEmpty ? null : strong),
      const SizedBox(height: 14),
      FilterFields(st),
      const SizedBox(height: 12),
      SavedFilters(st),
      if (!f.isEmpty) ...[
        const SizedBox(height: 10),
        for (final p in ([...st.highlight]..sort((a, b) => a.sortKey.compareTo(b.sortKey))).take(40)) PersonRow(st, p),
        if (st.highlight.length > 40) Btn(icon: Icons.list, label: tr('Voir toute la liste', 'See the full list'), onTap: () => st.show(ViewKind.list)),
      ]
    ]);
  }
}

/// Les critères du filtre commun, pour l'onglet Filtrer et pour les chiffres.
class FilterFields extends StatefulWidget {
  final AppState st;
  const FilterFields(this.st, {super.key});
  @override
  State<FilterFields> createState() => _FilterFieldsState();
}

class _FilterFieldsState extends State<FilterFields> {
  final c = {for (final k in ['surname', 'given', 'place', 'job', 'from', 'to']) k: TextEditingController()};
  AppState get st => widget.st;
  late PeopleFilter _seen = st.filter;

  void _read() {
    final f = _seen = st.filter;
    final now = {'surname': f.surname, 'given': f.given, 'place': f.place, 'job': f.job, 'from': '${f.from ?? ''}', 'to': '${f.to ?? ''}'};
    now.forEach((k, v) => c[k]!.text = v);
  }

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void dispose() {
    for (final x in c.values) {
      x.dispose();
    }
    super.dispose();
  }

  void _apply() {
    st.filter
      ..surname = c['surname']!.text
      ..given = c['given']!.text
      ..place = c['place']!.text
      ..job = c['job']!.text
      ..from = int.tryParse(c['from']!.text)
      ..to = int.tryParse(c['to']!.text);
    st.applyFilter();
  }

  void _set(void Function(PeopleFilter f) change) {
    change(st.filter);
    _apply();
  }

  @override
  Widget build(BuildContext context) {
    final f = st.filter;
    // Remplacé d'ailleurs (« Tout afficher », une lignée…) : les champs suivent.
    if (!identical(_seen, f)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted && !identical(_seen, st.filter) ? _read() : null);
    }
    Widget box(String k, String label) => TextField(controller: c[k], onChanged: (_) => _apply(), decoration: InputDecoration(labelText: label));
    Widget chip(String l, bool on, void Function(PeopleFilter) change) => Semantics(selected: on, child: Btn(label: l, on: on, onTap: () => _set(change)));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ConditionsLine(st),
      box('surname', tr('Nom ou référence', 'Surname or reference')),
      const SizedBox(height: 9),
      box('given', tr('Prénom', 'Given name')),
      const SizedBox(height: 9),
      box('place', tr('Lieu', 'Place')),
      const SizedBox(height: 9),
      box('job', tr('Profession', 'Occupation')),
      const SizedBox(height: 9),
      Row(children: [
        Expanded(child: box('from', tr('En vie après', 'Alive after'))),
        const SizedBox(width: 9),
        Expanded(child: box('to', tr('et avant', 'and before')))
      ]),
      const SizedBox(height: 14),
      Wrap(spacing: 7, runSpacing: 7, children: [
        chip(tr('Ancêtres directs (Sosa)', 'Direct ancestors (Sosa)'), f.direct, (f) => f.direct = !f.direct),
        chip(tr('Femmes', 'Women'), f.sex == 'F', (f) => f.sex = f.sex == 'F' ? null : 'F'),
        chip(tr('Hommes', 'Men'), f.sex == 'M', (f) => f.sex = f.sex == 'M' ? null : 'M'),
        chip(tr('En vie aujourd’hui', 'Living today'), f.living, (f) => f.living = !f.living),
        chip(tr('Avec média', 'With media'), f.withMedia, (f) => f.withMedia = !f.withMedia),
      ]),
      Section(tr('Fiches à compléter', 'Records to complete')),
      Wrap(spacing: 7, runSpacing: 7, children: [
        for (final g in Gap.values) chip(PeopleFilter.gapLabel(g), f.gaps.contains(g), (f) => f.gaps.contains(g) ? f.gaps.remove(g) : f.gaps.add(g))
      ]),
      if (st.lines.length > 1) ...[
        Section(tr('Lignée', 'Line')),
        Wrap(spacing: 7, runSpacing: 7, children: [for (final l in st.lines) chip(l.head.name, f.line == l.index, (f) => f.line = f.line == l.index ? null : l.index)]),
      ],
    ]);
  }
}

class Figures extends StatefulWidget {
  final AppState st;
  const Figures(this.st, {super.key});
  @override
  State<Figures> createState() => _FiguresState();
}

class _FiguresState extends State<Figures> {
  AppState get st => widget.st;
  bool filtering = false;

  @override
  Widget build(BuildContext context) {
    final all = st.tree.persons.values, people = st.matching ?? all, filtered = st.matching != null;
    final near = st.kinship.rootAncestors;
    final gens = near.values.fold(0, max);
    Widget big(String n, String l) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(n, style: const TextStyle(fontSize: 31, fontWeight: FontWeight.w800, height: 1)),
          const SizedBox(height: 4),
          Text(l, style: small.copyWith(fontSize: 13, height: 1.25))
        ]));
    Widget bars(String kind, List<(String, List<Person>)> rows) {
      if (rows.isEmpty) return Text(tr('Rien de saisi.', 'Nothing recorded.'), style: small);
      final top = rows.map((r) => r.$2.length).reduce(max);
      return Column(children: [
        for (final (n, l) in rows)
          RowTap(
              on: st.bar == '$kind:$n',
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 6),
              onTap: () => st.toggleBar('$kind:$n', n, l),
              child: Row(children: [
                SizedBox(width: 118, child: Text(n, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5))),
                const SizedBox(width: 8),
                Expanded(
                    child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                            widthFactor: max(.01, l.length / top),
                            child: Container(
                                height: 11,
                                decoration: BoxDecoration(
                                    color: st.bar == '$kind:$n' ? C.red : C.wool, borderRadius: const BorderRadius.horizontal(right: Radius.circular(4))))))),
                SizedBox(width: 40, child: Text('${l.length}', textAlign: TextAlign.right, style: small)),
              ]))
      ]);
    }

    final cover = <(String, List<Person>)>[];
    for (var g = 1; g <= min(gens, 10); g++) {
      cover.add((tr('Génération $g', 'Generation $g'), [for (final e in near.entries) if (e.value == g) e.key]));
    }
    final births = <int, List<Person>>{};
    for (final p in people) {
      final y = p.birthYear;
      if (y != null) (births[y ~/ 50 * 50] ??= []).add(p);
    }
    final ages = [for (final p in people) if (p.birthYear != null && p.deathYear != null && p.deathYear! >= p.birthYear!) p.deathYear! - p.birthYear!]..sort();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        big('${people.length}', filtered ? tr('sur ${all.length} personnes', 'of ${all.length} people') : people.length == 1 ? tr('personne', 'person') : tr('personnes', 'people')),
        if (!filtered) big('$gens', tr('générations d’ancêtres', 'generations of ancestors')),
        if (ages.isNotEmpty) big('${ages[ages.length ~/ 2]}', tr('ans, âge médian au décès', 'years, median age at death')),
      ]),
      const SizedBox(height: 16),
      Wrap(spacing: 7, runSpacing: 7, children: [
        Semantics(
            expanded: filtering,
            child: Btn(icon: filtering ? Icons.expand_less : Icons.tune, label: filtering ? tr('Replier les filtres', 'Hide filters') : tr('Filtrer les chiffres', 'Filter the figures'), onTap: () => setState(() => filtering = !filtering))),
        if (filtered) Btn(icon: Icons.close, label: tr('Effacer les critères', 'Clear criteria'), onTap: st.clearFilter),
      ]),
      if (filtering) Padding(padding: const EdgeInsets.only(top: 14), child: FilterFields(st)),
      if (people.isEmpty)
        Padding(padding: const EdgeInsets.only(top: 18), child: Text(tr('Personne ne correspond à ces critères.', 'Nobody matches these criteria.')))
      else ...[
        const SizedBox(height: 14),
        _birthdays(people),
        // La part d'ancêtres trouvés n'a de sens que sur l'arbre entier.
        if (!filtered) ...[
          Section(tr('L’arbre est-il complet ?', 'How complete is the tree?'), note: tr('Part des ancêtres possibles déjà trouvés.', 'Share of possible ancestors already found.')),
          for (var g = 1; g <= cover.length; g++)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  SizedBox(width: 118, child: Text(cover[g - 1].$1, style: const TextStyle(fontSize: 14.5))),
                  const SizedBox(width: 14),
                  Expanded(
                      child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(value: min(1, cover[g - 1].$2.length / pow(2, g)), minHeight: 11, color: C.wool, backgroundColor: C.lift))),
                  SizedBox(width: 78, child: Text(tr('${cover[g - 1].$2.length} sur ${1 << g}', '${cover[g - 1].$2.length} of ${1 << g}'), textAlign: TextAlign.right, style: small)),
                ])),
        ],
        Section(tr('Naissances', 'Births'), note: tr('Par demi-siècle. Cliquez sur une barre pour voir ces personnes.', 'By half-century. Click a bar to see those people.')),
        bars('naissance', [for (final y in births.keys.toList()..sort()) ('$y-${y + 49}', births[y]!)]),
        Section(tr('Noms de famille', 'Surnames')),
        bars('nom', tally(people, (p) => [p.surname], top: 10)),
        Section(tr('Prénoms', 'Given names')),
        bars('prenom', tally(people, (p) => [if (p.given.isNotEmpty) p.firstName])),
        Section(tr('Professions', 'Occupations')),
        bars('metier', tally(people, (p) => p.occupations)),
        Section(tr('Lieux de naissance', 'Birthplaces')),
        bars('lieu', tally(people, (p) => [if (p.birthPlace != null) shortPlace(p.birthPlace!)])),
      ],
    ]);
  }

  Widget _birthdays(Iterable<Person> people) {
    final now = DateTime.now(), l = birthdaysOn(now, people);
    return Fold(st, 'anniversaires', tr('Anniversaires d’aujourd’hui', 'Today’s birthdays'), count: '${l.length}', open: l.isNotEmpty, children: [
      if (l.isEmpty) Text(tr('Aucune naissance connue un ${DayDate(now.year, now.month, now.day).label.replaceFirst(' ${now.year}', '')}.', 'No known birth on ${DayDate(now.year, now.month, now.day).label.replaceFirst(' ${now.year}', '')}.'), style: small),
      for (final p in l)
        PersonRow(st, p,
            tie: switch (now.year - p.birthYear!) {
              0 => tr('né${p.isFemale ? 'e' : ''} aujourd’hui', 'born today'),
              final n when p.maybeLiving => tr('$n ans', 'turns $n'),
              final n => tr('né${p.isFemale ? 'e' : ''} il y a $n ans', 'born $n years ago'),
            }),
    ]);
  }
}

class FramePanel extends StatefulWidget {
  final AppState st;
  final FrameOptions o;
  final VoidCallback onExport;
  const FramePanel(this.st, this.o, this.onExport, {super.key});
  @override
  State<FramePanel> createState() => _FramePanelState();
}

class _FramePanelState extends State<FramePanel> {
  late final title = TextEditingController(text: widget.o.title ?? defaultTitle(widget.st));
  late final sub = TextEditingController(text: widget.o.subtitle ?? defaultSubtitle(widget.st));
  late String _root = widget.st.root.id;

  @override
  Widget build(BuildContext context) {
    final o = widget.o;
    if (_root != widget.st.root.id) {
      _root = widget.st.root.id;
      title.text = defaultTitle(widget.st);
      sub.text = defaultSubtitle(widget.st);
      o.title = o.subtitle = null;
    } else if (o.subtitle == null) {
      sub.text = defaultSubtitle(widget.st);
    }
    return ListenableBuilder(
        listenable: o,
        builder: (_, __) {
          Widget pick<T>(String label, List<(T, String)> all, T now, void Function(T) set) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Section(label),
                Wrap(spacing: 7, runSpacing: 7, children: [
                  for (final (v, l) in all) Semantics(selected: v == now, child: Btn(label: l, on: v == now, onTap: () => o.set(() => set(v))))
                ])
              ]);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('L’ascendance de ${widget.st.root.name}, peinte pour être accrochée. Une branche est aussi épaisse que la lignée qu’elle porte.',
                'The ancestry of ${widget.st.root.name}, painted to hang on a wall. A branch is as thick as the line it carries.')),
            const SizedBox(height: 14),
            Btn(icon: Icons.ios_share, label: tr('Exporter l’image', 'Export the picture'), on: true, onTap: widget.onExport),
            const SizedBox(height: 18),
            TextField(controller: title, onChanged: (v) => o.set(() => o.title = v), decoration: InputDecoration(labelText: tr('Titre', 'Title'))),
            const SizedBox(height: 9),
            TextField(controller: sub, maxLines: 2, minLines: 1, onChanged: (v) => o.set(() => o.subtitle = v), decoration: InputDecoration(labelText: tr('Sous-titre', 'Subtitle'))),
            pick(tr('Encre et papier', 'Ink and paper'), [for (var i = 0; i < palettes.length; i++) (i, tr(palettes[i].fr, palettes[i].en))], o.palette, (v) => o.palette = v),
            pick(tr('Format', 'Shape'), [for (var i = 0; i < shapes.length; i++) (i, shapeName(i))], o.shape, (v) => o.shape = v),
            pick(tr('Noms écrits', 'Names shown'), [
              (-1, tr('Aucun', 'None')), (2, tr('Grands-parents', 'Grandparents')), (4, tr('4 générations', '4 generations')), (30, tr('Tous ceux qui tiennent', 'All that fit'))
            ], o.names, (v) => o.names = v),
            pick(tr('Cadre', 'Frame'), [(Wood.black, tr('Noir', 'Black')), (Wood.oak, tr('Chêne', 'Oak')), (Wood.gold, tr('Doré', 'Gold')), (Wood.none, tr('Sans', 'None'))], o.wood, (v) => o.wood = v),
            const SizedBox(height: 8),
            _Switch(tr('Passe-partout', 'Mat'), o.mat, (v) => o.set(() => o.mat = v)),
            _Switch(tr('Portraits des proches', 'Portraits of close ancestors'), o.portraits, (v) => o.set(() => o.portraits = v)),
          ]);
        });
  }
}

class _Switch extends StatelessWidget {
  final String label;
  final bool value;
  final void Function(bool) set;
  const _Switch(this.label, this.value, this.set);
  @override
  Widget build(BuildContext context) => SwitchListTile(
      title: Text(label, style: strong), value: value, onChanged: set, contentPadding: EdgeInsets.zero, dense: true, activeColor: C.wool, activeTrackColor: C.red);
}

/// Une lignée : sa couleur ou son image, et l'accès à sa fiche.
class LineRow extends StatelessWidget {
  final AppState st;
  final Lineage l;
  const LineRow(this.st, this.l, {super.key});
  @override
  Widget build(BuildContext context) {
    final wool = Container(
        width: 34,
        height: 10,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: C.lines[l.index % 6], borderRadius: BorderRadius.circular(5)),
        child: CustomPaint(painter: _Twist()));
    return Row(children: [
      Expanded(
          child: RowTap(
              on: st.filter.line == l.index,
              onTap: () {
                final on = st.filter.line == l.index;
                st.filter = PeopleFilter()..line = on ? null : l.index;
                st.applyFilter();
              },
              child: Row(children: [
                Column(mainAxisSize: MainAxisSize.min, children: [LineFace(st, l.head, plain: const SizedBox.shrink()), if (sheetOf(st.tree, l.head)?.image != null) const SizedBox(height: 4), wool]),
                const SizedBox(width: 12),
                Expanded(child: Text(l.head.name, style: strong)),
                Text('${l.members.length}', style: small)
              ]))),
      const SizedBox(width: 4),
      Btn(icon: Icons.shield_outlined, tip: tr('Fiche de la lignée : image et histoire', 'Line sheet: picture and story'), onTap: () => showLine(context, st, l.head)),
    ]);
  }
}
