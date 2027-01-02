/// La carte dans le temps : l'année montrée, la lecture, qui est où.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../i18n.dart';
import '../model/context.dart';
import '../model/crossings.dart';
import '../model/travels.dart';
import '../model/tree.dart';
import 'state.dart';
import 'theme.dart';

class Trip extends ChangeNotifier {
  final AppState st;

  /// Pour une image à partager : sans les personnes peut-être en vie.
  final bool hideLiving;
  Trip(this.st, {this.hideLiving = false}) {
    st.addListener(_follow);
    st.book.addListener(_retell);
    span = switch (st.prefs.data['tripSpan']) { final int n when spans.contains(n) => n, _ => 10 };
  }

  static const spans = [5, 10, 20, 30];

  /// Combien d'années un acte rend une présence probable.
  late int span;
  int? _year;
  int get year => _year ?? 1800;
  bool get ready => st.gazetteer != null && st.isOpen;
  bool get on => st.front == ViewKind.trip;

  // --------------------------------------------------------------- présences

  Travels? _travels;
  Object? _from;
  Travels get travels {
    final key = (st.tree, st.gazetteer);
    if (_travels == null || _from != key) {
      _from = key;
      _travels = Travels(st.tree, (p) => st.gazetteer?.locate(p), hideLiving: hideLiving);
      _counts = null;
    }
    return _travels!;
  }

  /// Personnes retenues par le filtre commun ; nul sans filtre.
  Set<Person>? get only => hero != null ? {hero!} : st.highlightLabel == null ? null : st.highlight;

  /// La personne que suit un film ; à l'écran, c'est la fiche ouverte.
  Person? hero;
  Person? get focus => hideLiving ? hero : st.selected;

  List<List<int>>? _counts;
  Object? _countsOf;
  List<List<int>> get counts {
    final t = travels, key = (only, span);
    if (_counts == null || _countsOf != key) {
      _countsOf = key;
      _counts = t.counts(span, only: only);
    }
    return _counts!;
  }

  int get first => travels.years.$1;
  int get last => max(travels.years.$2, first + 1);

  List<(Person, Presence)> now = const [];

  /// Change avec ce qui est montré : les positions sont alors recalculées.
  int stamp = 0;

  void _compute() {
    final keep = only, out = <(Person, Presence)>[];
    for (final p in travels.of.keys) {
      if (keep != null && !keep.contains(p) && p != focus) continue;
      final w = travels.at(p, year, span);
      if (w != null) out.add((p, w));
    }
    now = out;
    stamp++;
  }

  (int, int, int) get totals {
    final n = [0, 0, 0];
    for (final (_, w) in now) {
      n[w.sure.index]++;
    }
    return (n[2], n[1], n[0]);
  }

  /// L'année la plus peuplée : un point de départ où il y a quelque chose à voir.
  int get busiest {
    var best = 0, at = 0;
    for (final (i, c) in counts.indexed) {
      if (c[1] + c[2] > best) (best, at) = (c[1] + c[2], i);
    }
    return first + at;
  }

  Object? _seen;
  Person? _who;
  void _follow() {
    if (!st.isOpen) return pause();
    if (!on && !hideLiving) return pause();
    if (!ready || hideLiving) return;
    final key = (st.tree, st.revision, st.gazetteer, only, st.selected);
    final edited = (_seen as (Object, int, Object?, Object?, Object?)?)?.$2 != st.revision;
    if (_seen == key) return;
    _seen = key;
    unawaited(st.book.load(st.gazetteer!.zones));
    final p = st.selected;
    _year = (_year ?? busiest).clamp(first, last);
    // Une fiche ouverte hors de sa vie mène à sa première trace.
    if (p != null && p.id != _who?.id && travels.at(p, year, span) == null && (travels.of[p]?.isNotEmpty ?? false)) {
      _year = travels.of[p]!.first.year;
    }
    _who = p;
    if (edited) _recross();
    _show();
  }

