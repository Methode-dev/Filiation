# Vers la 1.0.0 : état des lieux

Comparaison du plan de stabilisation avec le dépôt, à partir de la 0.11.0, le 1er janvier 2027. « Essayé » signifie qu'un essai a montré le défaut ; « lu » qu'il se voit dans le code et reste à reproduire.

## Défauts connus

| N° | Gravité | Défaut | Lot | État |
| --- | --- | --- | --- | --- |
| 1 | Bloquant | Une personne sans aucune date, ni chez elle ni chez ses proches, est tenue pour décédée. Son nom reste dans un export qui masque les vivants. | B | Corrigé : dans le doute, la personne est tenue pour en vie. |
| 2 | Bloquant | Deux fiches du même numéro dans un fichier : la première n'apparaissait pas, et disparaissait du fichier si l'arbre était partagé. | A2 | Corrigé : la seconde reçoit un nouveau numéro, et Filiation le dit. |
| 3 | Bloquant | Fichiers ANSEL : des lettres et accents étaient effacés, puis perdus à l'enregistrement. | A2 | Corrigé |
| 4 | Bloquant | Fichiers Macintosh et MS-DOS : accents mal lus, puis enregistrés faux. | A2 | Corrigé |
| 5 | Bloquant | L'export GEDCOM acceptait le fichier de l'arbre ouvert comme destination. | A3 | Corrigé |
| 6 | Bloquant | Partage avec la 0.10 : deux corrections de la même preuve donnaient deux arbres, et la mise à jour de cet appareil aurait imposé sa version aux autres. | A4 | Corrigé pour la mise à jour. Tant qu'un appareil reste en 0.10, il ne signale pas la contradiction ; les autres l'affichent comme ancien. |
| 7 | Majeur | Les coordonnées de l'auteur du fichier (`SUBM`) restent dans un export qui masque les vivants. | B | Corrigé |
| 8 | Majeur | Un fichier en lecture seule était remplacé sans avertir, et un lien symbolique devenait un fichier ordinaire. | A3 | Corrigé |
| 9 | Majeur | Les exports, l'import et les réglages étaient écrits directement : une coupure laissait un fichier tronqué. | A3 | Corrigé, sauf la vidéo. Des réglages abîmés sont mis de côté. |
| 10 | Mineur | Une tabulation après une balise empêchait de lire la valeur. | A2 | Corrigé |
| 11 | Bloquant | Créer un arbre, ou importer celui d'un autre logiciel, par-dessus un arbre existant n'en gardait pas de copie. | A3 | Corrigé |
| 12 | Majeur | Une coupure pendant l'écriture du journal de partage rendait la suite illisible. | A4 | Corrigé |
| 13 | Majeur | Versions candidates : Windows et macOS auraient refusé l'archive « 1.0.0-rc.1 », et une version candidate n'aurait jamais proposé la 1.0.0. | A5 | Corrigé, à vérifier à la première compilation |
| 14 | Majeur | Mise à jour sous Windows : une coupure ou un disque plein pendant la copie pouvait laisser l'application incomplète. | A5 | Corrigé : la copie se fait avant de toucher à l'ancienne version. Le risque se limite à l'instant des renommages. |
| 15 | Bloquant | Un rapport qui masque les vivants donnait la date et le lieu de mariage d'un couple dont l'un est en vie. | B | Corrigé |
| 16 | Bloquant | Le nom complet d'un vivant restait dans les notes, transcriptions, titres de sources et noms de fichiers, y compris pour l'assistant. | B | Corrigé |
| 17 | Majeur | Une personne sans date était jugée sur une année moyenne (28 ans par génération), donc parfois tenue pour décédée à tort. | B | Corrigé : l'année la plus tardive possible compte. |
| 18 | Majeur | Les photos d'un rapport gardaient la position et le propriétaire cachés par l'appareil. | B | Corrigé |
| 19 | Bloquant | Un registre pouvait être dit « absent » à tort : un repère daté au mois ou à l'année dispensait de lire les images d'avant, où l'acte pouvait se trouver. | C | Corrigé |
| 20 | Bloquant | Un repère placé au-delà du nombre d'images annoncé faisait dire « absent » sans aucune lecture. | C | Corrigé : le nombre d'images est alors tenu pour faux, et rien n'est conclu. |
| 21 | Majeur | Quand une erreur du fichier fait de quelqu'un son propre ancêtre, le nombre d'ancêtres dépendant d'un lien était sous-estimé, parfois à zéro. | C | Corrigé |
| 22 | Mineur | Un demi-frère ou une demi-sœur était présenté comme un frère ou une sœur. | C | Corrigé quand les deux parents de chacun sont connus ; sinon Filiation garde « frère » ou « sœur ». |
| 23 | Majeur | Avec un texte à 200 %, les lignes de la liste étaient coupées et la barre des années d'Époques s'écrasait. | D | Corrigé |
| 24 | Mineur | « Réduire les animations » n'était pas suivi. | D | Corrigé sur les trois systèmes ; Windows et Linux restent à essayer. |
| 25 | Mineur | Échap ne fermait ni la saisie d'un acte ni la vidéo. | D | Corrigé, avec une confirmation si une saisie est en cours. |
| 26 | Mineur | Les dessins et un interrupteur n'avaient pas de nom pour un lecteur d'écran. | D | Corrigé |
| 27 | Mineur | Quand deux branches se rejoignent, un ancêtre pouvait être compté dans deux lignées. | D | Corrigé |
| 28 | Mineur | Un rapport bien enregistré était annoncé comme un échec si aucun programme ne pouvait l'ouvrir. | D | Corrigé |
| 29 | Mineur | Le message d'un fichier illisible et les titres des outils de l'assistant restaient en français dans l'application anglaise. Une même chose portait parfois deux noms, comme « métier » et « profession ». | D | Corrigé |
| 30 | Majeur | Une personne qui découvre Filiation ne recevait aucune explication au premier lancement. Signalé à l'essai de la rc.1. | Essais | Corrigé : l'accueil dit par où commencer, et une fenêtre « Premiers pas » s'ouvre une fois avec le premier arbre. Elle reste accessible à l'accueil et dans le menu. |
| 31 | Majeur | Le menu dépassait l'écran en 1080p. Signalé à l'essai de la rc.1. | Essais | Corrigé : il tient sur deux colonnes, sans défiler, même agrandi à 150 %. |
| 32 | Mineur | Sur Mac, une version candidate aurait été refusée par le contrôle de mise à jour. | Essais | Corrigé dans la rc.1 |

