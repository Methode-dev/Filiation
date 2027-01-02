/// La disposition à trois volets : la barre du haut, la liste à gauche, les
/// onglets du centre et les proches, les outils à droite, l'état en bas.
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/tree.dart';
import 'arrangement.dart';
import 'deed_view.dart';
import 'forms.dart';
import 'guide_spots.dart';
import 'person_card.dart';
import 'state.dart';
import 'tabs_view.dart';
import 'theme.dart';

/// La place que prend chaque volet, et ceux qui tiennent dans [width].
class Panes {
  final double left, right;
  final bool showsLeft, showsRight;
  const Panes._(this.left, this.right, this.showsLeft, this.showsRight);

  /// [wantsLeft] et [wantsRight] : ouvert ou fermé à la main, nul sinon. Dans une
  /// petite fenêtre, le volet de droite se replie d'abord, celui de gauche ensuite ;
  /// ouvrir l'un replie alors l'autre.
  factory Panes(double width, double growth, {bool? wantsLeft, bool? wantsRight}) {
    final more = 40 * (growth - 1), left = 300 + more, right = 280 + more, centre = 400 + 120 * growth;
    final both = width - left - right >= centre;
    var l = wantsLeft ?? (width - left >= centre * .85), r = wantsRight ?? both;
    if (l && r && !both) wantsRight == true && wantsLeft != true ? l = false : r = false;
    return Panes._(left, right, l, r);
  }
}

// ---------------------------------------------------------------- en haut

class PanesToolbar extends StatelessWidget {
  final AppState st;
  final Widget menu;
  final Panes panes;
  final VoidCallback onExport, onLeft, onRight;
  const PanesToolbar(this.st, {super.key, required this.menu, required this.panes, required this.onExport, required this.onLeft, required this.onRight});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final named = box.maxWidth > 980 * textGrowth(context);
        String? label(String s) => named ? s : null;
        final back = tr('Précédent', 'Back'), next = tr('Suivant', 'Forward');
        return Container(
            color: C.deep,
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
            child: Row(children: [
              GuideSpot('menu', child: menu),
              const SizedBox(width: 7),
              Btn(icon: Icons.view_sidebar_outlined, tip: panes.showsLeft ? tr('Cacher la liste', 'Hide the list') : tr('Montrer la liste', 'Show the list'), on: panes.showsLeft, onTap: onLeft),
              Expanded(
                  child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(children: [
                        Btn(icon: Icons.arrow_back, label: label(back), tip: tr('Revenir à la personne précédente', 'Go back to the previous person'), onTap: st.canStep(-1) ? () => st.step(-1) : null),
                        const SizedBox(width: 7),
                        Btn(icon: Icons.arrow_forward, label: label(next), tip: tr('Aller à la personne suivante', 'Go forward to the next person'), onTap: st.canStep(1) ? () => st.step(1) : null),
                        const SizedBox(width: 7),
                        Btn(icon: Icons.my_location, label: label(tr('Racine', 'Root')), tip: tr('Afficher ${st.root.name}, la personne centrale', 'Show ${st.root.name}, the central person'), onTap: () => st.select(st.root)),
                        const SizedBox(width: 20),
                        GuideSpot('ajouter', child: AddMenu(st, st.shown)),
                        const SizedBox(width: 7),
                        Btn(icon: Icons.edit_outlined, label: label(tr('Modifier', 'Edit')), tip: tr('Modifier la fiche de ${st.shown.name}', 'Edit ${st.shown.name}’s record'), onTap: () => editPerson(context, st, st.shown)),
                        const SizedBox(width: 7),
                        Btn(icon: Icons.history_edu, label: label(tr('Saisir un acte', 'Enter a record')), tip: tr('Saisir un acte', 'Enter a record'), onTap: () => showDeed(context, st)),
                        const SizedBox(width: 20),
                        GuideSpot('exporter', child: Btn(icon: Icons.ios_share, label: label(tr('Exporter', 'Export')), tip: tr('Exporter et imprimer', 'Export and print'), onTap: onExport)),
                      ]))),
              Btn(icon: Icons.construction, tip: panes.showsRight ? tr('Cacher les outils', 'Hide the tools') : tr('Montrer les outils', 'Show the tools'), on: panes.showsRight, onTap: onRight),
            ]));
      });
}

