/// Réglages : les pages thème et disposition, nouveautés, emplacement des médias.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../gedcom/store.dart';
import '../i18n.dart';
import '../news.dart';
import '../update.dart';
import 'arrangement.dart';
import 'guide.dart';
import 'look.dart';
import 'scenes/scene.dart' show drawWool;
import 'state.dart';
import 'theme.dart';

final _json = XTypeGroup(label: 'JSON', extensions: const ['json'], uniformTypeIdentifiers: const ['public.json']);

// -------------------------------------------------------------------- thèmes

/// La page « Thème » de la personnalisation.
class ThemePage extends StatefulWidget {
  final AppState st;
  const ThemePage(this.st, {super.key});
  @override
  State<ThemePage> createState() => _ThemePageState();
}

class _ThemePageState extends State<ThemePage> {
  String? message;
  AppState get st => widget.st;

  Future<void> _create() async {
    final loc = await getSaveLocation(suggestedName: tr('mon-theme.json', 'my-theme.json'), acceptedTypeGroups: [_json]);
    if (loc == null) return;
    final path = loc.path.toLowerCase().endsWith('.json') ? loc.path : '${loc.path}.json';
    try {
      await writeTextSafely(path, C.look.toJson(as: tr('Mon thème', 'My theme')));
      message = tr('Modèle créé avec les couleurs actuelles : $path. Modifiez-le dans un éditeur de texte, puis importez-le.', 'Template created from the current colours: $path. Edit it in a text editor, then import it.');
    } on FileSystemException catch (e) {
      message = tr('Écriture impossible : ${e.message}', 'Could not write: ${e.message}');
    }
    if (mounted) setState(() {});
  }

  Future<void> _import() async {
    final f = await openFile(acceptedTypeGroups: [_json]);
    if (f == null) return;
    try {
      final l = st.importLook(await File(f.path).readAsString());
      final where = !st.autoLook
          ? tr('« ${l.name} » est en place.', '“${l.name}” is applied.')
          : l.dark
              ? tr('« ${l.name} » est votre thème sombre.', '“${l.name}” is your dark theme.')
              : tr('« ${l.name} » est votre thème clair.', '“${l.name}” is your light theme.');
      message = l.fixes.isEmpty
          ? tr('$where Tous ses contrastes conviennent.', '$where All its contrasts are fine.')
          : tr('$where Pour rester lisible, Filiation a ajusté : ${l.fixes.join(' ; ')}.', '$where To stay readable, Filiation adjusted: ${l.fixes.join('; ')}.');
    } on FormatException catch (e) {
      message = e.message;
    } on FileSystemException catch (e) {
      message = tr('Lecture impossible : ${e.message}', 'Could not read: ${e.message}');
    }
    if (mounted) setState(() {});
  }

  static const _column = 84.0;