Chaque correction a un test. Les défauts 2, 3, 4, 6, 8, 19 à 23 et 27 ont d'abord été reproduits ; les autres ont été vus dans le code.

## Lot A : ne jamais perdre de données

| Point | Ce qui est fait | Ce qui manque |
| --- | --- | --- |
| A1 Format | Numéro dans l'en-tête, [liste des balises](FORMAT.md), lecture seule d'un format plus récent, balises inconnues conservées. | Rien. |
| A2 Aller-retour | Vingt-deux sortes de modification enregistrées, relues, annulées et rétablies. Vieux codages, calendriers, dates illisibles, longues notes, liens cassés, boucles de parenté, médias absents. | Relecture des exports par Gramps, Heredis et Geneanet, avec la liste de ce qu'ils ne reprennent pas. |
| A3 Pannes | Arrêt brutal pendant l'enregistrement, disque plein sur un vrai volume, fichier ou dossier protégé, chaque copie de secours restaurée. | Fichier verrouillé par un autre programme sous Windows, à essayer sur un vrai PC. |
| A4 Partage | Versions mélangées, doublons de OneDrive, dossier incomplet, journal coupé, horloges fausses. | OneDrive essayé par le responsable du projet. Les autres services restent à essayer. |
| A5 Mise à jour | Arbres partagés écrits par les vraies 0.10.0 et 0.11.0, ouverts par la nouvelle version : mêmes personnes, liens, sources et médias, copie avant la première écriture. | Passage de l'application installée, sur les trois systèmes. |

