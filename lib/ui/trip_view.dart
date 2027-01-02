/// Autour de la carte dans le temps : l'année en grand, le curseur, le panneau.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/travels.dart';
import '../model/tree.dart';
import 'guide_spots.dart';
import 'context_view.dart';
import 'crossing_view.dart';
import 'panel.dart';
import 'person_card.dart';
import 'scenes/trip_scene.dart';
import 'state.dart';
import 'theme.dart';
import 'trip.dart';

/// Hauteur de la barre des années. En grand texte, les boutons passent sous la frise.
double tripBarHeight(BuildContext c) => _stacked(c) ? 92 + 62 * textGrowth(c) : 104;
bool _stacked(BuildContext c) => textGrowth(c) > 1.3;

/// L'année et le bilan, posés sur la carte sans gêner la souris.
class TripYear extends StatelessWidget {
  final Trip trip;
  const TripYear(this.trip, {super.key});
  @override
  Widget build(BuildContext context) => IgnorePointer(
      child: ListenableBuilder(
          listenable: trip,
          builder: (_, __) {
            if (!trip.ready) return const SizedBox.shrink();
            final (sure, maybe, lost) = trip.totals;
            final n = trip.now.length;
            final halo = [for (final b in const [4.0, 10.0]) Shadow(color: C.land, blurRadius: b)];
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${trip.year}', key: const Key('annee'), style: TextStyle(fontSize: 76, height: 1, fontWeight: FontWeight.w800, letterSpacing: -2, shadows: halo, fontFeatures: const [FontFeature.tabularFigures()])),
              const SizedBox(height: 4),
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: Text(
                  n == 0
                      ? tr('Personne n’est localisé cette année-là', 'Nobody is located that year')
                      : tr('${count(n, 'personne', 'personnes')} : ${count(sure, 'prouvée', 'prouvées')}, ${count(maybe, 'probable', 'probables')}, $lost au lieu inconnu',
                          '${count(n, 'person', 'people')}: $sure proven, $maybe probable, $lost at an unknown place'),
                  style: TextStyle(fontWeight: FontWeight.w600, shadows: halo))),
              for (final (e, _) in trip.events.where((x) => x.$2 > 0).take(3))
                Padding(padding: const EdgeInsets.only(top: 3), child: Text(e.title, style: TextStyle(shadows: halo))),
            ]);
          }));
}

class TripLegend extends StatelessWidget {
  final Trip trip;
  const TripLegend(this.trip, {super.key});
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(6)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (s, t) in [
          (Sure.proven, tr('Prouvé : daté de l’année, source citée', 'Proven: dated that year, source cited')),
          (Sure.probable, tr('Probable : une trace proche', 'Probable: a nearby trace')),
          (Sure.unknown, tr('Inconnu : dernier lieu connu', 'Unknown: last known place')),
        ])
          Padding(padding: const EdgeInsets.symmetric(vertical: 1.5), child: Row(mainAxisSize: MainAxisSize.min, children: [SureMark(s), const SizedBox(width: 9), Text(t, style: small)])),
      ]));
}

/// Plein, anneau ou pointillé, comme sur la carte.
class SureMark extends StatelessWidget {
  final Sure sure;
  final Color? color;
  const SureMark(this.sure, {super.key, this.color});
  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(13, 13), painter: _SurePainter(sure, color ?? C.wool));
}

class _SurePainter extends CustomPainter {
  final Sure sure;
  final Color color;
  _SurePainter(this.sure, this.color);
  @override
  void paint(Canvas c, Size s) {
    final o = s.center(Offset.zero), r = s.width / 2 - 1;
    final line = Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = color;
    if (sure == Sure.proven) return c.drawCircle(o, r, Paint()..color = color);
    if (sure == Sure.probable) {
      c.drawCircle(o, r, Paint()..color = color.withValues(alpha: .3));
      return c.drawCircle(o, r - .6, line);
    }
    for (var i = 0; i < 6; i++) {
      c.drawArc(Rect.fromCircle(center: o, radius: r - .4), i * pi / 3, pi / 5, false, line..strokeWidth = 1.5);
    }
  }

  @override
  bool shouldRepaint(_SurePainter old) => old.sure != sure || old.color != color;
}

