import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../i18n.dart';
import 'guide.dart';
import 'import_view.dart';
import 'scenes/scene.dart';
import 'reading.dart';
import 'settings.dart';
import 'share_view.dart';
import 'state.dart';
import 'first_steps.dart';
import 'theme.dart';
import 'update_bar.dart';
import 'workspace.dart';

class Home extends StatelessWidget {
  final AppState st;
  const Home(this.st, {super.key});

  void _forget(BuildContext context, String file) {
    final before = st.prefs.recents;
    st.setRecents([for (final r in before) if (r != file) r]);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
          content: Text(tr('« ${p.basenameWithoutExtension(file)} » n’est plus dans la liste. Le fichier reste sur le disque.', '“${p.basenameWithoutExtension(file)}” is no longer in the list. The file stays on disk.')),
          action: SnackBarAction(label: tr('Annuler', 'Undo'), onPressed: () => st.setRecents(before))));
  }

  @override
  Widget build(BuildContext context) {
    final recents = st.prefs.recents;
    return Scaffold(
        body: CustomPaint(
            painter: const _Weave(),
            child: Center(
                child: SingleChildScrollView(
                    padding: const EdgeInsets.all(40),
                    child: SizedBox(
                        width: 580,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('Filiation', style: TextStyle(fontSize: 64, fontWeight: FontWeight.w800, height: 1, letterSpacing: -2)),
                          const SizedBox(height: 12),
                          Text(tr('Suivez le fil de votre famille, de vous jusqu’au plus lointain ancêtre connu.', 'Follow the thread of your family, from you to the earliest known ancestor.'),
                              style: const TextStyle(fontSize: 18, height: 1.4)),
                          const SizedBox(height: 28),
                          Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            FilledButton(onPressed: () => openTree(context, st), child: Text(tr('Ouvrir un fichier GEDCOM', 'Open a GEDCOM file'))),
                            Btn(label: tr('Commencer un arbre', 'Start a tree'), onTap: () => newTree(context, st)),
                            Btn(label: tr('Venir d’un autre logiciel', 'Come from another program'), onTap: () => showImport(context, st)),
                            Btn(label: tr('Rejoindre un arbre partagé', 'Join a shared tree'), onTap: () => showShare(context, st)),
                            Btn(label: tr('Voir un exemple', 'See an example'), onTap: st.openExample),
                          ]),
                          if (recents.isEmpty) ...[
                            const SizedBox(height: 22),
                            Text(tr('Vous découvrez Filiation ? « Voir un exemple » ouvre une famille inventée, à explorer sans risque. « Commencer un arbre » part de vous, ou de la personne dont vous cherchez les ancêtres.',
                                'New to Filiation? “See an example” opens an invented family you can explore safely. “Start a tree” begins with you, or with the person whose ancestors you are looking for.'), style: const TextStyle(height: 1.45)),
                          ],
                          if (recents.isNotEmpty) ...[
                            Section(tr('Ouverts récemment', 'Recently opened')),
                            for (final r in recents)
                              RowTap(
                                  onTap: () => openTree(context, st, r),
                                  child: Row(children: [
                                    Text(p.basenameWithoutExtension(r), style: strong),
                                    const SizedBox(width: 12),
                                    Expanded(child: Text(p.dirname(r), style: small, maxLines: 1, overflow: TextOverflow.ellipsis)),
                                    const SizedBox(width: 8),
                                    Btn(icon: Icons.close, tip: tr('Retirer de la liste, sans supprimer le fichier', 'Remove from the list, without deleting the file'), onTap: () => _forget(context, r)),
                                  ])),
                          ],
                          const SizedBox(height: 34),
                          Text(tr('Vos données restent sur cet ordinateur, dans un fichier GEDCOM que tout logiciel de généalogie sait lire.', 'Your data stays on this computer, in a GEDCOM file any genealogy program can read.'), style: small),
                          const SizedBox(height: 10),
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            Btn(label: isFrench ? 'English' : 'Français', onTap: () => st.setLanguage(!isFrench)),
                            Btn(label: tr('Premiers pas', 'First steps'), onTap: () => showFirstSteps(context, st)),
                            Btn(label: tr('Guide illustré', 'Illustrated guide'), onTap: () => showGuide(context, st)),
                            Btn(label: tr('Thème', 'Theme'), onTap: () => showThemes(context, st)),
                            Btn(label: tr('Taille du texte', 'Text size'), onTap: () => showTextSize(context, st)),
                            Btn(label: tr('Mises à jour', 'Updates'), onTap: () => showUpdates(context, st)),
                          ]),
                        ]))))));
  }
}

/// Six brins qui se rejoignent en un seul.
class _Weave extends CustomPainter {
  const _Weave();
  @override
  void paint(Canvas c, Size s) {
    paintCloth(c, s);
    final knot = Offset(s.width * .93, s.height * .5);
    for (var i = 0; i < 6; i++) {
      final y = s.height * (.06 + i * .176);
      final from = Offset(s.width * .76 + (i % 3) * 26, y);
      drawWool(
          c,
          Path()
            ..moveTo(from.dx, from.dy)
            ..cubicTo(from.dx + s.width * .12, y, knot.dx - s.width * .1, knot.dy + (i - 2.5) * 5, knot.dx, knot.dy + (i - 2.5) * 3),
          C.lines[i],
          7);
    }
    drawWool(c, Path()..moveTo(knot.dx, knot.dy)..lineTo(s.width + 20, knot.dy), C.trunk, 16);
  }

  @override
  bool shouldRepaint(_) => true;
}