// --------------------------------------------------------------- au centre

/// Les cinq onglets, puis les vues de celui qui est ouvert.
class DeskBar extends StatefulWidget {
  final AppState st;
  const DeskBar(this.st, {super.key});
  @override
  State<DeskBar> createState() => DeskBarState();
}

class DeskBarState extends State<DeskBar> {
  /// La vue à retrouver en revenant sur un onglet.
  final Map<Desk, ViewKind?> _last = {};
  AppState get st => widget.st;

  void _open(Desk d) {
    final v = _last[d];
    if (d == Desk.data) return st.showCover(Cover.data);
    if (d == Desk.family && v == null) return st.showCover(Cover.near);
    st.show(v ?? d.views.first);
  }

  /// L'onglet voisin, au clavier.
  void turn(int by) => _open(Desk.values[(deskOf(st).index + by) % Desk.values.length]);

  Widget _desk(Desk d, bool on) {
    final issues = d == Desk.search ? st.openIssues : 0;
    final face = Semantics(
        selected: on,
        button: true,
        child: InkWell(
            focusColor: C.veil(.25),
            onTap: () => on ? null : _open(d),
            child: Container(
                padding: const EdgeInsets.fromLTRB(15, 8, 15, 8),
                decoration: BoxDecoration(color: on ? C.cloth : null, border: Border(top: BorderSide(width: 3, color: on ? C.red : Colors.transparent))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(d.label, style: strong.copyWith(color: on ? C.wool : C.dim)),
                  if (issues > 0) Padding(padding: const EdgeInsets.only(left: 6), child: Text('$issues', style: small.copyWith(color: C.redSoft, fontWeight: FontWeight.w800))),
                ]))));
    return switch (d) { Desk.history => GuideSpot('epoques', child: face), Desk.graphs => GuideSpot('cadre', child: face), _ => face };
  }

  Widget _view(String label, bool on, VoidCallback f) => Semantics(
      selected: on,
      button: true,
      child: InkWell(
          borderRadius: BorderRadius.circular(5),
          focusColor: C.red.withValues(alpha: .35),
          onTap: f,
          child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(color: on ? C.wool : C.deep, borderRadius: BorderRadius.circular(5)),
              child: Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: on ? C.deep : C.dim)))));

  @override
  Widget build(BuildContext context) {
    final now = deskOf(st);
    _last[now] = st.cover == null ? st.view : null;
    return Material(
        color: C.cloth,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
              color: C.deep,
              child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: GuideSpot('vues', child: Row(children: [for (final d in Desk.values) _desk(d, d == now)])))),
          if (now != Desk.data)
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 9, 16, 3),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  if (now == Desk.family) _view(tr('Proches', 'Close family'), st.cover == Cover.near, () => st.showCover(Cover.near)),
                  for (final v in now.views)
                    _view(v == ViewKind.checks && st.openIssues > 0 ? '${v.label} (${st.openIssues})' : v.label, st.front == v, () => st.show(v)),
                ])),
        ]));
  }
}

/// Les grands-parents, les parents, la personne, ses conjoints et ses enfants.
/// Un clic affiche la personne choisie ; une case vide propose de l'ajouter.
class NearView extends StatelessWidget {
  final AppState st;
  const NearView(this.st, {super.key});