/// Lecture, histogramme et curseur des années.
class TripBar extends StatelessWidget {
  final Trip trip;
  final VoidCallback? onFilm;
  const TripBar(this.trip, {super.key, this.onFilm});
  @override
  Widget build(BuildContext context) => Container(
      height: tripBarHeight(context),
      decoration: BoxDecoration(color: C.deep, border: Border(top: BorderSide(color: C.line))),
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 6),
      child: ListenableBuilder(
          listenable: trip,
          builder: (_, __) => !trip.ready
              ? const SizedBox.shrink()
              : _stacked(context)
                  ? Column(children: [Expanded(child: _Track(trip)), const SizedBox(height: 6), LayoutBuilder(builder: (context, box) => Row(children: [_play(), const SizedBox(width: 12), _span(context), const Spacer(), _film(short: box.maxWidth < 225 * textGrowth(context))]))])
                  : Row(children: [
                      _play(),
                      const SizedBox(width: 16),
                      Expanded(child: _Track(trip)),
                      const SizedBox(width: 16),
                      Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr('Probable pendant', 'Probable for'), style: small),
                        const SizedBox(height: 3),
                        _span(context),
                      ]),
                      const SizedBox(width: 12),
                      _film(),
                    ])));

  Widget _play() => Btn(
      icon: trip.playing ? Icons.pause : Icons.play_arrow,
      label: trip.playing ? tr('Pause', 'Pause') : tr('Lecture', 'Play'),
      on: true,
      onTap: trip.playing ? trip.pause : trip.play);

  Widget _film({bool short = false}) => GuideSpot('video', child: Btn(icon: Icons.movie_outlined, label: short ? null : tr('Vidéo', 'Video'), tip: tr('Exporter cette carte en vidéo', 'Export this map as a video'), onTap: onFilm));

  Widget _span(BuildContext context) => PopupMenuButton<int>(
      tooltip: tr('Combien d’années une trace rend une présence probable', 'How many years a trace makes a presence probable'),
      initialValue: trip.span,
      onSelected: trip.setSpan,
      itemBuilder: (_) => [for (final n in Trip.spans) PopupMenuItem(value: n, height: 36, child: Text(tr('$n ans', '$n years')))],
      child: Container(
          padding: const EdgeInsets.fromLTRB(11, 7, 6, 7),
          decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [Text(tr('${trip.span} ans', '${trip.span} years'), style: strong), const Icon(Icons.expand_more, size: 18)])));
}

class _Track extends StatelessWidget {
  final Trip trip;
  const _Track(this.trip);
  static const _inset = 12.0;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final a = trip.first, b = trip.last, w = box.maxWidth - 2 * _inset, k = max(1.0, textGrowth(context));
        final step = [10, 20, 50, 100, 200].firstWhere((s) => w / ((b - a) / s) > 52 * k, orElse: () => 500);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: ExcludeSemantics(child: CustomPaint(painter: _Bars(trip.counts, trip.year - a, _inset)))),
          SizedBox(
              height: 22,
              child: SliderTheme(
                  data: SliderThemeData(
                      trackHeight: 3,
                      activeTrackColor: C.red,
                      inactiveTrackColor: C.veil(.3),
                      thumbColor: C.red,
                      overlayColor: C.red.withValues(alpha: .2),
                      overlayShape: const RoundSliderOverlayShape(overlayRadius: _inset),
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8)),
                  child: Slider(
                      value: trip.year.toDouble(),
                      min: a.toDouble(),
                      max: b.toDouble(),
                      divisions: b - a,
                      semanticFormatterCallback: (v) => '${v.round()}',
                      onChanged: (v) {
                        trip.pause();
                        trip.setYear(v.round());
                      }))),
          SizedBox(
              height: 17 * k,
              child: Stack(clipBehavior: Clip.none, children: [
                for (var y = (a / step).ceil() * step; y <= b; y += step)
                  Positioned(left: _inset + (y - a) / (b - a) * w - 20 * k, width: 40 * k, child: Text('$y', textAlign: TextAlign.center, style: small.copyWith(fontSize: 12)))
              ])),
        ]);
      });
}

