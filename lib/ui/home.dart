import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../i18n.dart';
import 'scenes/scene.dart';
import 'settings.dart';
import 'state.dart';
import 'theme.dart';
import 'update_bar.dart';
import 'workspace.dart';

class Home extends StatelessWidget {
  final AppState st;
  const Home(this.st, {super.key});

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
                            Btn(label: tr('Voir un exemple', 'See an example'), onTap: st.openExample),
                          ]),
                          if (recents.isNotEmpty) ...[
                            Section(tr('Reprendre', 'Continue')),
                            for (final r in recents)
                              RowTap(
                                  onTap: () => openTree(context, st, r),
                                  child: Row(children: [
                                    Text(p.basenameWithoutExtension(r), style: strong),
                                    const SizedBox(width: 12),
                                    Expanded(child: Text(p.dirname(r), style: small, maxLines: 1, overflow: TextOverflow.ellipsis)),
                                  ])),
                          ],
                          const SizedBox(height: 34),
                          Text(tr('Vos données restent sur cet ordinateur, dans un fichier GEDCOM que tout logiciel de généalogie sait lire.', 'Your data stays on this computer, in a GEDCOM file any genealogy program can read.'), style: small),
                          const SizedBox(height: 10),
                          Wrap(spacing: 8, children: [
                            Btn(label: isFrench ? 'English' : 'Français', onTap: () => st.setLanguage(!isFrench)),
                            Btn(label: tr('Thème', 'Theme'), onTap: () => showThemes(context, st)),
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
