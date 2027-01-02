import 'dart:io';
import 'dart:math';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../gedcom/format.dart';
import '../gedcom/node.dart';
import '../i18n.dart';
import '../import/foreign.dart';
import '../news.dart';
import '../model/tree.dart';
import 'guide.dart';
import 'assistant_view.dart';
import 'checks_view.dart';
import 'compare_view.dart';
import 'export_dialog.dart';
import 'forms.dart';
import 'frame.dart';
import 'journal_view.dart';
import 'list_view.dart';
import 'panel.dart';
import 'scenes/map_scene.dart';
import 'scenes/round_scenes.dart';
import 'scenes/scene.dart';
import 'scenes/time_scene.dart';
import 'scenes/tree_scene.dart';
import 'scenes/trip_scene.dart';
import 'film_dialog.dart';
import 'first_steps.dart';
import 'notepad.dart';
import 'guide_spots.dart';
import 'keyboard_entry.dart';
import 'main_menu.dart';
import 'settings.dart';
import 'deed_view.dart';
import '../share/sync.dart';
import 'share_view.dart';
import 'import_view.dart';
import 'proof_view.dart';
import 'state.dart';
import 'backups_view.dart';
import 'print_dialog.dart';
import 'reading.dart';
import 'theme.dart';
import 'trip.dart';
import 'trip_view.dart';
import 'update_bar.dart';
import 'values_view.dart';
import 'view_bar.dart';

const gedcomType = XTypeGroup(label: 'GEDCOM', extensions: ['ged', 'gedcom'], uniformTypeIdentifiers: ['public.data']);
const _openType = XTypeGroup(label: 'GEDCOM, Heredis', extensions: ['ged', 'gedcom', 'heredis'], uniformTypeIdentifiers: ['public.data']);

void say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Vrai si l'on peut quitter l'arbre : enregistré, ou abandon confirmé.
Future<bool> canLeave(BuildContext context, AppState st) async {
  await st.flush();
  if (!st.isOpen || st.status != SaveStatus.failed || !context.mounted) return true;
  return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text(tr('Vos modifications ne sont pas enregistrées', 'Your changes are not saved')),
                  content: SizedBox(width: 440, child: Text('${st.saveError ?? ''}\n\n${tr('Si vous continuez, elles seront perdues.', 'If you continue, they will be lost.')}')),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Abandonner les modifications', 'Discard changes'))),
                    FilledButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Rester', 'Stay'))),
                  ])) ??
      false;
}

Future<void> openTree(BuildContext context, AppState st, [String? path]) async {
  path ??= (await openFile(acceptedTypeGroups: [_openType]))?.path;
  if (path == null || !context.mounted) return;
  if (originOf(treeFolder(path)) != null && !path.toLowerCase().endsWith('.ged')) return showImport(context, st, from: path);
  if (!await canLeave(context, st)) return;
  // Dans le dossier commun, le GEDCOM est la version de départ : elle ne bouge plus.
  final shared = await SharedPlace.read(Directory(p.dirname(path)));
  if (shared != null) {
    final mine = st.share.copyOf(shared.id);
    if (!context.mounted) return;
    if (mine == null) return showShare(context, st, join: shared);
    path = mine;
  }
  try {
    await st.open(path);
  } on GedcomFormatException catch (e) {
    if (context.mounted) say(context, e.message);
  } on FileSystemException {
    st.prefs.forget(path);
    st.touch();
    if (context.mounted) say(context, tr('Ce fichier n’est plus accessible.', 'This file can no longer be opened.'));
  }
}

Future<void> newTree(BuildContext context, AppState st) async {
  if (!await canLeave(context, st) || !context.mounted) return;
  final first = await firstPerson(context, st);
  if (first == null) return;
  final loc = await getSaveLocation(suggestedName: tr('Mon arbre.ged', 'My tree.ged'), acceptedTypeGroups: [gedcomType]);
  if (loc == null) return;
  await st.create(loc.path.toLowerCase().endsWith('.ged') ? loc.path : '${loc.path}.ged', first);
}

class Workspace extends StatefulWidget {
  final AppState state;
  const Workspace(this.state, {super.key});
  @override
  State<Workspace> createState() => WorkspaceState();
}

