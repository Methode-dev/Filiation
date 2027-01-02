/// Les endroits que le guide sait montrer : une goutte rouge s'y pose.
library;

import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n.dart';
import 'arrangement.dart';
import 'state.dart';
import 'theme.dart';

/// Marque un endroit de l'écran sous le nom [id].
class GuideSpot extends StatefulWidget {
  final String id;
  final Widget child;
  const GuideSpot(this.id, {super.key, required this.child});

  static final Map<String, List<_GuideSpotState>> _at = {};

  /// Sa place à l'écran, nulle s'il n'est pas affiché.
  static Rect? find(String id) {
    for (final s in _at[id]?.reversed ?? const Iterable<_GuideSpotState>.empty()) {
      final box = s.mounted ? s.context.findRenderObject() : null;
      if (box is RenderBox && box.attached && box.hasSize && !box.size.isEmpty) return box.localToGlobal(Offset.zero) & box.size;
    }
    return null;
  }

  static BuildContext? contextOf(String id) => _at[id]?.where((s) => s.mounted).lastOrNull?.context;

  @override
  State<GuideSpot> createState() => _GuideSpotState();
}

class _GuideSpotState extends State<GuideSpot> {
  late final String id = widget.id;
  @override
  void initState() {
    super.initState();
    (GuideSpot._at[id] ??= []).add(this);
  }