  Widget _pairHead() => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(children: [
        const Spacer(),
        for (final dark in [false, true])
          SizedBox(
              width: _column,
              child: Column(children: [
                Icon(dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined, size: 20, color: C.dim),
                Text(dark ? tr('Sombre', 'Dark') : tr('Clair', 'Light'), style: strong),
                Text(dark == st.systemDark ? tr('actif', 'active') : '', style: small),
              ])),
      ]));

  Widget _pairRow(Look l) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        _Swatch(l),
        const SizedBox(width: 14),
        Expanded(child: Text(lookName(l), style: strong)),
        if (l.custom) Btn(icon: Icons.close, tip: tr('Retirer ce thème', 'Remove this theme'), onTap: () => setState(() => st.removeLook(l))),
        for (final dark in [false, true])
          SizedBox(
              width: _column,
              child: Semantics(
                  inMutuallyExclusiveGroup: true,
                  checked: st.lookFor(dark: dark).id == l.id,
                  label: dark ? tr('${lookName(l)} en mode sombre', '${lookName(l)} in dark mode') : tr('${lookName(l)} en mode clair', '${lookName(l)} in light mode'),
                  child: IconButton(
                      key: ValueKey('${l.id}-${dark ? 'sombre' : 'clair'}'),
                      icon: Icon(st.lookFor(dark: dark).id == l.id ? Icons.radio_button_checked : Icons.radio_button_off, size: 22, color: st.lookFor(dark: dark).id == l.id ? C.red : C.dim),
                      onPressed: () => setState(() {
                            message = null;
                            st.setLookFor(l, dark: dark);
                          })))),
      ]));

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                SwitchLine(
                    tr('Suivre l’ordinateur', 'Follow the computer'),
                    tr('Filiation passe du clair au sombre en même temps que votre ordinateur. Choisissez un thème pour chacun.', 'Filiation switches between light and dark along with your computer. Choose a theme for each.'),
                    st.autoLook,
                    (v) => setState(() {
                          message = null;
                          st.setAutoLook(v);
                        })),
                const SizedBox(height: 6),
                if (st.autoLook) _pairHead(),
                for (final l in st.looks)
                  if (st.autoLook) _pairRow(l) else Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Semantics(
                          selected: l.id == C.look.id,
                          child: RowTap(
                              on: l.id == C.look.id,
                              onTap: () => setState(() {
                                    message = null;
                                    st.setLook(l);
                                  }),
                              child: Row(children: [
                                _Swatch(l),
                                const SizedBox(width: 14),
                                Expanded(child: Text(lookName(l), style: strong)),
                                if (l.id == C.look.id) Icon(Icons.check, size: 20, color: C.red, semanticLabel: tr('en cours', 'current')),
                                if (l.custom) ...[
                                  const SizedBox(width: 8),
                                  Btn(icon: Icons.close, tip: tr('Retirer ce thème', 'Remove this theme'), onTap: () => setState(() => st.removeLook(l))),
                                ],
                              ])))),
                Section(tr('Votre propre thème', 'Your own theme'),
                    note: tr('Le modèle est un fichier JSON avec les couleurs du thème choisi et leur mode d’emploi. Une couleur trop peu contrastée est ajustée à l’import.',
                        'The template is a JSON file with the chosen theme’s colours and instructions. Colours without enough contrast are adjusted on import.')),
                const SizedBox(height: 4),
                Wrap(spacing: 7, runSpacing: 7, children: [
                  Btn(icon: Icons.note_add_outlined, label: tr('Créer un modèle', 'Create a template'), onTap: _create),
                  Btn(icon: Icons.file_open_outlined, label: tr('Importer un thème', 'Import a theme'), onTap: _import),
                ]),
                if (message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Semantics(liveRegion: true, child: SelectableText(message!))),
              ]);
}

/// Un aperçu : le fond, le panneau, un mot et les six laines.
/// Le premier écran du premier lancement : on choisit ses couleurs, puis on entre.
class FirstLook extends StatelessWidget {
  final AppState st;
  const FirstLook(this.st, {super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
      body: Center(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 780),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(tr('Bienvenue dans Filiation', 'Welcome to Filiation'), style: h2.copyWith(fontSize: 34))),
                      Btn(label: isFrench ? 'English' : 'Français', onTap: () => st.setLanguage(!isFrench)),
                    ]),
                    const SizedBox(height: 10),
                    Text(tr('Choisissez vos couleurs. Vous pourrez en changer à tout moment, dans le menu.', 'Choose your colours. You can change them at any time, in the menu.'), style: const TextStyle(fontSize: 17, height: 1.4)),
                    const SizedBox(height: 22),
                    Wrap(spacing: 14, runSpacing: 14, children: [for (final l in st.looks) _LookCard(l, on: l.id == C.look.id, onTap: () => st.tryLook(l))]),
                    const SizedBox(height: 26),
                    FilledButton(onPressed: () => st.setLook(C.look), child: Text(tr('Continuer avec « ${lookName(C.look)} »', 'Continue with “${lookName(C.look)}”'))),
                    const SizedBox(height: 12),
                    Btn(
                        icon: Icons.brightness_6_outlined,
                        label: tr('Ou suivre le mode clair ou sombre de l’ordinateur', 'Or follow the computer’s light or dark mode'),
                        tip: tr('Le thème choisi sert pour son mode. L’autre se choisit dans le menu, sous « Personnalisation ».', 'The chosen theme is used for its mode. Choose the other one in the menu, under “Personalisation”.'),
                        onTap: () => st.setAutoLook(true)),
                  ])))));
}

