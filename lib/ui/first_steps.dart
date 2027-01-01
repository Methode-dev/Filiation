/// Les premiers gestes, montrés une fois quand un débutant ouvre son premier
/// arbre, puis à la demande depuis le menu.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';
import '../update.dart';
import 'state.dart';
import 'theme.dart';

const _key = 'premiers-pas';

/// Vrai tant que les premiers gestes restent à montrer. Une personne qui se
/// servait déjà de Filiation ([seen], la dernière version lancée) n'en a pas besoin.
bool mustGreet(Prefs prefs, String? seen, {required bool known}) {
  if (prefs.data[_key] == true) return false;
  final beginner = seen == null ? !known : !newer(appVersion, seen);
  if (!beginner) prefs.set(_key, true);
  return beginner;
}

Uri guidePage({bool first = false}) => Uri.https('github.com',
    '/Methode-dev/Filiation/blob/main/docs/guide/${first ? tr('fr/premiers-pas.md', 'en/first-steps.md') : tr('fr/README.md', 'en/README.md')}');

Future<void> showFirstSteps(BuildContext context, AppState st) {
  st.greet = false;
  st.prefs.set(_key, true);
  final undo = Platform.isMacOS ? '⌘Z' : 'Ctrl Z';
  final steps = [
    (Icons.touch_app_outlined, tr('Cliquez sur une personne', 'Click a person'), tr('Sa fiche s’ouvre à gauche, avec sa famille, ses dates et ses sources.', 'Their card opens on the left, with their family, dates and sources.')),
    (Icons.person_add_alt, tr('Ajoutez un parent', 'Add a parent'), tr('Sur la fiche, le bouton « Ajouter » crée un père, une mère, un conjoint ou un enfant.', 'On the card, the “Add” button creates a father, mother, partner or child.')),
    (Icons.filter_center_focus, tr('Double-cliquez pour changer de centre', 'Double-click to change the centre'), tr('L’arbre se redessine autour de cette personne.', 'The tree is redrawn around that person.')),
    (Icons.menu, tr('Ouvrez le menu pour le reste', 'Open the menu for the rest'), tr('Saisir un acte, imprimer, revenir à une sauvegarde. Il est en haut du panneau de gauche.', 'Enter a record, print, go back to a backup. It is at the top of the left panel.')),
    // À l'accueil, aucun arbre n'est ouvert : c'est du vôtre qu'il s'agit.
    st.isOpen && st.path == null
        ? (Icons.science_outlined, tr('Essayez sans crainte', 'Try things freely'), tr('Cette famille est inventée. $undo annule chaque modification.', 'This family is invented. $undo undoes each change.'))
        : (Icons.save_outlined, tr('Rien à enregistrer', 'Nothing to save'), tr('Chaque modification s’écrit dans votre fichier. $undo l’annule.', 'Each change is written to your file. $undo undoes it.')),
  ];
  return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
              title: Text(tr('Premiers pas', 'First steps')),
              content: SizedBox(
                  width: 520,
                  child: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final (icon, title, text) in steps)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Icon(icon, color: C.redSoft, size: 24),
                            const SizedBox(width: 16),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: strong), const SizedBox(height: 2), Text(text)])),
                          ])),
                    Text(tr('Vous retrouverez ces conseils à l’accueil, et dans le menu sous « Aide ».', 'You will find these tips again on the start screen, and in the menu under “Help”.'), style: small),
                  ]))),
              actions: [
                TextButton(onPressed: () => unawaited(launchUrl(guidePage(first: true))), child: Text(tr('Guide illustré', 'Illustrated guide'))),
                FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(st.isOpen ? tr('Commencer', 'Get started') : tr('Fermer', 'Close'))),
              ]));
}