  Widget _box(BuildContext context, Person q, {bool big = false, String? note, bool tall = false}) {
    final face = st.portrait(q), side = big ? 92.0 : tall ? 46.0 : 34.0;
    final lines = [
      if (tall) ...[
        for (final (sign, e) in [('°', q.birth ?? q.baptism), ('+', q.death ?? q.burial)])
          if (e != null) [if (e.date != null) '$sign ${e.date!.short}' else sign, if (e.place != null) shortPlace(e.place!)].join(' '),
      ] else if (q.span.isNotEmpty) q.span,
      if (note != null && note.isNotEmpty) note,
    ];
    return Material(
        color: C.deep,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: BorderSide(color: C.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            focusColor: C.veil(.25),
            onTap: () => st.select(q),
            onDoubleTap: () => st.center(q),
            child: Padding(
                padding: const EdgeInsets.all(9),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (face != null) ...[_face(face, side), const SizedBox(width: 10)],
                  Padding(padding: const EdgeInsets.only(top: 5), child: SexMark(q.sex, color: lineColor(st, q))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(q.name, style: strong, maxLines: 2, overflow: TextOverflow.ellipsis),
                    for (final l in lines) Text(l, style: small, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ])),
                ]))));
  }

  static Widget _face(String file, double side) => ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: Image.file(File(file), width: side, height: side * 1.2, fit: BoxFit.cover, cacheWidth: 280, excludeFromSemantics: true, errorBuilder: (_, __, ___) => const SizedBox.shrink()));

  /// Le parent [kind] de [child] manque. Sans enfant connu, rien à proposer.
  Widget _gap(BuildContext context, Person? child, Relative kind) {
    final label = child == null
        ? ''
        : kind == Relative.father
            ? tr('Ajouter le père de ${child.firstName}', 'Add ${child.firstName}’s father')
            : tr('Ajouter la mère de ${child.firstName}', 'Add ${child.firstName}’s mother');
    return DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: C.line), borderRadius: BorderRadius.circular(6)),
        child: child == null
            ? const SizedBox(height: 44, width: double.infinity)
            : InkWell(
                borderRadius: BorderRadius.circular(6),
                focusColor: C.veil(.25),
                onTap: () => addRelative(context, st, child, kind),
                child: Padding(padding: const EdgeInsets.all(11), child: Text(label, style: small))));
  }

  Widget _parent(BuildContext context, Person? child, bool father, {bool tall = false}) {
    final q = father ? child?.father : child?.mother;
    return q != null ? _box(context, q, tall: tall) : _gap(context, child, father ? Relative.father : Relative.mother);
  }

  /// Des cases de même largeur, sur une ou deux rangées.
  Widget _row(List<Widget> cells, {int perRow = 4}) => Column(children: [
        for (var i = 0; i < cells.length; i += perRow) ...[
          if (i > 0) const SizedBox(height: 8),
          // La même hauteur pour toutes : les accolades partent du bas des cases.
          IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var k = i; k < min(i + perRow, cells.length); k++) ...[if (k > i) const SizedBox(width: 10), Expanded(child: cells[k])],
          ])),
        ]
      ]);

  Widget _self(BuildContext context, Person p) {
    final face = st.portrait(p), sosa = st.sosa[p], big = TextStyle(color: C.dim);
    return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: C.deep, border: Border.all(color: C.red, width: 2), borderRadius: BorderRadius.circular(8)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (face != null) ...[_face(face, 104), const SizedBox(width: 18)],
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text([st.kinship.relation(p), if (sosa != null) 'Sosa $sosa'].where((s) => s.isNotEmpty).join('   '), style: TextStyle(color: C.redSoft, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Semantics(header: true, child: SelectableText(p.name, style: h2)),
            if (p.occupations.isNotEmpty) Text(p.occupations.toSet().take(3).join(', '), style: big),
            for (final (sign, e) in [('°', p.birth ?? p.baptism), ('+', p.death ?? p.burial)])
              if (e != null) Text(['$sign ${e.date?.label ?? ''}'.trim(), if (e.place != null) shortPlace(e.place!)].join(', '), style: big),
            const SizedBox(height: 12),
            Wrap(spacing: 7, runSpacing: 7, children: [
              Btn(icon: st.arrangement == Arrangement.fil ? Icons.open_in_new : Icons.badge_outlined, label: tr('Ouvrir la fiche', 'Open the record'), on: true, onTap: () => openRecord(context, st)),
              if (p != st.root) Btn(icon: Icons.my_location, label: tr('Mettre au centre', 'Make central'), onTap: () => st.center(p)),
            ]),
          ])),
        ]));
  }

  Widget _heading(String title, String tip, VoidCallback add) => Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(children: [Expanded(child: Semantics(header: true, child: Text(title, style: h3))), Btn(icon: Icons.add, tip: tip, onTap: add)]));

  @override
  Widget build(BuildContext context) {
    final p = st.shown, f = p.father, m = p.mother;
    return LayoutBuilder(builder: (_, box) {
      final k = textGrowth(context), four = box.maxWidth > 760 * k, two = box.maxWidth > 330 * k;
      final unions = p.families, many = unions.where((u) => u.other(p) != null).length > 1;
      final partners = [
        for (final (i, u) in unions.indexed)
          if (u.other(p) case final q?)
            _box(context, q, note: [if (many) tr('Union ${i + 1}', 'Union ${i + 1}'), u.marriage?.date?.label, if (u.marriage?.place != null) shortPlace(u.marriage!.place!)].nonNulls.where((s) => s.isNotEmpty).join(', ')),
      ];
      final children = [
        for (final (i, u) in unions.indexed)
          for (final c in [...u.children]..sort(byBirth)) _box(context, c, note: many ? tr('Union ${i + 1}', 'Union ${i + 1}') : null),
      ];
      Widget column(String title, String none, String tip, Relative kind, List<Widget> l) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _heading(l.isEmpty ? none : title, tip, () => addRelative(context, st, p, kind)),
            for (final w in l) Padding(padding: const EdgeInsets.only(bottom: 8), child: w),
          ]);
      final left = column(count(partners.length, tr('conjoint', 'partner'), tr('conjoints', 'partners')), tr('Aucun conjoint', 'No partner'), tr('Ajouter un conjoint', 'Add a partner'), Relative.partner, partners);
      final right = column(count(children.length, tr('enfant', 'child'), tr('enfants', 'children')), tr('Aucun enfant', 'No children'), tr('Ajouter un enfant', 'Add a child'), Relative.child, children);
      final parents = [_parent(context, p, true, tall: true), _parent(context, p, false, tall: true)];
      final grand = [_parent(context, f, true), _parent(context, f, false), _parent(context, m, true), _parent(context, m, false)];
      return SingleChildScrollView(
          key: ValueKey('proches-${p.id}'),
          padding: const EdgeInsets.fromLTRB(16, 10, 66, 60),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Sur une seule colonne, la personne d'abord : ses ancêtres la
            // pousseraient hors de la fenêtre.
            if (!two) ...[
              _self(context, p),
              Section(tr('Parents', 'Parents')),
              _row(parents, perRow: 1),
              Section(tr('Grands-parents', 'Grandparents')),
              _row(grand, perRow: 1),
            ] else ...[
              _row(grand, perRow: four ? 4 : 2),
              _Tie(four ? 2 : 0),
              _row(parents, perRow: 2),
              const _Tie(1),
              _self(context, p),
            ],
            const SizedBox(height: 18),
            if (two) Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: left), const SizedBox(width: 18), Expanded(child: right)]) else ...[left, const SizedBox(height: 10), right],
          ]));
    });
  }
}

