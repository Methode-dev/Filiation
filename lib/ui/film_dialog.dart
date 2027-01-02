/// La fenêtre d'export en vidéo.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';
import '../model/tree.dart';
import '../video/encoder.dart';
import '../video/film.dart';
import 'guide.dart';
import 'state.dart';
import 'theme.dart';
import 'trip.dart';

Future<void> showFilm(BuildContext context, Trip trip, {Rect? view}) {
  trip.pause();
  return showDialog<void>(context: context, barrierDismissible: false, builder: (_) => HelpTopic('video', child: Dialog(insetPadding: const EdgeInsets.all(20), child: FilmView(trip.st, span: trip.span, view: view))));
}

class FilmView extends StatefulWidget {
  final AppState st;
  final int span;
  final Rect? view;

  /// Remplacé dans les tests.
  final VideoEncoder? encoder;
  const FilmView(this.st, {super.key, required this.span, this.view, this.encoder});
  @override
  State<FilmView> createState() => FilmViewState();
}

class FilmViewState extends State<FilmView> {
  late final film = Film(widget.st, view: widget.view, span: widget.span);
  late final _title = TextEditingController(text: film.title), _from = TextEditingController(text: '${film.first}'), _to = TextEditingController(text: '${film.last}');
  late final Person? _who = switch (widget.st.selected) { final Person p when !p.maybeLiving && (film.trip.travels.of[p]?.isNotEmpty ?? false) => p, _ => null };
  double at = .5;
  double? done;
  bool _stop = false, ready = false;
  String? message, saved;
  ui.Image? _shown;
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    if (_who != null) _follow(_who);
    _prepare();
  }

  @override
  void dispose() {
    _stop = true;
    // Le film en cours d'écriture se libère lui-même à son arrêt.
    if (done == null) film.dispose();
    _shown?.dispose();
    for (final c in [_title, _from, _to]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _prepare() async {
    final turn = ++_turn;
    await film.prepare();
    if (mounted && turn == _turn) setState(() => ready = true);
  }

  void _change(VoidCallback f) {
    setState(() {
      f();
      film.stale();
      message = saved = null;
    });
    _prepare();
  }

  void _follow(Person? p) {
    film.follow(p);
    _title.text = film.title;
    _from.text = '${film.first}';
    _to.text = '${film.last}';
  }

  String? get _wrongYears {
    final a = int.tryParse(_from.text), b = int.tryParse(_to.text);
    return a == null || b == null || a >= b || a < film.trip.first || b > film.trip.last
        ? tr('Choisissez deux années entre ${film.trip.first} et ${film.trip.last}, la première avant la seconde.', 'Choose two years between ${film.trip.first} and ${film.trip.last}, the first before the second.')
        : null;
  }

  void _years() {
    if (_wrongYears != null) return setState(() {});
    _change(() {
      film.first = int.parse(_from.text);
      film.last = int.parse(_to.text);
    });
  }

  Future<void> _save() async {
    final safe = film.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim();
    final loc = await getSaveLocation(suggestedName: '${safe.isEmpty ? 'Filiation' : safe}.mp4', acceptedTypeGroups: [const XTypeGroup(label: 'MP4', extensions: ['mp4'])]);
    if (loc == null || !mounted) return;
    await write(loc.path.toLowerCase().endsWith('.mp4') ? loc.path : '${loc.path}.mp4');
  }

  Future<void> write(String path) async {
    setState(() {
      done = 0;
      _stop = false;
      message = saved = null;
    });
    String? text, ok;
    try {
      final full = await film.write(path, encoder: widget.encoder, cancelled: () => _stop, onProgress: (f, img) {
        if (!mounted) return img?.dispose();
        final old = _shown;
        setState(() {
          done = f;
          _shown = img;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
      });
      if (full) ok = path;
      text = full ? tr('Enregistré : $path', 'Saved: $path') : tr('Export annulé, aucun fichier n’a été écrit.', 'Export cancelled, no file was written.');
    } on VideoFailure catch (e) {
      text = e.message;
    } on FileSystemException catch (e) {
      text = tr('Export impossible : ${e.message}', 'Could not export: ${e.message}');
    }
    if (!mounted) return film.dispose();
    setState(() {
      done = null;
      message = text;
      saved = ok;
      _shown?.dispose();
      _shown = null;
    });
  }

  Widget _chip(String l, bool on, VoidCallback f) => Semantics(selected: on, child: Btn(label: l, on: on, onTap: () => _change(f)));
  Widget _wrap(List<Widget> c) => Wrap(spacing: 6, runSpacing: 6, children: c);

  List<Widget> _controls() {
    final st = widget.st, label = st.highlightLabel;
    return [
      Text(tr('Exporter en vidéo', 'Export as a video'), style: h2),
      if (_who != null) ...[
        Section(tr('Sujet', 'Subject')),
        _wrap([
          _chip(tr('Parcours de ${_who.shortName}', 'Journey of ${_who.shortName}'), film.hero != null, () => _follow(_who)),
          _chip(label ?? tr('Tout l’arbre', 'The whole tree'), film.hero == null, () => _follow(null)),
        ]),
      ],
      Section(tr('Titre et années', 'Title and years')),
      TextField(key: const Key('film-titre'), controller: _title, maxLength: 70, decoration: InputDecoration(labelText: tr('Titre', 'Title'), counterText: ''), onChanged: (v) => setState(() => film.title = v)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: TextField(key: const Key('film-de'), controller: _from, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('De', 'From')), onChanged: (_) => _years())),
        const SizedBox(width: 10),
        Expanded(child: TextField(key: const Key('film-a'), controller: _to, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('À', 'To')), onChanged: (_) => _years())),
      ]),
      if (_wrongYears != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_wrongYears!, style: small.copyWith(color: C.redSoft))),
      Section(tr('Durée', 'Length')),
      _wrap([for (final n in const [15, 30, 60, 120]) _chip(n < 60 ? '$n s' : '${n ~/ 60} min', film.seconds == n, () => film.seconds = n)]),
      Section(tr('Format', 'Format')),
      _wrap([_chip(tr('Paysage', 'Landscape'), film.shape == FilmShape.wide, () => film.shape = FilmShape.wide), _chip(tr('Carré', 'Square'), film.shape == FilmShape.square, () => film.shape = FilmShape.square)]),
      Section(tr('Cadrage', 'Framing')),
      _wrap([
        _chip(tr('Lieux de la période', 'Places of the period'), film.frame == FilmFrame.places, () => film.frame = FilmFrame.places),
        if (widget.view != null) _chip(tr('Vue actuelle', 'Current view'), film.frame == FilmFrame.view, () => film.frame = FilmFrame.view),
        _chip('France', film.frame == FilmFrame.france, () => film.frame = FilmFrame.france),
      ]),
      const SizedBox(height: 16),
      Text(tr('Les personnes peut-être en vie n’apparaissent pas dans la vidéo. Elle est fabriquée sur cet ordinateur, rien n’est envoyé.', 'People who may be living do not appear in the video. It is made on this computer and nothing is sent.'), style: small),
    ];
  }

  Widget _picture() {
    final s = film.size;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Flexible(
          child: AspectRatio(
              aspectRatio: s.width / s.height,
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: done != null
                      ? _shown == null ? ColoredBox(color: C.cloth) : RawImage(image: _shown, fit: BoxFit.contain)
                      : !ready || film.isEmpty
                          ? ColoredBox(color: C.cloth, child: Center(child: Text(!ready ? tr('Préparation…', 'Preparing…') : tr('Aucune personne localisée à montrer.', 'Nobody with a known place to show.'))))
                          : FittedBox(child: SizedBox.fromSize(size: s, child: CustomPaint(painter: _Still(film, at))))))),
      const SizedBox(height: 8),
      if (done == null)
        Slider(value: at, activeColor: C.red, inactiveColor: C.lift, semanticFormatterCallback: (v) => '${film.plan.yearAt(v * film.seconds)}', onChanged: (v) => setState(() => at = v))
      else
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(children: [
              Expanded(child: LinearProgressIndicator(value: done, color: C.red, backgroundColor: C.lift, minHeight: 6)),
              const SizedBox(width: 12),
              Text('${(done! * 100).round()} %', style: strong),
            ])),
    ]);
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: done == null,
      child: CallbackShortcuts(bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context)}, child: Focus(autofocus: true, skipTraversal: true, child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120, maxHeight: 720),
          child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(children: [
                Expanded(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                      width: 320,
                      child: AbsorbPointer(absorbing: done != null, child: Opacity(opacity: done == null ? 1 : .45, child: SingleChildScrollView(padding: const EdgeInsets.only(right: 14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _controls()))))),
                  const SizedBox(width: 20),
                  Expanded(child: Center(child: _picture())),
                ])),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: Text(message ?? '', maxLines: 3, style: small)),
                  const SizedBox(width: 12),
                  if (saved != null) ...[Btn(label: tr('Ouvrir la vidéo', 'Open the video'), onTap: () => launchUrl(Uri.file(saved!))), const SizedBox(width: 8)],
                  if (done != null)
                    Btn(icon: Icons.close, label: _stop ? tr('Arrêt…', 'Stopping…') : tr('Annuler', 'Cancel'), onTap: () => setState(() => _stop = true))
                  else ...[
                    Btn(label: tr('Fermer', 'Close'), onTap: () => Navigator.pop(context)),
                    const SizedBox(width: 8),
                    if (ready && !film.isEmpty && _wrongYears == null) Btn(icon: Icons.movie_outlined, label: tr('Créer la vidéo', 'Create the video'), on: true, onTap: _save),
                  ],
                ]),
              ]))))));
}

class _Still extends CustomPainter {
  final Film film;
  final double at;
  _Still(this.film, this.at);
  @override
  void paint(Canvas c, Size s) => film.paint(c, at * film.seconds, still: true);
  @override
  bool shouldRepaint(_Still old) => true;
}