### Numéros de version sous Windows

L'archive Windows porte son numéro dans `version.json`, écrit pendant la compilation, et Filiation refuse une archive dont le numéro n'est pas celui annoncé. La compilation reprend maintenant le numéro entier, suffixe compris. macOS n'accepte que des chiffres : « 1.0.0-rc.1 » y devient « 1.0.0 », ce que Filiation admet. De la 0.10 ou de la 0.11 vers la 1.0.0, rien ne change.

Une version candidate ne se propose pas d'elle-même, puisque GitHub la marque comme provisoire. Les testeurs installent chaque candidate à la main, puis reçoivent la 1.0.0 normalement.

## Lot B : protéger les vivants

La règle, ce que chaque sortie retire et les connexions sont décrits dans [Vie privée](VIE-PRIVEE.md).

`test/privacy_test.dart` contient l'arbre piégé : chaque donnée d'une personne peut-être en vie y porte un mot unique, cherché ensuite partout. Il couvre le GEDCOM entier et par branche, les quinze rapports, leurs formats sauf le PDF, qui est écrit depuis les mêmes pages, le tableur, l'arbre imprimé, le chemin de preuve, les textes de la vidéo et chaque outil de l'assistant avec ses messages d'erreur. Filiation n'écrit pas de journal technique.

Le GEDCOM, les rapports, le chemin de preuve et l'assistant partent maintenant de la même copie masquée. L'arbre imprimé, le tableur et la vidéo n'écrivent ni notes ni sources et gardent leur propre filtre.

Ce qui reste : un prénom seul dans une note n'est pas reconnu, et l'image d'une vue montre les vivants, ce que la fenêtre d'export dit désormais. La vidéo est contrôlée par ses textes et ses personnes, pas image par image.

## Lot C : des résultats justes

`test/results_test.dart` contient des cas dont le résultat a été établi à la main avant de lancer le code : vingt liens de parenté, les limites des dix ans sur la carte, l'année où treize villes changent de pays, l'impact d'un lien dans un implexe ou une boucle, les lectures de registre et des dates républicaines connues. Ils complètent les cas déjà écrits pour les croisements, les preuves, l'adoption et l'import du contexte.

Des arbres tirés au hasard vérifient ensuite les règles générales. Sur 300 arbres, dont un tiers avec des boucles, l'impact est comparé à un calcul naïf, et les chemins et la parenté sont contrôlés. Sur 200 autres, personne n'apparaît avant sa naissance ni après son décès quand ces dates sont précises, rien n'est prouvé sans acte sourcé de l'année, et aucun croisement ne suit l'union. Enfin, 400 registres cachent un acte réel dans la seule image non lue : il n'est jamais dit absent.

Ce qui reste : ces cas ont été calculés par l'auteur du code. Une relecture par un généalogiste, sur son propre arbre, vaudrait mieux.

## Lot D : solidité et confort

| Point | Ce qui est fait | Ce qui manque |
| --- | --- | --- |
| Vitesse | `test/large_test.dart` mesure 1 000, 10 000 et 50 000 personnes et échoue au-delà des limites du plan. | Mesure sur un ordinateur ancien. |
| Systèmes | Compilation des trois versions, essais de la vidéo et de la mise à jour sous Windows. | Installation et désinstallation sur un ordinateur neuf. Les applications Windows et macOS ne sont pas signées. |
| Accessibilité | `test/access_test.dart` ouvre chaque vue et trente fenêtres avec un texte à 200 %. Il contrôle aussi la barre d'outils au clavier, les noms lus par un lecteur d'écran et les animations. | Essai par une personne avec VoiceOver ou NVDA. |
| Textes | Les 2 224 textes ont été comparés dans les deux langues, et les mots qui variaient ont été unifiés. | Relecture de l'anglais par une personne dont c'est la langue. |
| Parcours | Les huit vont du début à la fin, avec le fichier relu. | Rien. |