  @override
  void dispose() {
    GuideSpot._at[id]?.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Ce que le guide peut montrer : où se poser, que dire, et ce qu'il faut
/// ouvrir avant ([ready]).
class SpotPlan {
  final String at;
  final String Function() say;
  final void Function(AppState)? ready;
  const SpotPlan(this.at, this.say, [this.ready]);
}

String _inMenu(String fr, String en) => tr('Ouvrez le menu, puis « $fr ».', 'Open the menu, then “$en”.');
String _inCustom(String fr, String en) => tr('Ouvrez le menu, puis « Personnalisation », onglet « $fr ».', 'Open the menu, then “Personalisation”, “$en” tab.');
void _tree(AppState st) => const {ViewKind.thread, ViewKind.up, ViewKind.down, ViewKind.hourglass}.contains(st.front) ? null : st.show(ViewKind.thread);
void _someone(AppState st) => st.selected == null ? st.select(st.root) : null;
void _nobody(AppState st) => st.unpick();

final guideSpots = <String, SpotPlan>{
  'vues': SpotPlan('vues', () => tr('Changez de dessin ou de vue ici.', 'Change the drawing or the view here.')),
  'proches': SpotPlan('vues', () => tr('« Proches » est dans la liste « Arbre ».', '“Close family” is in the “Tree” list.')),
  'centre': SpotPlan('centre', () => tr('La personne au centre. Cliquez pour en choisir une autre.', 'The person in the centre. Click to choose another.')),
  'ajouter': SpotPlan('ajouter', () => tr('« Ajouter » crée un parent, un conjoint ou un enfant.', '“Add” creates a parent, a partner or a child.'), _someone),
  'recherche': SpotPlan('recherche', () => tr('Tapez un nom, un lieu ou une référence.', 'Type a name, a place or a reference.')),
  'filtrer': SpotPlan('filtrer', () => tr('Les critères sont dans cet onglet.', 'The criteria are in this tab.'), (st) {
    _nobody(st);
    if (st.view == ViewKind.frame) st.show(ViewKind.thread);
  }),
  'lignees': SpotPlan('lignees', () => tr('Chaque lignée, avec sa couleur et son blason.', 'Every line, with its colour and its shield.'), (st) {
    _nobody(st);
    if (st.view == ViewKind.frame || st.view == ViewKind.trip) st.show(ViewKind.thread);
  }),
  'epoques': SpotPlan('epoques', () => tr('« Époques » s’ouvre ici.', '“Through time” opens here.')),
  'croisements': SpotPlan('croisements', () => tr('« Croisements » compare vos branches.', '“Crossings” compares your branches.'), (st) {
    _nobody(st);
    st.show(ViewKind.trip);
  }),
  'video': SpotPlan('video', () => tr('« Vidéo » enregistre la carte.', '“Video” records the map.'), (st) => st.show(ViewKind.trip)),
  'preuves': SpotPlan('preuves', () => tr('« Preuves » dessine l’état de chaque lien.', '“Evidence” draws the state of each link.'), _tree),
  'journal': SpotPlan('journal', () => tr('Les onglets du journal.', 'The tabs of the journal.'), (st) => st.show(ViewKind.journal)),
  'bloc-notes': SpotPlan('bloc-notes', () => tr('Le bloc-notes s’ouvre ici.', 'The notepad opens here.')),
  'exporter': SpotPlan('exporter', () => tr('Images, rapports et GEDCOM sortent d’ici.', 'Pictures, reports and GEDCOM files come out here.')),
  'cadre': SpotPlan('cadre', () => tr('« Cadre » peint vos ancêtres.', '“Frame” paints your ancestors.')),
  'acte': SpotPlan('menu', () => _inMenu('Saisir un acte', 'Enter a record')),
  'sauvegardes': SpotPlan('menu', () => _inMenu('Revenir à une sauvegarde', 'Go back to a backup')),
  'partage': SpotPlan('menu', () => _inMenu('Plusieurs appareils', 'Several devices')),
  'assistant': SpotPlan('menu', () => _inMenu('Assistants IA', 'AI assistants')),
  'imprimer': SpotPlan('menu', () => _inMenu('Imprimer un arbre', 'Print a tree')),
  'import': SpotPlan('menu', () => _inMenu('Venir d’un autre logiciel', 'Come from another program')),
  'medias': SpotPlan('menu', () => _inMenu('Emplacement des médias', 'Media location')),
  'taille': SpotPlan('menu', () => _inCustom('Texte', 'Text')),
  'theme': SpotPlan('menu', () => _inCustom('Thème', 'Theme')),
  'disposition': SpotPlan('menu', () => _inCustom('Disposition', 'Layout')),
};

OverlayEntry? _drop;

void clearDrop() {
  _drop?.remove();
  _drop = null;
}

Future<void> showSpot(BuildContext context, AppState st, String id, {required VoidCallback back}) async {
  final plan = guideSpots[id];
  if (plan == null || !st.isOpen) return;
  clearDrop();
  final over = Navigator.of(context).overlay!;
  openPanel?.call();
  if (st.arrangement == Arrangement.onglets) st.leavePerson(); // la fiche cache les vues
  plan.ready?.call(st);
  // Le temps que la vue demandée s'affiche.
  for (var i = 0; i < 20 && GuideSpot.find(plan.at) == null; i++) {
    await WidgetsBinding.instance.endOfFrame;
  }
  await WidgetsBinding.instance.endOfFrame;
  final seat = GuideSpot.contextOf(plan.at);
  if (seat == null || !seat.mounted || !over.mounted) return;
  await Scrollable.ensureVisible(seat, alignment: .5);
  if (!over.mounted) return;
  over.insert(_drop = OverlayEntry(builder: (_) => _Drop(plan.at, plan.say(), back)));
}

/// Rouvre le panneau de gauche s'il est caché ; donné par l'espace de travail.
VoidCallback? openPanel;

class _Drop extends StatefulWidget {
  final String at, text;
  final VoidCallback back;
  const _Drop(this.at, this.text, this.back);
  @override
  State<_Drop> createState() => _DropState();
}

class _DropState extends State<_Drop> with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  Rect? _target;

  @override
  void initState() {
    super.initState();
    _target = GuideSpot.find(widget.at);
    _beat.addListener(_follow);
    HardwareKeyboard.instance.addHandler(_key);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_tap);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Trois rebonds, puis la goutte se pose. Sans animation, elle est posée.
    if (_beat.isAnimating || _beat.isCompleted) return;
    MediaQuery.disableAnimationsOf(context) ? _beat.value = 1 : _beat.repeat(reverse: true, count: 7);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_tap);
    _beat.dispose();
    super.dispose();
  }

  /// La fenêtre ou le panneau a pu changer de taille.
  void _follow() {
    final r = GuideSpot.find(widget.at);
    if (r != _target && mounted) setState(() => _target = r);
  }

  bool _key(KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) return false;
    clearDrop();
    return true;
  }

  /// Un clic à l'endroit montré fait ce qu'il doit, et la goutte s'en va.
  void _tap(PointerEvent e) {
    if (e is PointerDownEvent && (_target?.contains(e.position) ?? false)) WidgetsBinding.instance.addPostFrameCallback((_) => clearDrop());
  }

  @override
  Widget build(BuildContext context) {
    final t = GuideSpot.find(widget.at) ?? _target, s = MediaQuery.sizeOf(context);
    if (t == null) return const SizedBox.shrink();
    final k = textGrowth(context), w = min(300 * k, s.width - 24);
    // La goutte se pose du côté où il y a de la place, la carte derrière elle.
    final under = t.center.dy < s.height / 2, x = t.center.dx.clamp(26.0, s.width - 26);
    const high = 46.0;
    return Stack(children: [
      Positioned.fill(
          child: IgnorePointer(
              child: AnimatedBuilder(
                  animation: _beat,
                  builder: (_, __) => CustomPaint(painter: _DropPaint(t, x, under, Curves.easeInOut.transform(1 - _beat.value) * 9, C.red, C.deep))))),
      Positioned(
          left: (x - w / 2).clamp(12.0, max(12.0, s.width - w - 12)),
          width: w,
          top: under ? t.bottom + high + 16 : null,
          bottom: under ? null : s.height - t.top + high + 16,
          child: Material(
              color: C.deep,
              elevation: 8,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 13, 12, 12),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Semantics(liveRegion: true, child: Text(widget.text, style: strong)),
                    const SizedBox(height: 11),
                    Wrap(spacing: 7, runSpacing: 7, children: [
                      Btn(
                          icon: Icons.menu_book_outlined,
                          label: tr('Revenir au guide', 'Back to the guide'),
                          onTap: () {
                            clearDrop();
                            widget.back();
                          }),
                      Btn(label: tr('J’ai vu', 'Got it'), onTap: clearDrop),
                    ])
                  ])))),
    ]);
  }
}