class WorkspaceState extends State<Workspace> with TickerProviderStateMixin {
  final scene = GlobalKey<SceneViewState>();
  final frame = GlobalKey<FrameViewState>();
  final panel = GlobalKey<SidePanelState>();
  final options = FrameOptions();
  late final trip = Trip(st)..attach(this);
  final searchFocus = FocusNode(debugLabel: 'recherche');
  final canvasFocus = FocusNode(debugLabel: 'dessin');
  Sites? _sites;
  bool _wide = false, _notes = false;
  AppState get st => widget.state;

  /// La vue est un dessin à explorer, pas une liste ni le cadre.
  bool get _drawn => !{ViewKind.list, ViewKind.frame, ViewKind.checks, ViewKind.journal}.contains(st.view);

  @override
  void initState() {
    super.initState();
    openPanel = () => _wide && mounted ? setState(() => _wide = false) : null;
    WorldMap.load().then((_) => mounted ? setState(() {}) : null);
    st.loadGazetteer();
    st.refused.addListener(_refused);
    st.notice.addListener(_notice);
    if (st.notice.value != null) WidgetsBinding.instance.addPostFrameCallback((_) => _notice());
    if (st.greet) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? showFirstSteps(context, st) : null);
  }

  void _notice() {
    final text = st.notice.value;
    if (text == null || !mounted) return;
    st.notice.value = null;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 20), showCloseIcon: true));
  }

  void _refused() => mounted ? say(context, newerText) : null;

  @override
  void dispose() {
    st.refused.removeListener(_refused);
    st.notice.removeListener(_notice);
    openPanel = null;
    clearDrop();
    searchFocus.dispose();
    canvasFocus.dispose();
    options.dispose();
    trip.dispose();
    super.dispose();
  }

  Scene _build() {
    if (st.view != ViewKind.map) return switch (st.view) {
      ViewKind.wheel => WheelScene(st),
      ViewKind.relations => RelationScene(st),
      ViewKind.time => TimeScene(st),
      ViewKind.trip => TripScene(trip),
      _ => TreeScene(st)
    };
    final m = MapScene(st);
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() => _sites = m.sites) : null);
    return m;
  }

  Future<void> saveCopy() async {
    final loc = await getSaveLocation(suggestedName: tr('Arbre ${st.root.surname}.ged', '${st.root.surname} tree.ged'), acceptedTypeGroups: [gedcomType]);
    if (loc == null) return;
    await st.saveAs(loc.path.toLowerCase().endsWith('.ged') ? loc.path : '${loc.path}.ged');
  }

  void export() {
    final v = st.view;
    ViewRenderer? render;
    if (v == ViewKind.frame) {
      render = (px, {bool framed = false}) => frame.currentState!.render(px, framed: framed);
    } else if (_drawn) {
      render = (px, {bool framed = false}) => scene.currentState!.render(px, (px / 1.41421).round());
    }
    openExport(context, st, render);
  }

  void legend() => showDialog<void>(
      context: context,
      builder: (ctx) => HelpTopic('clavier', child: AlertDialog(
              title: Text(tr('Signes et raccourcis', 'Signs and shortcuts')),
              content: SizedBox(
                  width: 640,
                  child: SingleChildScrollView(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: _table(symbolLegend, 52)),
                    const SizedBox(width: 26),
                    Expanded(
                        child: _table([
                      (_cmd('F'), tr('chercher', 'search')), (_cmd('⇧F'), tr('filtrer', 'filter')), ('C', tr('changer la personne centrale', 'change the central person')), //
                      ('A', tr('ajouter une famille, lettre par lettre', 'add a family, letter by letter')), ('F2', tr('modifier la fiche', 'edit the person')), (_cmd(tr('Entrée', 'Enter')), tr('enregistrer le formulaire ouvert', 'save the open form')),
                      ('H', tr('favoris et fiches vues', 'favourites and recently viewed')),
                      (tr('Entrée', 'Enter'), tr('centrer sur la personne choisie', 'centre on the selected person')),
                      ('← ↑', tr('vers le père', 'to the father')), (tr('Maj ←', 'Shift ←'), tr('vers la mère', 'to the mother')), ('→', tr('vers l’enfant', 'to the child')), (tr('Maj →', 'Shift →'), tr('vers le conjoint', 'to the partner')),
                      ('↓', tr('frère ou sœur suivant', 'next sibling')), ('1 – 9, 0', tr('changer de vue', 'switch view')),
                      (_cmd('N'), tr('saisir un acte', 'enter a record')), (_cmd('E'), tr('exporter', 'export')), (_cmd('Z'), tr('annuler', 'undo')), (_cmd('+ −'), tr('taille du texte', 'text size')), ('F1', tr('guide de l’endroit où vous êtes', 'guide for where you are')), (_cmd('⇧Z'), tr('rétablir', 'redo')), (tr('Échap', 'Esc'), tr('tout désélectionner', 'clear selection')),
                    ], 78)),
                  ]))),
              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Fermer', 'Close')))])));

  static String _cmd(String k) => Platform.isMacOS ? '⌘$k' : 'Ctrl $k'.replaceAll('⇧', tr('Maj ', 'Shift '));
  Widget _table(List<(String, String)> rows, double w) => Column(children: [
        for (final (k, v) in rows)
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 3.5),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: w, child: Text(k, style: TextStyle(fontWeight: FontWeight.w800, color: C.redSoft))),
                Expanded(child: Text(v))
              ]))
      ]);

  /// L'annulation en haut, puis l'arbre et l'impression à gauche, le reste à droite.
  Widget _menu() => MainMenu(() => [
        ('', [
          MenuLine(Icons.undo, st.undoLabel == null ? tr('Annuler', 'Undo') : tr('Annuler : ${st.undoLabel}', 'Undo: ${st.undoLabel}'), st.undoLabel == null ? null : st.undo, keys: _cmd('Z')),
          MenuLine(Icons.redo, st.redoLabel == null ? tr('Rétablir', 'Redo') : tr('Rétablir : ${st.redoLabel}', 'Redo: ${st.redoLabel}'), st.redoLabel == null ? null : st.redo, keys: _cmd('⇧Z')),
        ]),
        (tr('Arbre', 'Tree'), [
          MenuLine(Icons.folder_open, tr('Ouvrir un GEDCOM', 'Open a GEDCOM'), () => openTree(context, st), keys: _cmd('O')),
          MenuLine(Icons.move_to_inbox_outlined, tr('Venir d’un autre logiciel', 'Come from another program'), () => showImport(context, st)),
          MenuLine(Icons.history_edu, tr('Saisir un acte', 'Enter a record'), () => showDeed(context, st), keys: _cmd('N')),
          MenuLine(Icons.merge, tr('Comparer et fusionner un GEDCOM', 'Compare and merge a GEDCOM'), () => compareWith(context, st)),
          MenuLine(Icons.spellcheck, tr('Corriger lieux, professions et noms', 'Correct places, occupations and surnames'), () => showValues(context, st)),
          MenuLine(Icons.copy, tr('Enregistrer une copie', 'Save a copy'), saveCopy),
          MenuLine(Icons.devices, st.share.disputes.isEmpty ? tr('Plusieurs appareils', 'Several devices') : tr('Plusieurs appareils (${st.share.disputes.length} à départager)', 'Several devices (${st.share.disputes.length} to settle)'), () => showShare(context, st)),
          MenuLine(Icons.settings_backup_restore, tr('Revenir à une sauvegarde', 'Go back to a backup'), st.path == null ? null : () => showBackups(context, st)),
          MenuLine(Icons.home_outlined, tr('Retour à l’accueil', 'Back to start'), () async => await canLeave(context, st) ? st.close() : null),
        ]),
        (tr('Imprimer et partager', 'Print and share'), [
          MenuLine(Icons.print_outlined, tr('Imprimer un arbre', 'Print a tree'), () => openPrint(context, st)),
          MenuLine(Icons.ios_share, tr('Exporter un rapport ou une image', 'Export a report or picture'), export, keys: _cmd('E')),
        ]),
        (tr('Réglages', 'Settings'), [
          MenuLine(Icons.palette_outlined, tr('Thème', 'Theme'), () => showThemes(context, st)),
          MenuLine(Icons.text_increase, tr('Taille du texte', 'Text size'), () => showTextSize(context, st), keys: _cmd('+')),
          MenuLine(Icons.photo_library_outlined, tr('Emplacement des médias', 'Media location'), () => showMediaPlaces(context, st)),
          MenuLine(Icons.hub_outlined, tr('Assistants IA', 'AI assistants'), () => showAssistant(context, st)),
          MenuLine(Icons.language, isFrench ? 'English' : 'Français', () => st.setLanguage(!isFrench)),
        ]),
        (tr('Aide', 'Help'), [
          MenuLine(Icons.school_outlined, tr('Premiers pas', 'First steps'), () => showFirstSteps(context, st)),
          MenuLine(Icons.menu_book_outlined, tr('Guide illustré', 'Illustrated guide'), () => showGuide(context, st), keys: 'F1'),
          MenuLine(Icons.keyboard_outlined, tr('Signes et raccourcis', 'Signs and shortcuts'), legend),
          MenuLine(Icons.auto_awesome_outlined, tr('Nouveautés', 'What’s new'), () => showNews(context, news.take(3).toList())),
          MenuLine(Icons.system_update_alt, tr('Mises à jour', 'Updates'), () => showUpdates(context, st)),
        ]),
      ]);

  void _walk(LogicalKeyboardKey k, bool shift) {
    final p = st.selected ?? st.root;
    final Person? q;
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowUp) {
      q = shift ? (p.mother ?? p.father) : (p.father ?? p.mother);
    } else if (k == LogicalKeyboardKey.arrowRight && shift) {
      q = p.partners.firstOrNull;
    } else if (k == LogicalKeyboardKey.arrowRight) {
      // Redescend par le chemin d'où l'on vient plutôt que par l'aîné.
      final i = st.threadPath.indexOf(p);
      final next = i >= 0 && i + 1 < st.threadPath.length ? st.threadPath[i + 1] : null;
      q = next != null && p.children.contains(next) ? next : p.children.firstOrNull;
    } else {
      final all = [p, ...p.siblings]..sort((a, b) => a.id.compareTo(b.id));
      q = all.length < 2 ? null : all[(all.indexOf(p) + 1) % all.length];
    }
    if (q != null) st.select(q);
  }

  KeyEventResult _key(FocusNode n, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final h = HardwareKeyboard.instance, k = e.logicalKey;
    final cmd = Platform.isMacOS ? h.isMetaPressed : h.isControlPressed;
    if (cmd) {
      if (k == LogicalKeyboardKey.keyF) { h.isShiftPressed ? panel.currentState?.openFilter() : searchFocus.requestFocus(); }
      else if (k == LogicalKeyboardKey.keyE) { export(); }
      else if (k == LogicalKeyboardKey.keyO) { openTree(context, st); }
      else if (k == LogicalKeyboardKey.keyS) { st.path == null ? saveCopy() : st.flush(); }
      else if (k == LogicalKeyboardKey.keyN) { showDeed(context, st); }
      else if (_typing) return KeyEventResult.ignored;
      else if (k == LogicalKeyboardKey.keyZ) { h.isShiftPressed ? st.redo() : st.undo(); }
      else if (k == LogicalKeyboardKey.keyY) { st.redo(); }
      else return KeyEventResult.ignored;
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      if (_typing) {
        canvasFocus.requestFocus();
      } else if (st.selected != null) {
        st.select(null);
      } else {
        st.clearFilter();
      }
      return KeyEventResult.handled;
    }
    if (_typing) return KeyEventResult.ignored;
    if ({LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowDown}.contains(k)) {
      _walk(k, h.isShiftPressed);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter && canvasFocus.hasPrimaryFocus && st.selected != null) {
      st.center(st.selected!);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyA) {
      enterFamily(context, st, st.selected ?? st.root);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.f2) {
      editPerson(context, st, st.selected ?? st.root);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyC) {
      CenterPicker(st).choose(context);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyH) {
      panel.currentState?.openSeen();
      return KeyEventResult.handled;
    }
    // Rangée des chiffres, par sa place : un clavier français y écrit « & é " ».
    const row = [
      PhysicalKeyboardKey.digit1, PhysicalKeyboardKey.digit2, PhysicalKeyboardKey.digit3, PhysicalKeyboardKey.digit4, PhysicalKeyboardKey.digit5, //
      PhysicalKeyboardKey.digit6, PhysicalKeyboardKey.digit7, PhysicalKeyboardKey.digit8, PhysicalKeyboardKey.digit9, PhysicalKeyboardKey.digit0
    ];
    final i = row.indexOf(e.physicalKey);
    if (i >= 0) {
      st.show(ViewKind.values[i]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool get _typing {
    final c = FocusManager.instance.primaryFocus?.context;
    return c != null && (c.widget is EditableText || c.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  @override
  Widget build(BuildContext context) {
    final canvas = _drawn, timed = st.view == ViewKind.trip, thread = canvas && !timed && st.threadPath.length > 1;
    if (timed) trip.calm(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    final low = timed ? tripBarHeight(context) + 14 : thread ? threadBarHeight(context) + 20 : 20.0;
    return HelpTopic(_topic, child: Focus(
        focusNode: canvasFocus,
        autofocus: true,
        onKeyEvent: _key,
        child: Scaffold(
            body: Column(children: [
          if (st.locked) NewerGuard(st),
          if (st.status == SaveStatus.failed || st.changedOutside) SaveGuard(st, saveCopy),
          ListenableBuilder(listenable: st.share, builder: (_, __) => st.share.disputes.isEmpty && st.share.state != ShareState.broken ? const SizedBox.shrink() : ShareGuard(st)),
          Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!_wide) ...[
            SidePanel(key: panel, state: st, trip: trip, onPlace: (r) => scene.currentState?.goTo(r), frame: options, searchFocus: searchFocus, menu: _menu(), onExport: export, sites: _sites),
            const CustomPaint(size: Size(2, double.infinity), painter: _Seam()),
          ],
          Expanded(
              child: Stack(children: [
            Positioned.fill(
                bottom: timed ? tripBarHeight(context) : thread ? threadBarHeight(context) : 0,
                child: Listener(
                    onPointerDown: (_) => canvas ? canvasFocus.requestFocus() : null,
                    child: switch (st.view) {
                      ViewKind.list => PeopleList(st, onFilter: () => panel.currentState?.openFilter()),
                      ViewKind.checks => ChecksView(st),
                      ViewKind.journal => JournalView(st),
                      ViewKind.frame => FrameView(key: frame, state: st, options: options),
                      _ => SceneView(key: scene, state: st, build: _build)
                    })),
            if (st.view == ViewKind.down && st.root.children.isEmpty)
              Align(
                  alignment: const Alignment(0, .32),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(tr('${st.root.firstName} n’a pas d’enfant dans l’arbre. Partez plutôt d’un ancêtre.', '${st.root.firstName} has no children in the tree. Start from an ancestor instead.')),
                    const SizedBox(height: 12),
                    Btn(icon: Icons.my_location, label: tr('Changer la personne centrale', 'Change the central person'), onTap: () => CenterPicker(st).choose(context)),
                  ])),
            if (timed) ...[
              Positioned(left: 24, top: 66, child: TripYear(trip)),
              if (MediaQuery.sizeOf(context).height > 480 + 200 * textGrowth(context)) Positioned(left: 14, bottom: tripBarHeight(context) + 14, child: IgnorePointer(child: TripLegend(trip))),
              Positioned(left: 0, right: 0, bottom: 0, child: TripBar(trip, onFilm: () => showFilm(context, trip, view: scene.currentState?.seen))),
            ],
            if (canvas && !timed && !thread) Positioned(left: 20, bottom: 16, child: IgnorePointer(child: _status())),
            Positioned(left: 18, right: 18, top: 14, child: _bar()),
            Positioned(right: 18, bottom: low, child: _controls(canvas)),
            if (thread) Positioned(left: 0, right: 0, bottom: 0, child: ThreadBar(st)),
            // À gauche des boutons : le même bouton l'ouvre et le ferme.
            if (_notes)
              Positioned(
                  right: 66,
                  bottom: low,
                  top: 62,
                  left: 12,
                  child: Align(
                      alignment: Alignment.bottomRight,
                      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 360 * textGrowth(context), maxHeight: 340 * textGrowth(context)), child: NotepadPanel(st.notepad, onClose: toggleNotes)))),
          ])),
        ]))]))));
  }

  /// Ce que F1 explique ici.
  String get _topic => switch (st.view) {
        ViewKind.trip => 'epoques',
        ViewKind.frame => 'cadre',
        ViewKind.journal => switch (st.journalPart) { JournalPart.strengthen => 'consolider', JournalPart.registers => 'registres', _ => 'recherche' },
        _ when st.selected != null => 'fiche',
        ViewKind.list => 'liste',
        ViewKind.checks => 'anomalies',
        _ when panel.currentState?.tab == PanelTab.filter => 'filtrer',
        _ => 'dessin',
      };

  void toggleNotes() {
    setState(() => _notes = !_notes);
    if (!_notes) canvasFocus.requestFocus();
  }

  Widget _bar() => LayoutBuilder(
      builder: (_, box) => Row(children: [
            Btn(
                icon: _wide ? Icons.keyboard_double_arrow_right : Icons.keyboard_double_arrow_left,
                tip: _wide ? tr('Montrer le panneau', 'Show the panel') : tr('Cacher le panneau', 'Hide the panel'),
                onTap: () => setState(() => _wide = !_wide)),
            const SizedBox(width: 8),
            Flexible(child: GuideSpot('vues', child: ViewBar(st, width: box.maxWidth))),
            const SizedBox(width: 8),
            GuideSpot('cadre', child: Btn(
                icon: Icons.filter_frames_outlined,
                label: box.maxWidth < 700 ? null : ViewKind.frame.label,
                tip: tr('Un tableau de vos ancêtres, à encadrer', 'A picture of your ancestors, ready to frame'),
                on: st.view == ViewKind.frame,
                onTap: () => st.show(ViewKind.frame))),
            const SizedBox(width: 8),
            GuideSpot('epoques', child: Btn(
                icon: Icons.history,
                label: box.maxWidth < 860 ? null : ViewKind.trip.label,
                tip: tr('Remonter le temps : où vivait chacun, année après année', 'Travel through time: where everyone lived, year after year'),
                on: st.view == ViewKind.trip,
                onTap: () => st.show(ViewKind.trip))),
            const SizedBox(width: 8),
            GuideSpot('exporter', child: Btn(icon: Icons.ios_share, tip: tr('Exporter et imprimer', 'Export and print'), onTap: export)),
          ]));

  Widget _status() {
    final (text, color) = switch (st.status) {
      SaveStatus.saved => (tr('Enregistré', 'Saved'), C.dim),
      SaveStatus.pending => (tr('Enregistrement…', 'Saving…'), C.dim),
      SaveStatus.failed => (tr('Non enregistré', 'Not saved'), C.redSoft),
      SaveStatus.unsaved => (st.isExample ? tr('Exemple', 'Example') : tr('Non enregistré', 'Not saved'), C.dim),
    };
    return Text(text, style: small.copyWith(color: color));
  }

  Widget _controls(bool canvas) {
    final r = st.view.depthRange;
    Widget box(IconData i, String tip, VoidCallback f) => Padding(padding: const EdgeInsets.only(top: 4), child: DecoratedBox(decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(6)), child: Btn(icon: i, tip: tip, onTap: f)));
    final trees = const {ViewKind.thread, ViewKind.up, ViewKind.down, ViewKind.hourglass}.contains(st.view);
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      if (trees) ...[
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (st.showsProofs) const Padding(padding: EdgeInsets.only(bottom: 6), child: ProofLegend()),
          DecoratedBox(
              decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(6)),
              child: GuideSpot('preuves', child: Btn(icon: Icons.verified_outlined, label: tr('Preuves', 'Evidence'), tip: tr('Montrer par le trait ce qui est prouvé', 'Show what is proven with the line style'), on: st.showsProofs, onTap: () => st.showProofLines(!st.showsProofs)))),
        ]),
        const SizedBox(width: 8),
      ],
      if (r != null)
        Container(
            padding: const EdgeInsets.only(left: 14),
            decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(6)),
            child: Row(children: [
              Text(st.view == ViewKind.relations ? tr('Cercles', 'Circles') : tr('Générations', 'Generations'), style: strong),
              const SizedBox(width: 12),
              Btn(icon: Icons.remove, tip: tr('Moins', 'Fewer'), onTap: st.depth > r.$1 ? () => st.setDepth(st.depth - 1) : null),
              SizedBox(width: 34, child: Text('${st.depth}', textAlign: TextAlign.center, style: strong)),
              Btn(icon: Icons.add, tip: tr('Plus', 'More'), onTap: st.depth < r.$2 ? () => st.setDepth(st.depth + 1) : null),
            ])),
      const SizedBox(width: 8),
      Column(mainAxisSize: MainAxisSize.min, children: [
        if (canvas) ...[
          box(Icons.add, tr('Agrandir', 'Zoom in'), () => scene.currentState?.zoomBy(1.6)),
          box(Icons.remove, tr('Réduire', 'Zoom out'), () => scene.currentState?.zoomBy(1 / 1.6)),
          box(Icons.fit_screen, tr('Tout voir', 'See everything'), () => scene.currentState?.fitAll()),
        ],
        Padding(
            padding: const EdgeInsets.only(top: 4),
            child: DecoratedBox(
                decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(6)),
                child: GuideSpot('bloc-notes', child: Btn(icon: Icons.sticky_note_2_outlined, tip: _notes ? tr('Fermer le bloc-notes', 'Close the notepad') : tr('Bloc-notes', 'Notepad'), on: _notes, onTap: toggleNotes)))),
      ])
    ]);
  }
}