/// Les accolades entre deux rangées : deux parents vers leur enfant, [n] fois.
class _Tie extends StatelessWidget {
  final int n;
  const _Tie(this.n);
  @override
  Widget build(BuildContext context) => SizedBox(height: n == 0 ? 12 : 20, width: double.infinity, child: n == 0 ? null : CustomPaint(painter: _TiePaint(n, C.red)));
}

class _TiePaint extends CustomPainter {
  final int n;
  final Color ink;
  const _TiePaint(this.n, this.ink);
  @override
  void paint(Canvas c, Size s) {
    final pen = Paint()..color = ink..style = PaintingStyle.stroke..strokeWidth = 2, w = s.width / n, mid = s.height / 2;
    for (var i = 0; i < n; i++) {
      c.drawPath(
          Path()
            ..moveTo(w * (i + .25), 0)
            ..lineTo(w * (i + .25), mid)
            ..lineTo(w * (i + .75), mid)
            ..lineTo(w * (i + .75), 0)
            ..moveTo(w * (i + .5), mid)
            ..lineTo(w * (i + .5), s.height),
          pen);
    }
  }

  @override
  bool shouldRepaint(_TiePaint o) => o.n != n || o.ink != ink;
}

// ---------------------------------------------------------------- à gauche

/// Tout le monde par ordre alphabétique, ou les personnes que retient le filtre.
class PeopleColumn extends StatefulWidget {
  final AppState st;
  const PeopleColumn(this.st, {super.key});
  @override
  State<PeopleColumn> createState() => _PeopleColumnState();
}