  void _show() {
    _compute();
    _ease?.forward(from: 0);
    notifyListeners();
  }

  void setYear(int y) {
    final to = y.clamp(first, last);
    if (to == _year) return;
    _year = to;
    _show();
  }

  void setSpan(int n) {
    span = n;
    st.prefs.set('tripSpan', n);
    _recross();
    _show();
  }

  void refresh() => _show();

  // ------------------------------------------------------------- croisements

  /// Vrai quand le panneau montre les croisements.
  bool crossMode = false;
  Crossing? cross;
  late int depth = switch (st.prefs.data['tripBranches']) { final int n when n >= 1 && n <= 4 => n, _ => 3 };
  Crossings? _net;
  List<Crossing>? _crossings;
  Object? _netOf, _crossingsOf;

  Crossings get net {
    final key = (st.tree, st.root, depth);
    if (_net == null || _netOf != key) {
      _netOf = key;
      _net = Crossings(st.root, depth);
      _crossings = null;
    }
    return _net!;
  }

  List<Crossing> get crossings {
    final n = net, t = travels, key = (t, span);
    if (_crossings == null || _crossingsOf != key) {
      _crossingsOf = key;
      _crossings = n.find(t, span);
    }
    return _crossings!;
  }

  void showCrossings(bool on) {
    crossMode = on;
    cross = null;
    notifyListeners();
  }

  void setDepth(int n) {
    depth = n;
    cross = null;
    st.prefs.set('tripBranches', n);
    notifyListeners();
  }

  void openCrossing(Crossing? c) {
    pause();
    cross = c;
    if (c == null) return notifyListeners();
    // Un filtre pourrait cacher l'une des deux branches.
    if (st.highlightLabel != null) st.clearFilter();
    c.best == _year ? notifyListeners() : setYear(c.best);
  }

  /// Après une modification, le même croisement s'il existe encore.
  void _recross() {
    final c = cross;
    if (c == null) return;
    cross = crossings.where((x) => x.spot.name == c.spot.name && x.a.number == c.a.number && x.b.number == c.b.number && x.from <= c.to && x.to >= c.from).firstOrNull;
  }

  /// La couleur d'une personne quand deux branches sont comparées.
  Color? tint(Person p) => cross == null ? null : switch (net.side(p, cross!)) { 1 => C.lines[0], 2 => C.lines[1], 3 => C.wool, _ => C.other.withValues(alpha: .5) };

  // ---------------------------------------------------------------- histoire

  History? _history;
  History get history => _history ??= History(st.book.eras, (z) => st.gazetteer?.departments.contains(z) ?? false);
  List<(Era, int)>? _events;
  int _eventsOf = -1;

  /// Événements de l'année montrée, les plus présents d'abord.
  List<(Era, int)> get events {
    if (_events == null || _eventsOf != stamp) {
      _eventsOf = stamp;
      _events = history.of(year, [for (final (_, w) in now) w.spot]);
    }
    return _events!;
  }

  void _retell() {
    _history = null;
    _events = null;
    notifyListeners();
  }

  // ----------------------------------------------------------------- lecture

  Timer? _timer;
  bool get playing => _timer != null;
  Duration pace = const Duration(milliseconds: 420);

  void play() {
    if (!ready) return;
    if (year >= last) setYear(first);
    _timer?.cancel();
    _timer = Timer.periodic(pace, (_) => year >= last ? pause() : setYear(year + 1));
    notifyListeners();
  }

  void pause() {
    if (_timer == null) return;
    _timer!.cancel();
    _timer = null;
    notifyListeners();
  }

  // ------------------------------------------------- passage d'un lieu à l'autre

  AnimationController? _ease;
  Listenable? get motion => _ease;
  void attach(TickerProvider v) => _ease ??= AnimationController(vsync: v, duration: const Duration(milliseconds: 380), value: 1);