class _LookCard extends StatelessWidget {
  final Look l;
  final bool on;
  final VoidCallback onTap;
  const _LookCard(this.l, {required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
      button: true,
      selected: on,
      label: lookName(l),
      excludeSemantics: true,
      child: Material(
          color: l.ground,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: on ? C.red : C.dim, width: on ? 4 : 1)),
          child: InkWell(
              onTap: onTap,
              child: SizedBox(
                  width: 240,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(height: 96, child: CustomPaint(painter: _LookSketch(l))),
                    Container(
                        color: l.panel,
                        padding: const EdgeInsets.fromLTRB(14, 10, 12, 11),
                        child: Row(children: [
                          Expanded(child: Text(lookName(l), style: strong.copyWith(color: l.text))),
                          Icon(on ? Icons.radio_button_checked : Icons.radio_button_off, size: 20, color: on ? l.accent : l.text2),
                        ])),
                  ])))));
}

/// Un bout d'arbre aux couleurs du thème.
class _LookSketch extends CustomPainter {
  final Look l;
  const _LookSketch(this.l);
  @override
  void paint(Canvas c, Size s) {
    final mid = Offset(s.width * .66, s.height / 2);
    for (var i = 0; i < 4; i++) {
      final y = s.height * (.17 + i * .22);
      drawWool(c, Path()..moveTo(18, y)..cubicTo(s.width * .36, y, s.width * .36, mid.dy, mid.dx, mid.dy), l.lines[i], 6, shadow: false);
    }
    drawWool(c, Path()..moveTo(mid.dx, mid.dy)..lineTo(s.width - 30, mid.dy), l.trunk, 9, shadow: false);
    c.drawCircle(Offset(s.width - 28, mid.dy), 8, Paint()..color = l.accent);
  }

  @override
  bool shouldRepaint(_LookSketch old) => old.l != l;
}

class _Swatch extends StatelessWidget {
  final Look l;
  const _Swatch(this.l);
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
      child: Container(
          width: 190,
          height: 44,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: l.ground, borderRadius: BorderRadius.circular(5), border: Border.all(color: l.neutral)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 52, color: l.panel, alignment: Alignment.center, child: Text('Aa', style: TextStyle(color: l.text, fontWeight: FontWeight.w800, fontSize: 17))),
            const SizedBox(width: 10),
            Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(height: 4, color: l.accent),
              const SizedBox(height: 8),
              Row(children: [for (final c in l.lines) Expanded(child: Container(height: 9, margin: const EdgeInsets.only(right: 4), decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(5))))]),
            ])),
            const SizedBox(width: 6),
          ])));
}

// -------------------------------------------------------------- disposition

/// La page « Disposition » de la personnalisation.
class LayoutPage extends StatelessWidget {
  final AppState st;
  const LayoutPage(this.st, {super.key});
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(st.isOpen
            ? tr('La fenêtre change aussitôt. Votre arbre, lui, ne change pas.', 'The window changes at once. Your tree does not change.')
            : tr('La fenêtre sera rangée ainsi à l’ouverture d’un arbre.', 'The window will be arranged this way when you open a tree.')),
        const SizedBox(height: 10),
        for (final a in Arrangement.values)
          Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Semantics(
                  selected: a == st.arrangement,
                  child: RowTap(
                      on: a == st.arrangement,
                      onTap: () => st.setArrangement(a),
                      child: Row(children: [
                        CustomPaint(size: const Size(96, 62), painter: _ArrangementSketch(a, C.look)),
                        const SizedBox(width: 16),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a.label, style: strong), Text(a.note, style: small)])),
                        if (a == st.arrangement) Icon(Icons.check, size: 20, color: C.red, semanticLabel: tr('en cours', 'current')),
                      ])))),
      ]);
}