class _PeopleColumnState extends State<PeopleColumn> {
  final _scroll = ScrollController();
  List<Person> _rows = const [];
  Object? _from, _shown;
  AppState get st => widget.st;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// La personne affichée reste sous les yeux.
  void _follow(double extent) {
    final now = (st.shown.id, _from);
    if (_shown == now) return;
    _shown = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final i = _rows.indexOf(st.shown);
      if (!mounted || i < 0 || !_scroll.hasClients) return;
      final p = _scroll.position, at = i * extent;
      if (at < p.pixels || at + extent > p.pixels + p.viewportDimension) _scroll.jumpTo((at - p.viewportDimension / 2).clamp(0, p.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    final from = (st.tree, st.highlightLabel == null ? null : st.highlight);
    if (_from != from) {
      _from = from;
      _rows = [...from.$2 ?? st.tree.persons.values]..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    }
    final double extent = 12 + 20 * max<double>(1, textGrowth(context));
    _follow(extent);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(22, 8, 14, 4), child: Text(count(_rows.length, tr('personne', 'person'), tr('personnes', 'people')), style: small)),
      Expanded(
          child: Scrollbar(
              controller: _scroll,
              child: ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
                  itemExtent: extent,
                  itemCount: _rows.length,
                  itemBuilder: (_, i) {
                    final p = _rows[i], on = p == st.shown;
                    return Semantics(
                        selected: on,
                        child: RowTap(
                            on: on,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            onTap: () => st.select(p),
                            onDoubleTap: () => st.center(p),
                            child: Row(children: [
                              SexMark(p.sex, color: lineColor(st, p)),
                              const SizedBox(width: 9),
                              Expanded(child: Text(p.surname.isEmpty ? p.name : '${p.surname} ${p.given}', maxLines: 1, overflow: TextOverflow.ellipsis, style: on ? strong : null)),
                              if (p.birthYear != null) Padding(padding: const EdgeInsets.only(left: 6), child: Text('${p.birthYear}', style: small)),
                            ])));
                  }))),
    ]);
  }
}

// ----------------------------------------------------------------- à droite

/// Aller d'un proche à l'autre, les favoris, la parenté et un résumé.
class ToolPane extends StatelessWidget {
  final AppState st;
  final double width;

  /// Ce que la vue dit de la personne choisie : son parcours, dans « Époques ».
  final Widget? extra;
  const ToolPane(this.st, {super.key, required this.width, this.extra});

  /// L'ancêtre au numéro Sosa voisin, parmi ceux que l'arbre connaît.
  Person? _ancestor(int by) {
    final here = st.sosa[st.shown];
    if (here == null) return null;
    Person? best;
    BigInt? at;
    for (final MapEntry(key: p, value: n) in st.sosa.entries) {
      if (by > 0 ? n > here && (at == null || n < at) : n < here && (at == null || n > at)) (best, at) = (p, n);
    }
    return best;
  }

  Widget _go(String label, List<Person> to) {
    final first = to.firstOrNull;
    if (to.length > 1) return MenuBtn(label: '$label (${to.length})', items: [for (final q in to) ('${q.name}  ${q.span}', () => st.select(q))]);
    return Btn(label: label, tip: first?.name, onTap: first == null ? null : () => st.select(first));
  }

