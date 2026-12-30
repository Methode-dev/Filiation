import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../gedcom/node.dart';
import '../i18n.dart';
import '../news.dart';
import '../model/tree.dart';
import 'assistant_view.dart';
import 'checks_view.dart';
import 'compare_view.dart';
import 'export_dialog.dart';
import 'forms.dart';
import 'frame.dart';
import 'journal_view.dart';
import 'list_view.dart';
import 'panel.dart';
import 'person_card.dart';
import 'scenes/map_scene.dart';
import 'scenes/round_scenes.dart';
import 'scenes/scene.dart';
import 'scenes/time_scene.dart';
import 'scenes/tree_scene.dart';
import 'main_menu.dart';
import 'settings.dart';
import 'state.dart';
import 'print_dialog.dart';
import 'theme.dart';
import 'update_bar.dart';

const gedcomType = XTypeGroup(label: 'GEDCOM', extensions: ['ged', 'gedcom'], uniformTypeIdentifiers: ['public.data']);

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
  path ??= (await openFile(acceptedTypeGroups: [gedcomType]))?.path;
  if (path == null || !context.mounted || !await canLeave(context, st)) return;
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

class WorkspaceState extends State<Workspace> {
  final scene = GlobalKey<SceneViewState>();
  final frame = GlobalKey<FrameViewState>();
  final panel = GlobalKey<SidePanelState>();
  final options = FrameOptions();
  final searchFocus = FocusNode(debugLabel: 'recherche');
  final canvasFocus = FocusNode(debugLabel: 'dessin');
  Sites? _sites;
  bool _wide = false;
  AppState get st => widget.state;

  @override
  void initState() {
    super.initState();
    WorldMap.load().then((_) => mounted ? setState(() {}) : null);
    st.loadGazetteer();
  }

  @override
  void dispose() {
    searchFocus.dispose();
    canvasFocus.dispose();
    options.dispose();
    super.dispose();
  }

  Scene _build() {
    if (st.view != ViewKind.map) return switch (st.view) {
      ViewKind.wheel => WheelScene(st),
      ViewKind.relations => RelationScene(st),
      ViewKind.time => TimeScene(st),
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
    } else if (v != ViewKind.list && v != ViewKind.checks) {
      render = (px, {bool framed = false}) => scene.currentState!.render(px, (px / 1.41421).round());
    }
    openExport(context, st, render);
  }