  /// Avancée du passage, réglée à la main pour une vidéo.
  double? progress;
  double get ease => progress ?? Curves.easeOutCubic.transform(_ease?.value ?? 1);
  void calm(bool still) => _ease?.duration = still ? Duration.zero : const Duration(milliseconds: 380);

  // --------------------------------------------------------------- portraits

  final Map<String, ui.Image?> _faces = {};

  /// Le portrait s'il est déjà lu ; sinon il arrivera avec un nouveau dessin.
  ui.Image? face(Person p) {
    final f = st.portrait(p);
    if (f == null) return null;
    if (_faces.containsKey(f)) return _faces[f];
    _faces[f] = null;
    unawaited(loadFace(f));
    return null;
  }

  bool hasFace(String f) => _faces[f] != null;

  Future<void> loadFace(String f) async {
    try {
      final codec = await ui.instantiateImageCodec(await File(f).readAsBytes(), targetWidth: 160);
      final img = (await codec.getNextFrame()).image;
      if (_gone) return img.dispose();
      _faces[f] = img;
      stamp++;
      SchedulerBinding.instance.scheduleFrameCallback((_) => _gone ? null : notifyListeners());
      SchedulerBinding.instance.ensureVisualUpdate();
    } catch (_) {
      // Image illisible : la personne garde son point.
    }
  }

  bool _gone = false;
  @override
  void dispose() {
    _gone = true;
    _timer?.cancel();
    _ease?.dispose();
    st.removeListener(_follow);
    st.book.removeListener(_retell);
    for (final i in _faces.values) {
      i?.dispose();
    }
    super.dispose();
  }
}

/// « 34 ans », ou « environ 34 ans » quand la naissance est approximative.
String ageAt(Person p, int year) {
  final b = p.birthDate;
  if (b?.year == null) return '';
  final n = year - b!.year!;
  if (n < 0) return '';
  if (n == 0 && b.qualifier.isEmpty) return tr('né${p.isFemale ? 'e' : p.isMale ? '' : '·e'} cette année', 'born this year');
  final t = tr(n > 1 ? '$n ans' : '$n an', 'age $n');
  return b.qualifier.isEmpty ? t : tr('environ $t', 'about $t');
}

/// Ce que l'on sait du lieu d'une personne une année donnée, en une phrase.
String whereText(Person p, Presence? w, int year) {
  final e = p.isFemale ? 'e' : p.isMale ? '' : '·e';
  if (p.birthYear != null && year < p.birthYear! && w == null) return tr('Pas encore né$e en $year.', 'Not born yet in $year.');
  if (p.deathYear != null && year > p.deathYear! && w == null) return tr('Déjà mort$e en $year.', 'Already dead in $year.');
  if (w == null) return tr('Aucun lieu connu pour $year.', 'No known place for $year.');
  final at = w.spot.name, t = w.from;
  if (w.sure == Sure.proven) return tr('À $at en $year : une source citée l’atteste.', 'In $at in $year: a cited source confirms it.');
  if (w.sure == Sure.unknown) return tr('Lieu inconnu en $year. Dernière trace à $at, en ${t.year}.', 'Place unknown in $year. Last seen in $at, in ${t.year}.');
  final why = t.year == year
      ? t.deduced
          ? tr('déduit de la naissance d’un enfant', 'deduced from the birth of a child')
          : t.exact
              ? tr('l’événement est daté, mais aucune source n’est citée', 'the event is dated, but no source is cited')
              : tr('la date est approximative', 'the date is approximate')
      : w.next != null
          ? tr('présence en ${t.year}, puis en ${w.next!.year}', 'there in ${t.year}, then in ${w.next!.year}')
          : tr('la trace la plus proche date de ${t.year}', 'the closest trace is from ${t.year}');
  return tr('Probablement à $at en $year : $why.', 'Probably in $at in $year: $why.');
}