  List<(String, String, Iterable<Person>)> _kin(Person p) {
    final uncles = {for (final q in p.parents) ...q.siblings}, grand = {for (final q in p.parents) ...q.parents};
    return [
      ('grands-parents', tr('Grands-parents', 'Grandparents'), grand),
      ('parents', tr('Parents', 'Parents'), p.parents),
      ('fratrie', tr('Frères et sœurs', 'Siblings'), p.siblings),
      ('conjoints', tr('Conjoints', 'Partners'), p.partners.toSet()),
      ('enfants', tr('Enfants', 'Children'), p.children),
      ('petits-enfants', tr('Petits-enfants', 'Grandchildren'), {for (final q in p.children) ...q.children}),
      ('oncles', tr('Oncles et tantes', 'Uncles and aunts'), uncles),
      ('cousins', tr('Cousins germains', 'First cousins'), {for (final q in uncles) ...q.children}),
      ('neveux', tr('Neveux et nièces', 'Nephews and nieces'), {for (final q in p.siblings) ...q.children}),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = st.shown, up = _ancestor(1), down = _ancestor(-1), stars = st.favorites;
    final father = p.father, mother = p.mother;
    return Container(
        width: width,
        color: C.deep,
        child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 30),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Section(tr('Navigation', 'Navigation')),
              Wrap(spacing: 6, runSpacing: 6, children: [
                _go(tr('Père', 'Father'), [if (father != null) father]),
                _go(tr('Mère', 'Mother'), [if (mother != null) mother]),
                _go(tr('Conjoint', 'Partner'), p.partners.toSet().toList()),
                _go(tr('Enfant', 'Child'), p.children.toList()),
              ]),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                Btn(icon: Icons.arrow_upward, label: tr('Ancêtre suivant', 'Next ancestor'), tip: up == null ? null : '${up.name}, Sosa ${st.sosa[up]}', onTap: up == null ? null : () => st.select(up)),
                Btn(icon: Icons.arrow_downward, label: tr('Ancêtre précédent', 'Previous ancestor'), tip: down == null ? null : '${down.name}, Sosa ${st.sosa[down]}', onTap: down == null ? null : () => st.select(down)),
              ]),
              if (extra != null) ...[const SizedBox(height: 14), extra!],
              Section(tr('Favoris', 'Favourites'),
                  action: Semantics(
                      toggled: st.isFavorite(p),
                      child: Btn(icon: st.isFavorite(p) ? Icons.star : Icons.star_border, tip: st.isFavorite(p) ? tr('Retirer des favoris', 'Remove from favourites') : tr('Ajouter aux favoris', 'Add to favourites'), onTap: () => st.toggleFavorite(p)))),
              if (stars.isEmpty) Text(tr('L’étoile garde ici la personne affichée.', 'The star keeps the person shown here.'), style: small),
              for (final q in stars) PersonRow(st, q),
              Section(tr('Parenté', 'Relatives')),
              for (final (id, title, who) in _kin(p))
                if (who.isNotEmpty) Fold(st, 'parente-$id', title, count: '${who.length}', open: false, children: [for (final q in who) PersonRow(st, q)]),
              Section(tr('Résumé', 'Summary')),
              Text(p.name, style: strong),
              Text(st.kinship.relation(p), style: small.copyWith(color: C.redSoft)),
              for (final e in [...p.events]..sort((a, b) => (a.date?.ordinal ?? 9999).compareTo(b.date?.ordinal ?? 9999)))
                Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text([e.label, if (e.detail != null) e.detail!].join(', '), style: strong.copyWith(fontSize: 14)),
                      if (e.date != null || e.place != null) Text([e.date?.label, if (e.place != null) shortPlace(e.place!)].nonNulls.join(', '), style: small),
                    ])),
              const SizedBox(height: 10),
              if (st.cover != Cover.data) Align(alignment: Alignment.centerLeft, child: Btn(icon: Icons.badge_outlined, label: tr('Ouvrir la fiche', 'Open the record'), onTap: () => st.showCover(Cover.data))),
            ])));
  }
}

// ------------------------------------------------------------------- en bas

class PanesStatus extends StatelessWidget {
  final AppState st;
  final Widget saved;
  const PanesStatus(this.st, {super.key, required this.saved});
  @override
  Widget build(BuildContext context) {
    final p = st.shown, sosa = st.sosa[p];
    return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 5, 16, 6),
        decoration: BoxDecoration(color: C.deep, border: Border(top: BorderSide(color: C.line))),
        child: Wrap(spacing: 22, runSpacing: 2, children: [
          Text([p.name, if (sosa != null) 'Sosa $sosa'].join(', '), style: small),
          Text(count(p.partners.toSet().length, tr('conjoint', 'partner'), tr('conjoints', 'partners')), style: small),
          Text(count(p.children.length, tr('enfant', 'child'), tr('enfants', 'children')), style: small),
          Text(count(st.tree.persons.length, tr('personne dans l’arbre', 'person in the tree'), tr('personnes dans l’arbre', 'people in the tree')), style: small),
          saved,
        ]));
  }
}