  void legend() => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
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
                      (tr('Entrée', 'Enter'), tr('centrer sur la personne choisie', 'centre on the selected person')),
                      ('← ↑', tr('vers le père', 'to the father')), (tr('Maj ←', 'Shift ←'), tr('vers la mère', 'to the mother')), ('→', tr('vers l’enfant', 'to the child')),
                      ('↓', tr('frère ou sœur suivant', 'next sibling')), ('1 – 9, 0', tr('changer de vue', 'switch view')),
                      (_cmd('E'), tr('exporter', 'export')), (_cmd('Z'), tr('annuler', 'undo')), (_cmd('⇧Z'), tr('rétablir', 'redo')), (tr('Échap', 'Esc'), tr('tout désélectionner', 'clear selection')),
                    ], 78)),
                  ]))),
              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Fermer', 'Close')))]));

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

  Widget _menu() => MainMenu(() => [
        ('', [
          MenuLine(Icons.undo, st.undoLabel == null ? tr('Annuler', 'Undo') : tr('Annuler : ${st.undoLabel}', 'Undo: ${st.undoLabel}'), st.undoLabel == null ? null : st.undo, keys: _cmd('Z')),
          MenuLine(Icons.redo, st.redoLabel == null ? tr('Rétablir', 'Redo') : tr('Rétablir : ${st.redoLabel}', 'Redo: ${st.redoLabel}'), st.redoLabel == null ? null : st.redo, keys: _cmd('⇧Z')),
        ]),
        (tr('Arbre', 'Tree'), [
          MenuLine(Icons.folder_open, tr('Ouvrir un GEDCOM', 'Open a GEDCOM'), () => openTree(context, st), keys: _cmd('O')),
          MenuLine(Icons.merge, tr('Comparer et fusionner un GEDCOM', 'Compare and merge a GEDCOM'), () => compareWith(context, st)),
          MenuLine(Icons.copy, tr('Enregistrer une copie', 'Save a copy'), saveCopy),
          MenuLine(Icons.home_outlined, tr('Retour à l’accueil', 'Back to start'), () async => await canLeave(context, st) ? st.close() : null),
        ]),
        (tr('Imprimer et partager', 'Print and share'), [
          MenuLine(Icons.print_outlined, tr('Imprimer un arbre', 'Print a tree'), () => openPrint(context, st)),
          MenuLine(Icons.ios_share, tr('Exporter un rapport ou une image', 'Export a report or picture'), export, keys: _cmd('E')),
        ]),
        (tr('Réglages', 'Settings'), [
          MenuLine(Icons.palette_outlined, tr('Thème', 'Theme'), () => showThemes(context, st)),
          MenuLine(Icons.photo_library_outlined, tr('Emplacement des médias', 'Media location'), () => showMediaPlaces(context, st)),
          MenuLine(Icons.hub_outlined, tr('Assistants IA', 'AI assistants'), () => showAssistant(context, st)),
          MenuLine(Icons.language, isFrench ? 'English' : 'Français', () => st.setLanguage(!isFrench)),
        ]),
        (tr('Aide', 'Help'), [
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
    if (k == LogicalKeyboardKey.keyC) {
      CenterPicker(st).choose(context);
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
    final canvas = !{ViewKind.list, ViewKind.frame, ViewKind.checks, ViewKind.journal}.contains(st.view);
    return Focus(
        focusNode: canvasFocus,
        autofocus: true,
        onKeyEvent: _key,
        child: Scaffold(
            body: Column(children: [
          if (st.status == SaveStatus.failed || st.changedOutside) SaveGuard(st, saveCopy),
          Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!_wide) ...[
            SidePanel(key: panel, state: st, frame: options, searchFocus: searchFocus, menu: _menu(), onExport: export, sites: _sites),
            const CustomPaint(size: Size(2, double.infinity), painter: _Seam()),
          ],
          Expanded(
              child: Stack(children: [
            Positioned.fill(
                bottom: canvas && st.threadPath.length > 1 ? 78 : 0,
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
            if (canvas && st.threadPath.length < 2) Positioned(left: 20, bottom: 16, child: IgnorePointer(child: _status())),
            Positioned(left: 18, right: 18, top: 14, child: _bar()),
            if (canvas || st.view.depthRange != null) Positioned(right: 18, bottom: st.threadPath.length > 1 && canvas ? 98 : 20, child: _controls(canvas)),
            if (canvas && st.threadPath.length > 1) Positioned(left: 0, right: 0, bottom: 0, child: ThreadBar(st)),
          ])),
        ]))])));
  }

  Widget _bar() => LayoutBuilder(builder: (_, box) {
        final compact = box.maxWidth < 1040;
        final issues = st.openIssues;
        Widget tab(ViewKind v) => Semantics(
            selected: st.view == v,
            button: true,
            child: InkWell(
                borderRadius: BorderRadius.circular(5),
                onTap: () => st.show(v),
                child: Container(
                    padding: EdgeInsets.symmetric(horizontal: compact ? 5.5 : 10.5, vertical: 7),
                    decoration: BoxDecoration(color: st.view == v ? C.wool : null, borderRadius: BorderRadius.circular(5)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(v.label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: compact ? 13 : 14, color: st.view == v ? C.deep : C.dim)),
                      if (v == ViewKind.checks && issues > 0)
                        Container(
                            margin: const EdgeInsets.only(left: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(8)),
                            child: Text('$issues', style: TextStyle(color: C.deep, fontSize: 12, fontWeight: FontWeight.w800)))
                    ]))));
        // Trop étroit pour les onglets : une seule liste, qui nomme la vue ouverte.
        final views = DecoratedBox(
            decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(6)),
            child: MenuBtn(icon: Icons.expand_more, label: tr('Vue : ${st.view.label}', 'View: ${st.view.label}'), items: [
              for (final v in ViewKind.values) (v == ViewKind.checks && issues > 0 ? '${v.label} ($issues)' : v.label, () => st.show(v))
            ]));
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Btn(
              icon: _wide ? Icons.keyboard_double_arrow_right : Icons.keyboard_double_arrow_left,
              tip: _wide ? tr('Montrer le panneau', 'Show the panel') : tr('Cacher le panneau', 'Hide the panel'),
              onTap: () => setState(() => _wide = !_wide)),
          const SizedBox(width: 8),
          if (box.maxWidth < 868) views else Flexible(
              child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(7)),
                  child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal, child: Row(mainAxisSize: MainAxisSize.min, children: [for (final v in ViewKind.values) tab(v)])))),
          const SizedBox(width: 8),
          Btn(icon: Icons.ios_share, tip: tr('Exporter et imprimer', 'Export and print'), onTap: export),
        ]);
      });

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
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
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
      if (canvas) ...[
        const SizedBox(width: 8),
        Column(mainAxisSize: MainAxisSize.min, children: [
          box(Icons.add, tr('Agrandir', 'Zoom in'), () => scene.currentState?.zoomBy(1.6)),
          box(Icons.remove, tr('Réduire', 'Zoom out'), () => scene.currentState?.zoomBy(1 / 1.6)),
          box(Icons.fit_screen, tr('Tout voir', 'See everything'), () => scene.currentState?.fitAll()),
        ])
      ]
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
class ThreadBar extends StatelessWidget {
  final AppState st;
  const ThreadBar(this.st, {super.key});
  @override
  Widget build(BuildContext context) => Container(
      height: 78,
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
  file ??= (await openFile(acceptedTypeGroups: [gedcomType]))?.path;
  if (file == null) return;
  final from = file;
  await _tryRead(context, () async {
    final other = await st.readOther(from);
    if (context.mounted) await showCompare(context, st, other, from);
  });
}
