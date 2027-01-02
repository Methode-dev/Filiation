/// Les nouveautés montrées une fois après une mise à jour. Trois à six lignes
/// par version ; le détail est dans la release GitHub.
library;

import 'i18n.dart';
import 'update.dart';

const news = <(String, List<(String, String)>)>[
  ('1.3.2', [
    ('« Proches » est maintenant dans la liste du bouton « Arbre », avec les autres dessins.', '“Close family” is now in the list of the “Tree” button, with the other drawings.'),
    ('Dans la disposition « Classique », « Fiche » ouvre la fiche entière par-dessus le dessin. Un clic sur un proche passe à la sienne, et Échap la referme.', 'In the “Classic” layout, “Record” opens the full record on top of the drawing. Clicking a relative goes to theirs, and Escape closes it.'),
  ]),
  ('1.3.1', [
    ('Dans la disposition « Onglets », chaque onglet a sa propre personne centrale. « Ouvrir son arbre », sur une fiche, met deux roues ou deux arbres côte à côte dans la rangée.', 'In the “Tabs” layout, each tab has its own central person. “Open their tree”, on a record, puts two wheels or two trees side by side in the row.'),
    ('« Proches » et « Fiche », en haut, montrent la famille proche et la fiche entière dans toutes les dispositions. Au clavier, P et F les ouvrent.', '“Close family” and “Record”, at the top, show the close family and the full record in every layout. On the keyboard, P and F open them.'),
    ('Un filtre sur une lignée suit cette lignée quand la personne centrale change.', 'A filter on a line follows that line when the central person changes.'),
  ]),
  ('1.3.0', [
    ('La fenêtre peut se ranger autrement : avec des onglets, pour garder ouvertes plusieurs personnes et plusieurs vues, ou en trois volets, avec la famille au centre.', 'The window can be arranged differently: with tabs, to keep several people and views open, or in three panes, with the family in the centre.'),
    ('« Personnalisation », dans le menu, réunit la disposition, le thème et la taille du texte.', '“Personalisation”, in the menu, brings together the layout, the theme and the text size.'),
    ('Sur un Mac, les images que Filiation copie ne remplissent plus les « Récents » du Finder.', 'On a Mac, the pictures Filiation copies no longer fill up “Recents” in the Finder.'),
    ('Le clavier répond aussitôt après une recherche, et Échap ferme un acte dès son ouverture.', 'The keyboard responds right after a search, and Escape closes a record as soon as it opens.'),
  ]),
  ('1.2.0', [
    ('F1 ouvre le guide à la page de l’endroit où vous êtes. Il se consulte sans connexion, et une goutte rouge montre à l’écran le bouton dont il parle.', 'F1 opens the guide at the page for where you are. It works offline, and a red drop shows on screen the button it talks about.'),
    ('« Taille du texte », dans le menu, va jusqu’à 200 %. Les noms des dessins peuvent avoir leur propre taille.', '“Text size”, in the menu, goes up to 200%. Names in drawings can have their own size.'),
    ('La touche A saisit une famille de fiche en fiche, sans la souris. Ctrl + Entrée, ou Cmd + Entrée sur un Mac, enregistre tout formulaire.', 'The A key enters a family from record to record, without the mouse. Ctrl + Enter, or Cmd + Enter on a Mac, saves any form.'),
  ]),
  ('1.1.0', [
    ('Un bloc-notes s’ouvre d’un clic en bas à droite, dans chaque vue. Chaque arbre a le sien, et il n’est jamais exporté.', 'A notepad opens with one click at the bottom right of every view. Each tree has its own, and it is never exported.'),
    ('« Comparer avec… », sur une fiche, montre les deux lignes depuis l’ancêtre commun, les années où deux personnes ont pu se connaître et ce qu’elles partagent.', '“Compare with…”, on a card, shows both lines from the common ancestor, the years when two people may have known each other and what they share.'),
    ('Devant un doublon, Filiation dit ce qui interdit que ce soit la même personne et ce qui peut concorder.', 'For a possible duplicate, Filiation says what rules out a single person and what may agree.'),
  ]),
  ('1.0.0', [
    ('« Premiers pas » montre les gestes de base. La fenêtre se retrouve à l’accueil et dans le menu, sous « Aide ».', '“First steps” shows the basics. The window is on the start screen and in the menu, under “Help”.'),
    ('Un guide illustré explique chaque fonction. Il est en ligne, et l’accueil y mène.', 'An illustrated guide explains each function. It is online, and the start screen leads to it.'),
    ('Dans le doute, une personne sans date est tenue pour en vie et masquée dans les exports qui le demandent.', 'When in doubt, a person without dates counts as living and is hidden in exports that ask for it.'),
    ('Les anciens fichiers, comme ceux codés en ANSEL, gardent tous leurs accents.', 'Older files, such as those encoded in ANSEL, keep all their accents.'),
    ('Le menu tient sur deux colonnes. Filiation s’utilise au clavier et avec un texte agrandi.', 'The menu fits in two columns. Filiation works from the keyboard and with enlarged text.'),
  ]),
  ('0.11.0', [
    ('La fiche dit si un acte prouve chaque lien de parenté. C’est vous qui en décidez.', 'A card tells whether a record proves each parent link. You are the one who decides.'),
    ('« À consolider », dans le Journal, classe les actes à trouver selon le nombre d’ancêtres qui en dépendent.', '“To strengthen”, in the Journal, ranks the records to find by how many ancestors depend on them.'),
    ('« Registres » indique qui chercher dans un registre et retient les images déjà lues.', '“Registers” tells whom to look for in a register and remembers the images already read.'),
    ('Le chemin de preuve entre deux personnes s’enregistre en PDF, avec les actes.', 'The proof chain between two people can be saved as a PDF, with the records.'),
    ('Un assistant IA peut proposer des preuves et des lectures de registres, que vous relisez.', 'An AI assistant can propose proofs and register readings, which you review.'),
    ('Les anniversaires du jour sont dans « Chiffres ».', 'Today’s birthdays are under “Figures”.'),
  ]),
  ('0.10.0', [
    ('« Époques », à côté de « Cadre » : qui vivait où, année par année, avec les portraits.', '“Through time”, next to “Frame”: who lived where, year by year, with portraits.'),
    ('La carte s’exporte en vidéo MP4, sans les personnes peut-être en vie.', 'The map can be exported as an MP4 video, without people who may be living.'),
    ('« Croisements » montre où deux branches ont vécu en même temps avant de s’unir.', '“Crossings” shows where two branches lived at the same time before they united.'),
    ('Une lignée peut avoir sa fiche : image, origine, métiers, histoire et sources.', 'A line can have its own sheet: picture, origin, trades, story and sources.'),
    ('L’histoire de chaque année s’affiche avec la carte. La liste se modifie.', 'The history of each year appears with the map. You can edit the list.'),
  ]),
  ('0.9.8', [
    ('La fiche d’une personne est plus lisible : la famille en haut, les faits sur deux lignes. Un clic sur un fait ouvre sa source et permet de le modifier.', 'A person’s card is easier to read: family first, events on two lines. Click an event to open its source and edit it.'),
    ('Le thème peut suivre le mode clair ou sombre de l’ordinateur, avec votre choix pour chacun.', 'The theme can follow your computer’s light or dark mode, with your choice for each.'),
    ('« En vie après » n’oublie plus les personnes dont le décès est incertain ou sans date.', '“Alive after” no longer leaves out people whose death is uncertain or undated.'),
    ('Les filtres acceptent les références, comme ID_LAV_005.', 'Filters accept references, such as ID_LAV_005.'),
  ]),
  ('0.9.7', [
    ('Chaque personne a une référence, comme ID_LAV_005, à retrouver dans la recherche.', 'Each person has a reference, such as ID_LAV_005, that you can search.'),
    ('Les propositions aussi : P_N_004 pour une naissance, P_M_002 pour un mariage.', 'So do proposals: P_N_004 for a birth, P_M_002 for a marriage.'),
    ('Après une réponse, la relecture passe à la proposition suivante sans remonter au début.', 'After each answer, the review moves to the next proposal instead of going back to the top.'),
  ]),
  ('0.9.6', [
    ('L’assistant IA peut proposer de corriger, de réunir des doublons ou de retirer. Vous relisez toujours avant.', 'The AI assistant can propose to correct, merge duplicates or remove. You always review first.'),
    ('Il peut joindre un scan de cet ordinateur à un acte déjà enregistré.', 'It can attach a scan from this computer to a record already saved.'),
    ('Réinstallez une fois l’extension pour Claude, dans « Assistants IA » : elle suivra ensuite les nouveautés.', 'Reinstall the Claude extension once, under “AI assistants”: it will then follow new features.'),
  ]),
  ('0.9.5', [
    ('Un arbre Heredis s’ouvre directement, sans export : « Venir d’un autre logiciel ».', 'A Heredis tree opens directly, without exporting: “Come from another program”.'),
    ('Avant d’enregistrer, un bilan compte ce qui est repris et signale ce qui ne l’est pas.', 'Before saving, a summary counts what was read and lists what was not.'),
    ('Une nouvelle version s’annonce par un message au centre de la fenêtre.', 'A new version is announced by a message in the middle of the window.'),
  ]),
  ('0.9.2', [
    ('Filiation a un nouveau logo : cinq branches de couleur réunies en un tronc.', 'Filiation has a new logo: five coloured branches joining into one trunk.'),
    ('Un nouvel utilisateur choisit son thème au premier lancement ; le vôtre ne change pas.', 'New users pick their theme at first launch; yours stays the same.'),
  ]),
  ('0.9.1', [
    ('Les modifications d’un autre ordinateur arrivent même si le service de stockage les livre en retard.', 'Changes from another computer now arrive even when the storage service delivers them late.'),
    ('« Plusieurs appareils » montre ce qui est envoyé et reçu, avec un bouton « Vérifier maintenant ».', '“Several devices” shows what was sent and received, with a “Check now” button.'),
    ('Un acte lu par un assistant IA s’affiche avec son image pendant la relecture.', 'A record read by an AI assistant is shown with its picture while you review it.'),
  ]),
  ('0.9.0', [
    ('« Saisir un acte » enregistre un mariage ou une naissance en une fois, l’image à côté.', '“Enter a record” saves a whole marriage or birth at once, with its picture alongside.'),
    ('Un assistant IA peut lire l’image d’un acte et préremplir la fenêtre, que vous relisez.', 'An AI assistant can read the picture of a record and fill in the form for you to check.'),
    ('« Plusieurs appareils » partage un arbre entre vos ordinateurs, par OneDrive, iCloud ou un autre service.', '“Several devices” shares a tree between your computers, through OneDrive, iCloud or another service.'),
    ('Deux ordinateurs peuvent modifier l’arbre en même temps ; en cas de désaccord, vous choisissez.', 'Two computers can edit the tree at the same time; if they disagree, you choose.'),
  ]),
  ('0.8.3', [
    ('Un assistant IA peut proposer de nouvelles personnes et leurs liens de famille.', 'An AI assistant can propose new people and their family links.'),
    ('Une famille proposée s’accepte fiche par fiche ou ensemble, et s’annule avec Ctrl+Z.', 'A proposed family can be accepted one by one or together, and undone with Ctrl+Z.'),
    ('Une personne qui ressemble à une fiche existante est signalée avant d’être ajoutée.', 'A person who looks like an existing record is flagged before being added.'),
  ]),
  ('0.8.2', [
    ('Sous Windows, les mises à jour s’installent enfin en deux clics.', 'On Windows, updates now install in two clicks.'),
    ('Si une mise à jour échoue, le bandeau en donne la raison.', 'If an update fails, the banner says why.'),
  ]),
  ('0.8.1', [
    ('La carte suit de nouveau la souris sans à-coups, en déplacement comme en zoom.', 'The map follows the mouse smoothly again, when moving and zooming.'),
  ]),
  ('0.8.0', [
    ('La barre du haut est allégée : les sept dessins sont réunis sous « Arbre ».', 'The top bar is lighter: the seven drawings are now under “Tree”.'),
    ('Dans la Liste, cochez des personnes pour les compléter ou les exporter ensemble.', 'In the List, tick people to complete or export them together.'),
    ('« Corriger lieux, professions et noms » rectifie une écriture partout à la fois.', '“Correct places, jobs and surnames” fixes a spelling everywhere at once.'),
    ('Les filtres acceptent « ou » et « sauf », et s’enregistrent sous un nom.', 'Filters accept “or” and “except”, and can be saved under a name.'),
    ('Deux personnes se comparent côte à côte, depuis le menu d’une fiche ou la Liste.', 'Two people can be compared side by side, from a record’s menu or the List.'),
    ('L’horloge de la recherche garde vos favoris, et le menu permet de revenir à une sauvegarde.', 'The clock in the search field keeps your favourites, and the menu lets you go back to a backup.'),
  ]),
  ('0.7.0', [
    ('La vue « Journal » garde vos recherches, y compris celles qui n’ont rien donné.', 'The “Journal” view keeps your searches, including those that found nothing.'),
    ('Une recherche aboutie devient en un clic la source d’une date.', 'A successful search becomes the source of a date in one click.'),
    ('Un assistant IA comme Claude peut lire l’arbre ouvert, si vous l’autorisez dans le menu.', 'An AI assistant such as Claude can read the open tree, if you allow it in the menu.'),
    ('Ses propositions attendent votre accord avant d’entrer dans l’arbre.', 'Its proposals wait for your approval before entering the tree.'),
  ]),
  ('0.6.0', [
    ('Les actes nomment leurs témoins, parrains et marraines.', 'Records can name their witnesses and godparents.'),
    ('Chaque source citée peut porter l’image de l’acte, son texte et sa fiabilité.', 'Each cited source can carry the image of the record, its text and its reliability.'),
    ('Un enfant peut avoir des parents de naissance et des parents adoptifs, et vous choisissez la lignée suivie.', 'A child can have birth parents and adoptive parents, and you choose which line to follow.'),
    ('Les mises à jour ne dépendent plus du nom du dépôt GitHub.', 'Updates no longer depend on the name of the GitHub repository.'),
  ]),
  ('0.5.1', [
    ('Le menu est rangé par groupes, avec les raccourcis clavier.', 'The menu is sorted into groups, with keyboard shortcuts.'),
    ('À l’accueil, une croix retire un arbre de la liste « Ouverts récemment ».', 'On the start screen, a cross removes a tree from “Recently opened”.'),
    ('« Nouvel arbre » quitte le menu : utilisez « Commencer un arbre » à l’accueil.', '“New tree” has left the menu: use “Start a tree” on the start screen.'),
  ]),
  ('0.5.0', [
    ('Six thèmes, clairs et sombres, dont un à contraste élevé. Vous pouvez aussi créer le vôtre.', 'Six themes, light and dark, including high contrast. You can also make your own.'),
    ('Les mises à jour s’installent en deux clics et rouvrent votre arbre.', 'Updates install in two clicks and reopen your tree.'),
    ('Sur la carte, les boutons suivent le filtre : leur taille compte les seules personnes retenues.', 'On the map, buttons follow the filter: their size counts only the matching people.'),
    ('Dans la vue Cadre, un bouton exporte l’image encadrée.', 'In the Frame view, a button exports the framed picture.'),
    ('« Emplacement des médias » retrouve vos fichiers après un changement de disque ou d’ordinateur.', '“Media location” finds your files again after a change of disk or computer.'),
    ('Les documents, comme les PDF, peuvent être retirés d’une fiche.', 'Documents such as PDFs can be removed from a person.'),
  ]),
  ('0.4.2', [
    ('Les statistiques se filtrent, y compris par lignée.', 'Figures can be filtered, including by line.'),
    ('Les liens de recherche ont leur rubrique sur la fiche, « Chercher en ligne ».', 'Search links have their own section on the card, “Search online”.'),
  ]),
  ('0.4.0', [
    ('Les étapes de vie se choisissent par thème ou par recherche.', 'Life events are picked by topic or by search.'),
    ('Les anomalies se traitent par lot, avec « Décédé sans date ».', 'Anomalies can be handled in batches, with “Deceased, undated”.'),
  ]),
];

/// Versions sorties depuis [seen], la dernière lancée ici. Rien pour une
/// première installation ; [known] dit que l'application a déjà servi.
List<(String, List<(String, String)>)> newsSince(String? seen, {required bool known}) =>
    !known ? const [] : [for (final n in news) if (newer(n.$1, seen ?? '0.4.2') && !newer(n.$1, appVersion)) n];

String newsLine((String, String) l) => tr(l.$1, l.$2);