class _DropPaint extends CustomPainter {
  final Rect target;
  final double x, lift;
  final bool under;
  final Color red, hole;
  const _DropPaint(this.target, this.x, this.under, this.lift, this.red, this.hole);

  @override
  void paint(Canvas c, Size s) {
    c.drawRRect(RRect.fromRectAndRadius(target.inflate(4), const Radius.circular(9)), Paint()..style = PaintingStyle.stroke..strokeWidth = 2.6..color = red);
    c.save();
    c.translate(x, under ? target.bottom + 7 + lift : target.top - 7 - lift);
    if (!under) c.scale(1, -1);
    // La pointe touche l'endroit, le ventre est de l'autre côté.
    final drop = Path()
      ..moveTo(0, 0)
      ..cubicTo(4, 10, 15, 17, 15, 29)
      ..arcToPoint(const Offset(-15, 29), radius: const Radius.circular(15))
      ..cubicTo(-15, 17, -4, 10, 0, 0)
      ..close();
    c.drawPath(drop.shift(const Offset(2, 2)), Paint()..color = C.shade(.35));
    c.drawPath(drop, Paint()..color = red);
    c.drawCircle(const Offset(0, 29), 5, Paint()..color = hole);
    c.restore();
  }

  @override
  bool shouldRepaint(_DropPaint o) => o.target != target || o.lift != lift || o.x != x || o.under != under || o.red != red;
}
