/// Le panneau des croisements entre branches.
library;

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/crossings.dart';
import '../model/line.dart';
import '../model/travels.dart';
import '../model/tree.dart';
import 'line_view.dart';
import 'person_card.dart';
import 'scenes/trip_scene.dart';
import 'state.dart';
import 'theme.dart';
import 'trip.dart';
import 'trip_view.dart';

String _when(Crossing c) => c.from == c.to ? tr('en ${c.from}', 'in ${c.from}') : tr('de ${c.from} à ${c.to}', '${c.from} to ${c.to}');

class CrossingsPanel extends StatefulWidget {
  final Trip trip;
  final void Function(Rect)? onFrame;
  const CrossingsPanel(this.trip, {super.key, this.onFrame});
  @override
  State<CrossingsPanel> createState() => _CrossingsPanelState();
}

class _CrossingsPanelState extends State<CrossingsPanel> {
  bool _all = false;
  Trip get trip => widget.trip;
  AppState get st => trip.st;

  void _open(Crossing c) {
    trip.openCrossing(c);
    widget.onFrame?.call(Rect.fromCenter(center: TripScene.world(c.spot), width: 2.4, height: 1.8));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: trip,
      builder: (_, __) {
        if (!trip.ready) return const SizedBox.shrink();
        final c = trip.cross;
        return c == null ? _list() : _one(c);
      });