class _Seam extends CustomPainter {
  const _Seam();
  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = C.deep);
    for (var y = 0.0; y < s.height; y += 11) {
      c.drawLine(Offset(1, y), Offset(1, y + 6), Paint()..color = C.veil(0.33)..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(_) => false;
}

/// Le chemin entre la personne choisie et la personne centrale.
double threadBarHeight(BuildContext c) => max(78, 34 + 46 * textGrowth(c));

class ThreadBar extends StatelessWidget {
  final AppState st;
  const ThreadBar(this.st, {super.key});
  @override
  Widget build(BuildContext context) => Container(
      height: threadBarHeight(context),
      decoration: BoxDecoration(color: C.deep, border: Border(top: BorderSide(color: C.red, width: 2))),
      child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          itemCount: st.threadPath.length,
          separatorBuilder: (_, __) => Center(child: SizedBox(width: 20, child: Divider(color: C.red, thickness: 2))),
          itemBuilder: (_, i) {
            final p = st.threadPath[i];
            return ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 190),
                child: RowTap(
                    on: p == st.selected,
                    onTap: () => st.select(p),
                    onDoubleTap: () => st.center(p),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, style: strong, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(p.span, style: small, maxLines: 1),
                    ])));
          }));
}

/// Bandeau : l'enregistrement a échoué, ou le fichier a changé à côté.
/// Dit, tant que l'arbre est ouvert, pourquoi rien ne s'y modifie.
class NewerGuard extends StatelessWidget {
  final AppState st;
  const NewerGuard(this.st, {super.key});
  @override
  Widget build(BuildContext context) => Material(
      color: C.deep,
      child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.red, width: 2))),
          child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(newerText, style: strong),
            Btn(label: tr('Chercher une mise à jour', 'Check for updates'), onTap: () => showUpdates(context, st)),
          ])));
}