/// La fenêtre en petit, aux couleurs du thème.
class _ArrangementSketch extends CustomPainter {
  final Arrangement a;
  final Look l;
  const _ArrangementSketch(this.a, this.l);
  @override
  void paint(Canvas c, Size s) {
    final edge = Paint()..color = l.neutral..style = PaintingStyle.stroke, all = RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(5));
    void fill(double x, double y, double w, double h, Color k) => c.drawRect(Rect.fromLTWH(x, y, w, h), Paint()..color = k);
    void lines(double x, double y, double w, int n) {
      for (var i = 0; i < n; i++) {
        fill(x, y + i * 7, w, 2.5, l.text2);
      }
    }

    c.save();
    c.clipRRect(all);
    c.drawRect(Offset.zero & s, Paint()..color = l.ground);
    switch (a) {
      case Arrangement.fil:
        fill(0, 0, 28, s.height, l.panel);
        lines(5, 9, 17, 6);
        for (final y in [14.0, 26.0, 40.0, 52.0]) {
          c.drawPath(Path()..moveTo(38, y)..cubicTo(62, y, 62, 33, 86, 33), Paint()..color = l.accent..style = PaintingStyle.stroke..strokeWidth = 2);
        }
      case Arrangement.onglets:
        fill(0, 0, s.width, 13, l.panel);
        for (var i = 0; i < 3; i++) {
          fill(5 + i * 24, 4, 21, 9, i == 1 ? l.ground : l.neutral);
        }
        fill(29, 3, 21, 2, l.accent);
        fill(0, 13, 24, s.height, l.panel);
        lines(5, 20, 14, 5);
        lines(32, 22, 24, 5);
        lines(63, 22, 24, 5);
      case Arrangement.volets:
        fill(0, 0, s.width, 9, l.panel);
        fill(0, 9, 22, s.height, l.panel);
        fill(s.width - 20, 9, 20, s.height, l.panel);
        lines(4, 15, 14, 6);
        lines(s.width - 16, 15, 12, 6);
        for (var i = 0; i < 4; i++) {
          fill(26 + i * 12, 14, 10, 7, l.neutral);
        }
        fill(26, 26, 46, 14, l.accent);
        fill(26, 45, 21, 7, l.neutral);
        fill(51, 45, 21, 7, l.neutral);
    }
    c.restore();
    c.drawRRect(all, edge);
  }

  @override
  bool shouldRepaint(_ArrangementSketch o) => o.a != a || o.l != l;
}

// --------------------------------------------------------------- nouveautés

Future<void> showNews(BuildContext context, List<(String, List<(String, String)>)> list) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
            title: Text(list.length == 1 ? tr('Nouveautés de la version ${list.first.$1}', 'What’s new in version ${list.first.$1}') : tr('Nouveautés', 'What’s new')),
            content: SizedBox(
                width: 520,
                child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final (v, lines) in list) ...[
                    if (list.length > 1) Section(tr('Version $v', 'Version $v')),
                    for (final l in lines)
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Padding(padding: const EdgeInsets.only(top: 8, right: 11), child: Container(width: 6, height: 6, decoration: BoxDecoration(color: C.red, shape: BoxShape.circle))),
                            Expanded(child: Text(newsLine(l))),
                          ])),
                  ]
                ]))),
            actions: [
              TextButton(onPressed: () => launchUrl(Uri.https('github.com', '/Methode-dev/Filiation/releases/tag/v$appVersion')), child: Text(tr('Tout le détail', 'Full details'))),
              FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Fermer', 'Close'))),
            ]));

// ------------------------------------------------------------------- médias

Future<void> showMediaPlaces(BuildContext context, AppState st) => showDialog<void>(context: context, builder: (_) => HelpTopic('medias', child: _Places(st)));

class _Places extends StatefulWidget {
  final AppState st;
  const _Places(this.st);
  @override
  State<_Places> createState() => _PlacesState();
}

