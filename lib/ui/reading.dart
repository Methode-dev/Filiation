/// La taille du texte, et celle des noms dans les dessins.
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n.dart';
import '../gedcom/node.dart';
import '../model/tree.dart';
import 'scenes/scene.dart';
import 'scenes/tree_scene.dart' show paintCard;
import 'guide.dart';
import 'state.dart';
import 'theme.dart';

/// Les crans proposés. Au-delà de 200 %, les fenêtres ne sont plus garanties.
const textSteps = [.9, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0];

/// Le réglage de l'ordinateur multiplié par celui de Filiation, sans dépasser
/// 200 % sauf si l'ordinateur le demande déjà.
TextScaler ownScaler(TextScaler system, double own) {
  final s = system.scale(14) / 14;
  return own == 1 ? system : TextScaler.linear(min(s * own, max(s, 2.0)));
}

/// Ctrl + et Ctrl −, où que soit le curseur. Vrai si la touche a servi.
bool resizeText(AppState st, KeyEvent e) {
  if (e is KeyUpEvent) return false;
  final h = HardwareKeyboard.instance, k = e.logicalKey;
  if (!(Platform.isMacOS ? h.isMetaPressed : h.isControlPressed) || h.isAltPressed) return false;
  if (k == LogicalKeyboardKey.add || k == LogicalKeyboardKey.numpadAdd || k == LogicalKeyboardKey.equal) {
    st.setTextSize(textSteps.firstWhere((s) => s > st.textSize + .001, orElse: () => textSteps.last));
  } else if (k == LogicalKeyboardKey.minus || k == LogicalKeyboardKey.numpadSubtract) {
    st.setTextSize(textSteps.lastWhere((s) => s < st.textSize - .001, orElse: () => textSteps.first));
  } else if (k == LogicalKeyboardKey.digit0 || k == LogicalKeyboardKey.numpad0 || e.physicalKey == PhysicalKeyboardKey.digit0) {
    st.setTextSize(1);
  } else {
    return false;
  }
  return true;
}

Future<void> showTextSize(BuildContext context, AppState st) => showDialog<void>(context: context, builder: (_) => HelpTopic('confort', child: ListenableBuilder(listenable: st, builder: (ctx, _) => _TextSize(st))));

class _TextSize extends StatelessWidget {
  final AppState st;
  const _TextSize(this.st);

  Widget _steps(double? on, void Function(double) pick) => Wrap(spacing: 7, runSpacing: 7, children: [
        for (final s in textSteps) Semantics(selected: on == s, child: Btn(label: '${(s * 100).round()} %', on: on == s, onTap: () => pick(s))),
      ]);

  @override
  Widget build(BuildContext context) {
    final cmd = Platform.isMacOS ? '⌘' : 'Ctrl', system = MediaQuery.textScalerOf(context).scale(14) / 14 / st.textSize;
    return AlertDialog(
        title: Text(tr('Taille du texte', 'Text size')),
        content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Dans Filiation', 'In Filiation'), style: strong),
              const SizedBox(height: 8),
              _steps(st.textSize, st.setTextSize),
              const SizedBox(height: 8),
              Text(tr('Au clavier : $cmd + agrandit, $cmd − réduit, $cmd 0 revient à 100 %.', 'From the keyboard: $cmd + enlarges, $cmd − reduces, $cmd 0 goes back to 100%.'), style: small),
              if (st.textSize > 1 && system > 1.05)
                Text(tr('S’ajoute au réglage de l’ordinateur, jusqu’à 200 % en tout.', 'Added to the computer’s own setting, up to 200% in all.'), style: small),
              const SizedBox(height: 22),
              Text(tr('Noms dans les dessins', 'Names in drawings'), style: strong),
              const SizedBox(height: 8),
              Semantics(selected: st.ownNameSize == null, child: Btn(label: tr('Comme le texte', 'Same as the text'), on: st.ownNameSize == null, onTap: () => st.setNameSize(null))),
              const SizedBox(height: 7),
              _steps(st.ownNameSize, st.setNameSize),
              const SizedBox(height: 14),
              Semantics(
                  label: tr('Aperçu : ${_model(st).name}', 'Preview: ${_model(st).name}'),
                  child: ClipRRect(borderRadius: BorderRadius.circular(6), child: SizedBox(width: double.infinity, height: 92, child: CustomPaint(painter: _Sample(st))))),
              const SizedBox(height: 8),
              Text(tr('Avec de grands noms, le dessin en montre moins à la fois. Zoomez pour voir les autres.', 'With larger names, the drawing shows fewer at a time. Zoom in to see the others.'), style: small),
            ]))),
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close')))]);
  }
}

/// La personne centrale, ou une personne inventée à l'accueil.
Person _model(AppState st) => st.isOpen ? st.root : _someone;
final _someone = FamilyTree(parseGedcom('0 HEAD\n0 @I1@ INDI\n1 NAME Jeanne /Martin/\n1 SEX F\n1 BIRT\n2 DATE 1874\n1 DEAT\n2 DATE 1942\n0 TRLR')).persons['I1']!;

class _Sample extends CustomPainter {
  final AppState st;
  _Sample(this.st);
  @override
  void paint(Canvas c, Size s) {
    paintCloth(c, s);
    final k = drawingScale, p = _model(st);
    paintCard(c, Rect.fromLTWH(20, (s.height - 36 * k) / 2, min(196 * k, s.width - 40), 36 * k), p, C.lines.first);
  }

  @override
  bool shouldRepaint(_) => true;
}
