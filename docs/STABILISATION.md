# Vers la 1.0.0 : état des lieux

Comparaison du plan de stabilisation avec le dépôt, à partir de la 0.11.0, le 1er janvier 2027. « Essayé » signifie qu'un essai a montré le défaut ; « lu » qu'il se voit dans le code et reste à reproduire.

## Défauts connus

| N° | Gravité | Défaut | Constat | Lot |
| --- | --- | --- | --- | --- |
| 1 | Bloquant | Une personne sans aucune date, ni chez elle ni chez ses proches, est tenue pour décédée. Son nom reste dans un export qui masque les vivants. | Essayé | B |
| 2 | Bloquant | Deux fiches du même numéro dans un fichier : la première n'apparaît pas, et disparaît du fichier si l'arbre est partagé. | Essayé | A2 |
| 3 | Bloquant | Fichiers ANSEL : les lettres et accents hors de la liste connue sont effacés (« ő » devient « o »), puis perdus à l'enregistrement. | Essayé | A2 |
| 4 | Bloquant | Fichiers Macintosh et MS-DOS (`MACINTOSH`, `IBMPC`) : les accents sont mal lus, puis enregistrés faux. | Essayé | A2 |
| 5 | Bloquant | L'export GEDCOM accepte le fichier de l'arbre ouvert comme destination : une branche peut remplacer l'arbre entier. | Lu | A3 |
| 6 | Bloquant | Partage entre la 0.10 et la 0.11 : deux corrections de la même preuve donnent deux arbres différents, et la 0.10 ne signale aucun conflit. | Essayé | A4 |
| 7 | Majeur | Les coordonnées de l'auteur du fichier (`SUBM`) restent dans un export qui masque les vivants. | Essayé | B |
| 8 | Majeur | Un fichier en lecture seule est remplacé sans avertir, et un lien symbolique devient un fichier ordinaire. | Essayé | A3 |
| 9 | Majeur | Les exports et l'import d'un autre logiciel écrivent directement sur la destination : une coupure laisse un fichier tronqué. | Lu | A3 |
| 10 | Mineur | Une tabulation à la place de l'espace après une balise empêche de lire la valeur. Le texte est conservé. | Essayé | A2 |

Chaque correction arrivera avec un test qui échoue sans elle.

## Lot A : ne jamais perdre de données

| Point | Ce qui existe | Ce qui manque |
| --- | --- | --- |
| A1 Format | Fait sur la branche `stabilisation-a` : numéro dans l'en-tête, [liste des balises](FORMAT.md), lecture seule d'un format plus récent, balises inconnues conservées. | Rien. |
| A2 Aller-retour | Aller-retour de l'arbre d'exemple en 5.5.1 et 7, textes longs, preuves, registres, liens, lignées, journal, témoins. | Une comparaison pour chaque type de donnée à partir d'un vrai fichier, les défauts 2, 3, 4 et 10, la relecture par Gramps, Heredis et Geneanet. |
| A3 Pannes | Écriture à côté puis remplacement, copie avant la première modification, refus d'écraser un fichier changé ailleurs, nouvel essai après un échec, 100 annulations. | Arrêt forcé pendant l'enregistrement, disque plein, fichier verrouillé sous Windows, défauts 5, 8 et 9, annulation de chaque type de modification. |
| A4 Partage | Conflits signalés, suppressions retenues, journal coupé, ordinateurs clonés, trois appareils au hasard. | Versions mélangées (défaut 6), horloges décalées, doublons créés par OneDrive, dossier incomplet pour chaque fichier. |
| A5 Mise à jour | Remplacement de l'application, avec retour à l'ancienne si une étape échoue. | 0.10 et 0.11 vers 1.0.0 sur les trois systèmes, coupure pendant la mise à jour. |

## Lot B : protéger les vivants

Les rapports, le GEDCOM, l'impression, la vidéo et les outils de l'assistant ont chacun des tests. Il manque l'arbre piégé cherché dans toutes les sorties, les déductions par un mariage ou un enfant, les métadonnées des images et les messages d'erreur de l'assistant. Les défauts 1 et 7 sont de ce lot.

Connexions trouvées dans le code : la recherche et le téléchargement des mises à jour sur GitHub, un serveur pour les assistants qui n'écoute que cet ordinateur, et l'ouverture de pages dans le navigateur à la demande. Il reste à les décrire à l'utilisateur et à essayer l'application hors ligne.

## Lot C : des résultats justes

La carte dans le temps, les croisements, les preuves, les registres, le contexte historique et les liens de parenté ont des cas écrits. Aucun arbre tiré au hasard ne vérifie encore les règles générales, comme « personne n'apparaît après son décès ». Les boucles de parenté et les ancêtres atteints par deux chemins sont à compléter dans l'impact d'un lien.

## Lot D : solidité et confort

| Point | Ce qui existe | Ce qui manque |
| --- | --- | --- |
| Vitesse | Recherche mesurée sur 50 000 personnes, liens à consolider sur 1 000. | Ouverture, carte et « À consolider » sur 1 000, 10 000 et 50 000. |
| Systèmes | Compilation des trois versions, essai vidéo sous Windows. | Installation et désinstallation sur un ordinateur neuf. Les applications Windows et macOS ne sont pas signées. |
| Accessibilité | Contraste vérifié pour chaque thème. | Parcours au clavier, lecteur d'écran, texte à 200 %. Le réglage « réduire les animations » n'est pas suivi. |
| Parcours | Les huit sont couverts par morceaux. | Huit tests qui vont du début à la fin. |

## Lot E : documentation

Le README présente l'application en anglais et en français, et un guide décrit la compilation. Le format est décrit. Les pages « Premiers pas », « Venir d'un autre logiciel », « Vie privée », « En cas de problème » et les guides par fonction restent à écrire.

## Ce qui dépend de personnes ou de matériel

- Trois à cinq testeurs avec leur propre arbre, et une personne qui découvre Filiation pour « Premiers pas ».
- Un ordinateur sans outils de développement pour chaque système.
- Gramps, Heredis et un compte Geneanet pour relire les exports.
- Un certificat Apple et un certificat Windows pour supprimer les alertes de sécurité, tous deux payants.

## Idées pour la 1.1

- Saisie au clavier, d'une fiche à l'autre sans la souris.