  Widget _list() {
    final all = trip.crossings, sure = all.where((c) => c.proven).toList(), maybe = all.where((c) => !c.proven).toList(), shared = trip.net.shared;
    final names = {1: tr('2 branches : père et mère', '2 branches: father and mother'), 2: tr('4 branches : grands-parents', '4 branches: grandparents'), 3: tr('8 branches : arrière-grands-parents', '8 branches: great-grandparents'), 4: tr('16 branches : trisaïeuls', '16 branches: great-great-grandparents')};
    Widget none() => Text(tr('Aucun avec ce découpage.', 'None with this number of branches.'), style: small);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Btn(icon: Icons.arrow_back, label: tr('Retour à l’année', 'Back to the year'), onTap: () => trip.showCrossings(false)),
      const SizedBox(height: 14),
      Text(tr('Croisements entre branches', 'Crossings between branches'), style: h2.copyWith(fontSize: 22)),
      const SizedBox(height: 6),
      Text(tr('Deux branches présentes dans la même commune en même temps, avant de s’unir. Rien ne prouve que ces personnes se sont rencontrées.', 'Two branches present in the same town at the same time, before they united. Nothing proves that these people met.'), style: small),
      const SizedBox(height: 12),
      PopupMenuButton<int>(
          tooltip: tr('Nombre de branches', 'Number of branches'),
          initialValue: trip.depth,
          onSelected: trip.setDepth,
          itemBuilder: (_) => [for (final e in names.entries) PopupMenuItem(value: e.key, height: 38, child: Text(e.value))],
          child: Container(
              padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
              decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
              child: Row(children: [Expanded(child: Text(names[trip.depth]!, style: strong)), const Icon(Icons.expand_more, size: 18)]))),
      if (shared.isNotEmpty) ...[
        Section(tr('Ancêtres communs', 'Common ancestors')),
        for (final s in shared) ...[
          Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(tr('${s.a.head.name} et ${s.b.head.name} partagent ${count(s.count, 'ancêtre', 'ancêtres')}. Les plus proches :', '${s.a.head.name} and ${s.b.head.name} share ${count(s.count, 'ancestor', 'ancestors')}. The closest:'), style: small)),
          for (final p in s.nearest) PersonRow(st, p),
        ],
      ],
      Section(tr('Prouvés la même année (${sure.length})', 'Proven in the same year (${sure.length})')),
      if (sure.isEmpty) none(),
      for (final c in sure) _row(c),
      Section(tr('Probables (${maybe.length})', 'Probable (${maybe.length})')),
      if (maybe.isEmpty) none(),
      for (final c in _all ? maybe : maybe.take(30)) _row(c),
      if (!_all && maybe.length > 30) Padding(padding: const EdgeInsets.only(top: 8), child: Btn(label: tr('Les ${maybe.length} croisements probables', 'All ${maybe.length} probable crossings'), onTap: () => setState(() => _all = true))),
    ]);
  }

  Widget _row(Crossing c) => RowTap(
      onTap: () => _open(c),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 3), child: SureMark(c.proven ? Sure.proven : Sure.probable)),
        const SizedBox(width: 10),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${c.spot.name}, ${_when(c)}', style: strong),
          Text(tr('${c.a.head.name} (${c.sideA.length}) et ${c.b.head.name} (${c.sideB.length})', '${c.a.head.name} (${c.sideA.length}) and ${c.b.head.name} (${c.sideB.length})'), style: small),
        ])),
      ]));

  Widget _one(Crossing c) {
    final union = trip.net.union(c.a, c.b), shared = trip.net.shared.where((s) => s.a.number == c.a.number && s.b.number == c.b.number).firstOrNull;
    final near = shared?.nearest.map((p) => p.name).join(tr(' et de ', ' and '));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Btn(icon: Icons.arrow_back, label: tr('Tous les croisements', 'All crossings'), onTap: () => trip.openCrossing(null)),
      const SizedBox(height: 14),
      Text('${c.spot.name}, ${_when(c)}', style: h2.copyWith(fontSize: 22)),
      const SizedBox(height: 8),
      Text(c.proven
          ? tr('Les deux branches ont chacune un acte sourcé ici la même année.', 'Both branches have a sourced record here in the same year.')
          : tr('Les deux branches sont probablement ici en même temps. Aucune année ne réunit un acte sourcé de chaque côté.', 'Both branches are probably here at the same time. No single year has a sourced record on each side.')),
      if (near != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr('Elles ont une origine commune : elles descendent toutes deux de $near.', 'They share an origin: both descend from $near.'))),
      if (union != null)
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
                union.$3 == null
                    ? tr('Elles s’unissent plus tard avec ${union.$1.name} et ${union.$2.name}, à une date inconnue.', 'They unite later through ${union.$1.name} and ${union.$2.name}, at an unknown date.')
                    : tr('Elles s’unissent en ${union.$3} avec ${union.$1.name} et ${union.$2.name}.', 'They unite in ${union.$3} through ${union.$1.name} and ${union.$2.name}.'),
                style: small)),
      Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
              c.spot.population >= 80000
                  ? tr('${c.spot.name} est une grande ville : y vivre la même année ne veut pas dire s’être côtoyé. Comparez les paroisses et les adresses.', '${c.spot.name} is a large city: living there in the same year does not mean they crossed paths. Compare parishes and addresses.')
                  : tr('Vivre au même endroit la même année ne prouve pas une rencontre.', 'Living in the same place in the same year does not prove a meeting.'),
              style: small)),
      ..._side(c.a, c.sideA, C.lines[0]),
      ..._side(c.b, c.sideB, C.lines[1]),
    ]);
  }

  List<Widget> _side(Branch b, Map<Person, Presence> who, Color color) {
    final l = who.entries.toList()..sort((a, b) => a.value.sure != b.value.sure ? b.value.sure.index - a.value.sure.index : a.value.from.year - b.value.from.year);
    return [
      const SizedBox(height: 20),
      RowTap(
          onTap: () => showLine(context, st, b.head),
          child: Row(children: [
            LineFace(st, b.head, size: 44, plain: Container(width: 18, height: 18, decoration: BoxDecoration(color: color, shape: BoxShape.circle))),
            const SizedBox(width: 12),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(sheetOf(st.tree, b.head)?.name ?? lineName(b.head), style: h3),
              Text(tr('Branche de ${b.head.name}', 'Branch of ${b.head.name}'), style: small),
              if (sheetOf(st.tree, b.head)?.image != null) Container(width: 44, height: 5, margin: const EdgeInsets.only(top: 4), decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
            ])),
          ])),
      for (final MapEntry(key: p, value: w) in l)
        RowTap(
            onTap: () => st.select(p),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 3), child: SureMark(w.sure, color: color)),
              const SizedBox(width: 10),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, style: strong),
                Text('${w.from.label}, ${w.from.year}', style: small),
              ])),
            ])),
    ];
  }
}