class _Bars extends CustomPainter {
  final List<List<int>> counts;
  final int at;
  final double inset;
  _Bars(this.counts, this.at, this.inset);
  @override
  void paint(Canvas c, Size s) {
    final most = counts.fold(1, (m, x) => max(m, x[0] + x[1] + x[2])), w = (s.width - 2 * inset) / max(1, counts.length - 1);
    for (final (i, x) in counts.indexed) {
      var y = s.height;
      for (final (n, k) in [(x[2], C.wool), (x[1], C.veil(.5)), (x[0], C.veil(.2))]) {
        final h = n / most * (s.height - 2);
        c.drawRect(Rect.fromLTRB(inset + (i - .5) * w, y - h, inset + (i + .5) * w + .3, y), Paint()..color = k);
        y -= h;
      }
    }
    c.drawRect(Rect.fromLTWH(inset + at * w - 1, 0, 2, s.height), Paint()..color = C.red);
  }

  @override
  bool shouldRepaint(_Bars old) => true;
}

/// Le panneau quand aucune fiche n'est ouverte : qui vivait où.
class TripPanel extends StatefulWidget {
  final Trip trip;
  final void Function(Rect)? onFrame;
  const TripPanel(this.trip, {super.key, this.onFrame});
  @override
  State<TripPanel> createState() => _TripPanelState();
}

class _TripPanelState extends State<TripPanel> {
  final _open = <Spot>{};
  bool _all = false;
  Trip get trip => widget.trip;
  AppState get st => trip.st;

  Widget _who(Person p, Presence w) => RowTap(
      onTap: () => st.select(p),
      child: Row(children: [
        SureMark(w.sure, color: lineColor(st, p)),
        const SizedBox(width: 10),
        Expanded(child: Text(p.name, style: strong)),
        const SizedBox(width: 8),
        Text(ageAt(p, trip.year), style: small),
      ]));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: trip,
      builder: (_, __) {
        if (!trip.ready) return Text(tr('Chargement des lieux…', 'Loading places…'), style: small);
        if (trip.crossMode) return CrossingsPanel(trip, onFrame: widget.onFrame);
        final by = <Spot, List<(Person, Presence)>>{};
        for (final x in trip.now) {
          (by[x.$2.spot] ??= []).add(x);
        }
        final places = by.entries.toList()..sort((a, b) => a.value.length != b.value.length ? b.value.length - a.value.length : a.key.name.compareTo(b.key.name));
        final absent = st.tree.persons.length - trip.travels.of.length;
        final direct = st.filter.direct;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Qui vivait où en ${trip.year}', 'Who lived where in ${trip.year}'), style: h2.copyWith(fontSize: 22)),
          const SizedBox(height: 6),
          Text(tr('Lancez la lecture ou déplacez le curseur. Un clic sur un point ouvre la fiche et trace le parcours.', 'Press play or move the slider. Click a dot to open the card and draw the journey.'), style: small),
          const SizedBox(height: 10),
          Wrap(spacing: 7, runSpacing: 7, children: [
            Btn(label: tr('Tout l’arbre', 'Whole tree'), on: st.highlightLabel == null, onTap: st.clearFilter),
            Btn(
                label: tr('Ancêtres directs', 'Direct ancestors'),
                on: direct,
                onTap: () {
                  st.clearFilter();
                  if (direct) return;
                  st.filter.direct = true;
                  st.applyFilter();
                }),
            GuideSpot('croisements', child: Btn(icon: Icons.join_inner, label: tr('Croisements', 'Crossings'), tip: tr('Où deux branches ont vécu en même temps', 'Where two branches lived at the same time'), onTap: () => trip.showCrossings(true))),
          ]),
          if (places.isEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(tr('Personne n’est localisé cette année-là avec ce filtre. Déplacez le curseur ou élargissez le filtre.', 'Nobody is located that year with this filter. Move the slider or widen the filter.')))
          else ...[
            Section(tr('Par lieu', 'By place')),
            for (final e in _all ? places : places.take(12)) ...[
              RowTap(
                  onTap: () => setState(() => _open.remove(e.key) ? null : _open.add(e.key)),
                  child: Row(children: [
                    Expanded(child: Text(e.key.name, style: strong)),
                    Text('${e.value.length}', style: small),
                    const SizedBox(width: 6),
                    Icon(_open.contains(e.key) ? Icons.expand_less : Icons.expand_more, size: 18, color: C.dim),
                  ])),
              if (_open.contains(e.key))
                Padding(
                    padding: const EdgeInsets.only(left: 12, bottom: 6),
                    child: Column(children: [for (final (p, w) in (e.value..sort((a, b) => a.$2.sure != b.$2.sure ? b.$2.sure.index - a.$2.sure.index : a.$1.sortKey.compareTo(b.$1.sortKey)))) _who(p, w)])),
            ],
            if (!_all && places.length > 12)
              Padding(padding: const EdgeInsets.only(top: 6), child: Btn(label: tr('Les ${places.length} lieux', 'All ${places.length} places'), onTap: () => setState(() => _all = true))),
          ],
          YearContext(trip),
          if (st.lines.isNotEmpty) ...[
            Section(tr('Les lignées', 'The lines')),
            for (final l in st.lines) LineRow(st, l),
          ],
          const SizedBox(height: 18),
          if (absent > 0)
            Text(tr('${count(absent, 'personne n’a', 'personnes n’ont')} aucun événement à la fois daté et localisé.', '${count(absent, 'person has', 'people have')} no event with both a date and a place.'), style: small),
        ]);
      });
}