class _PlacesState extends State<_Places> {
  String? message;
  AppState get st => widget.st;

  Future<void> _add() async {
    final dir = await getDirectoryPath();
    if (dir == null) return;
    final n = st.addMediaRoot(dir);
    if (!mounted) return;
    setState(() => message = n == 0
        ? tr('Aucun des fichiers manquants n’est dans ce dossier. Choisissez celui qui contient vos médias, ou un de ses dossiers parents.', 'None of the missing files are in this folder. Choose the one holding your media, or one of its parent folders.')
        : count(n, tr('fichier retrouvé.', 'file found.'), tr('fichiers retrouvés.', 'files found.')));
  }

  @override
  Widget build(BuildContext context) {
    final (found, missing) = st.mediaCount;
    final roots = st.mediaRoots, moved = st.movedMedia;
    final folders = st.missingFolders.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return AlertDialog(
        title: Text(tr('Emplacement des médias', 'Media location')),
        content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  found + missing == 0
                      ? tr('Cet arbre n’a pas encore de média.', 'This tree has no media yet.')
                      : '${count(found, tr('fichier retrouvé', 'file found'), tr('fichiers retrouvés', 'files found'))}, ${count(missing, tr('introuvable', 'missing'), tr('introuvables', 'missing'))}.',
                  style: strong),
              const SizedBox(height: 6),
              Text(
                  st.path == null
                      ? tr('Enregistrez d’abord l’arbre : les médias se rangent à côté de lui.', 'Save the tree first: media are stored next to it.')
                      : tr('Les fichiers ajoutés dans Filiation sont copiés dans « ${AppState.mediaFolder(st.path!)} », à côté de l’arbre. Déplacez les deux ensemble et ils se retrouvent sans réglage. Ceux d’un autre logiciel gardent souvent l’adresse complète de l’ancien ordinateur.',
                          'Files added in Filiation are copied to “${AppState.mediaFolder(st.path!)}”, next to the tree. Move both together and they are found without any setting. Files from another program often keep the full address from the old computer.'),
                  style: small),
              if (folders.isNotEmpty) ...[
                Section(tr('Anciens dossiers introuvables', 'Old folders not found')),
                for (final f in folders.take(6)) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [Expanded(child: SelectableText(f.key)), const SizedBox(width: 10), Text('${f.value}', style: small)])),
                if (folders.length > 6) Text(tr('et ${folders.length - 6} autres dossiers', 'and ${folders.length - 6} more folders'), style: small),
              ],
              if (roots.isNotEmpty) ...[
                Section(tr('Dossiers de remplacement sur cet ordinateur', 'Replacement folders on this computer')),
                for (final r in roots)
                  Row(children: [
                    Expanded(child: SelectableText(r)),
                    Btn(icon: Icons.close, tip: tr('Ne plus chercher ici', 'Stop looking here'), onTap: () => setState(() {
                          st.removeMediaRoot(r);
                          message = null;
                        })),
                  ]),
              ],
              const SizedBox(height: 16),
              if (st.path != null)
                Wrap(spacing: 7, runSpacing: 7, children: [
                  if (missing > 0) Btn(icon: Icons.drive_file_move_outline, label: tr('Indiquer le nouveau dossier', 'Choose the new folder'), on: true, onTap: _add),
                  if (moved > 0)
                    Btn(
                        label: tr('Écrire ces adresses dans l’arbre ($moved)', 'Write these addresses to the tree ($moved)'),
                        tip: tr('Utile si d’autres logiciels lisent ce GEDCOM ici. S’annule comme toute modification.', 'Useful if other programs read this GEDCOM here. Can be undone like any change.'),
                        onTap: () => setState(() {
                              st.writeMediaPaths();
                              message = tr('Adresses mises à jour dans le GEDCOM.', 'Addresses updated in the GEDCOM.');
                            })),
                ]),
              if (message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Semantics(liveRegion: true, child: Text(message!))),
            ]))),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close')))]);
  }
}