class SaveGuard extends StatelessWidget {
  final AppState st;
  final VoidCallback onCopy;
  const SaveGuard(this.st, this.onCopy, {super.key});
  @override
  Widget build(BuildContext context) {
    final failed = st.status == SaveStatus.failed, ink = failed ? strong.copyWith(color: C.deep) : strong;
    return Material(
        color: failed ? C.red : C.deep,
        child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
            decoration: failed ? null : BoxDecoration(border: Border(bottom: BorderSide(color: C.red, width: 2))),
            child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(
                  failed
                      ? tr('Vos modifications ne sont pas enregistrées. ${st.saveError ?? ''}', 'Your changes are not saved. ${st.saveError ?? ''}')
                      : tr('Un autre logiciel a modifié ce fichier.', 'Another program changed this file.'),
                  style: ink),
              // Recharger effacerait des modifications non enregistrées.
              if (!failed) Btn(label: tr('Recharger', 'Reload'), onTap: () => _tryRead(context, st.reload)),
              if (st.changedOutside) Btn(label: tr('Comparer et fusionner', 'Compare and merge'), onTap: () => compareWith(context, st, st.path!)),
              if (failed) Btn(label: tr('Enregistrer une copie', 'Save a copy'), onTap: onCopy),
            ])));
  }
}

Future<void> _tryRead(BuildContext context, Future<void> Function() f) async {
  try {
    await f();
  } on GedcomFormatException catch (e) {
    if (context.mounted) say(context, e.message);
  } on FileSystemException {
    if (context.mounted) say(context, tr('Ce fichier n’est plus accessible.', 'This file can no longer be opened.'));
  }
}

/// Compare l'arbre ouvert avec un autre fichier, puis fusionne les choix.
Future<void> compareWith(BuildContext context, AppState st, [String? file]) async {
  if (refuses(st)) return;
  file ??= (await openFile(acceptedTypeGroups: [gedcomType]))?.path;
  if (file == null) return;
  final from = file;
  await _tryRead(context, () async {
    final other = await st.readOther(from);
    if (context.mounted) await showCompare(context, st, other, from);
  });
}