/// Sur une fiche : où se trouvait la personne, et ses traces.
class TripInfo extends StatelessWidget {
  final Trip trip;
  final Person p;

  /// Pour cadrer la carte sur ces lieux.
  final void Function(Rect)? onFrame;
  const TripInfo(this.trip, this.p, {super.key, this.onFrame});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: trip,
      builder: (_, __) {
        final st = trip.st, year = trip.year;
        if (!trip.ready || st.tree.persons[p.id] != p) return const SizedBox.shrink();
        final w = trip.travels.at(p, year, trip.span), l = trip.travels.of[p] ?? const <Trace>[];
        final age = w == null ? '' : ageAt(p, year);
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Section(tr('En $year', 'In $year')),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (w != null) Padding(padding: const EdgeInsets.only(top: 4, right: 9), child: SureMark(w.sure, color: C.redSoft)),
            Expanded(child: Text([whereText(p, w, year), if (age.isNotEmpty) '${age[0].toUpperCase()}${age.substring(1)}.'].join(' '))),
          ]),
          if (w != null)
            if (trip.history.countryAt(w.spot, year) case final c?)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('Pays dont dépendait ${w.spot.name} : ${c.title}', 'Country ruling ${w.spot.name}: ${c.title}'), style: small)),
          const SizedBox(height: 10),
          Wrap(spacing: 7, runSpacing: 7, children: [
            Btn(icon: Icons.account_tree_outlined, label: tr('Voir sa branche', 'Show their branch'), onTap: () => st.emphasize(tr('Branche de ${p.name}', 'Branch of ${p.name}'), branchOf(p))),
            if (l.isNotEmpty && onFrame != null)
              Btn(icon: Icons.fit_screen, label: tr('Cadrer son parcours', 'Fit their journey'), onTap: () => onFrame!(TripScene.around([for (final t in l) t.spot]))),
          ]),
          if (l.isNotEmpty) ...[
            Section(tr('Son parcours', 'Their journey')),
            for (final t in l)
              RowTap(
                  on: w != null && (identical(w.from, t) || identical(w.next, t)),
                  onTap: () {
                    trip.pause();
                    trip.setYear(t.year);
                  },
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.only(top: 3), child: SureMark(t.proves ? Sure.proven : Sure.probable)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${t.year}  ${t.spot.name}', style: strong),
                      Text([t.label, if (!t.sourced) tr('sans source', 'no source')].join(', '), style: small),
                    ])),
                  ])),
          ],
          LivedContext(trip, p),
        ]);
      });
}

/// La personne, ses ancêtres et ses descendants.
Set<Person> branchOf(Person p) {
  final out = {p};
  void walk(Iterable<Person> Function(Person) next) {
    final todo = [p];
    while (todo.isNotEmpty) {
      for (final q in next(todo.removeLast())) {
        if (out.add(q)) todo.add(q);
      }
    }
  }

  walk((q) => q.lineParents);
  walk((q) => q.children);
  return out;
}