Les parcours sont dans `test/journeys_test.dart`, sauf trois : registre (`register_flow_test.dart`), partage (`share_view_test.dart`) et retour à une sauvegarde (`flows_test.dart`). Le partage y est joué par deux copies de Filiation sur le même ordinateur, et la vidéo par un encodeur factice ; le vrai encodage a son propre test.

macOS n'indique pas à Filiation la taille de texte choisie dans ses réglages. Sur Mac, le texte ne peut donc pas encore être agrandi.

## Lot E : documentation

| Document | Où |
| --- | --- |
| Page d'accueil du dépôt | [README](../README.md), avec un lien vers le guide dans chaque langue |
| Premiers pas, Venir d'un autre logiciel | [guide](guide/fr/README.md) |
| Guides par fonction : Époques, croisements et vidéo ; lignées ; preuves ; journal et registres ; plusieurs appareils | [guide](guide/fr/README.md) |
| Comprendre les mots, Assistants IA, En cas de problème | [guide](guide/fr/README.md) |
| Vie privée, Format, Contribuer | [VIE-PRIVEE](VIE-PRIVEE.md), [FORMAT](FORMAT.md), [CONTRIBUTING](../CONTRIBUTING.md) |

Le guide a ses propres pages et ses propres images dans chaque langue, pour que les boutons cités soient ceux que le lecteur a sous les yeux. Les images montrent la famille inventée de l'exemple et se refont avec `tool/guide_images.dart`. `test/docs_test.dart` échoue si un lien est mort, si une page n'a pas sa traduction ou si un bouton cité n'existe plus dans le programme.

Ce qui manque : une personne qui découvre Filiation doit suivre « Premiers pas » sans aide, et chaque hésitation être corrigée. La page « Venir d'un autre logiciel » décrit ce que le programme lit ; elle n'a pas été confrontée à de vrais exports de Gramps ou de Geneanet, ni à un vrai arbre Heredis.

## Version candidate

Les consignes aux testeurs sont dans [TESTEURS](TESTEURS.md), avec un formulaire de retour sur GitHub. La compilation marque une candidate comme provisoire : Filiation ne la propose à personne, et les liens de téléchargement du README restent sur la dernière version normale.

| Version | Publiée | Retours | Bloquants trouvés |
| --- | --- | --- | --- |
| 1.0.0-rc.1 | 1er janvier 2027 | Premier lancement sans explication, menu trop haut (30 et 31) | aucun |
| 1.0.0-rc.2 | 1er janvier 2027 | Validée par le responsable du projet | aucun |

La 1.0.0 reprend la rc.2 au numéro près, avec ses notes et ses documents. Le responsable du projet a décidé de la sortir sans attendre les 14 jours d'essai prévus.

## Ce qui dépend de personnes ou de matériel

- Trois personnes utilisent déjà Filiation. Leurs retours iront dans les versions 1.0.x.
- L'import d'un vrai arbre Heredis et l'essai de « Premiers pas » par une personne qui découvre Filiation : le responsable du projet s'en charge.
- Un ordinateur sans outils de développement pour chaque système.
- Gramps, Heredis et un compte Geneanet pour relire les exports.
- Un certificat Apple et un certificat Windows pour supprimer les alertes de sécurité, tous deux payants.

## Idées réalisées dans la 1.2

- Saisie au clavier, d'une fiche à l'autre sans la souris.
- Taille du texte réglable dans Filiation.
- Noms agrandis dans les dessins, avec leur propre réglage.
- Guide consultable dans le programme, avec une recherche et la touche F1.
