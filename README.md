# Filiation

Un logiciel de généalogie pour Windows, Linux et macOS. Il ouvre votre fichier GEDCOM, dessine l'arbre comme une tapisserie de laine et tire un fil rouge entre vous et la personne que vous choisissez.

Il s'adresse aux amateurs qui connaissent déjà leurs Sosa et leurs registres paroissiaux, mais qui ne veulent pas passer une soirée à apprendre un logiciel.

## Installer

Les versions prêtes à l'emploi sont dans les [releases](https://github.com/Methode-dev/GEDFI/releases). Décompressez l'archive, puis lancez `filiation.exe` sous Windows, `Filiation.app` sous macOS ou `filiation` sous Linux.

L'application n'est pas signée. Windows affiche un avertissement au premier lancement : cliquez sur « Informations complémentaires » puis « Exécuter quand même ». Sous macOS, après un premier essai refusé, l'autorisation se donne dans Réglages Système, « Confidentialité et sécurité », « Ouvrir quand même ».

## Le fichier GEDCOM est l'arbre

Filiation n'a pas de base de données. Vous ouvrez un `.ged`, vous le modifiez, et c'est ce même fichier qui est enregistré. Vous pouvez donc revenir à Heredis, Gramps ou Geneanet quand vous voulez. Les balises que Filiation ne connaît pas sont conservées telles quelles.

Avant la première modification d'une séance, l'original est copié dans un dossier « sauvegardes » placé à côté. Si un autre logiciel a changé le fichier entre-temps, Filiation refuse de l'écraser et propose d'enregistrer une copie.

Les photos et les actes que vous ajoutez sont copiés dans un dossier « médias », lui aussi à côté du fichier. Si vous déplacez les deux ensemble, tout se retrouve sur le nouvel ordinateur.

Les fichiers ajoutés par un autre logiciel gardent souvent l'adresse complète de l'ancien disque. « Emplacement des médias », dans le menu, montre ceux qui manquent et vous laisse indiquer le nouveau dossier. Ce réglage reste sur l'ordinateur ; un bouton permet aussi d'écrire les nouvelles adresses dans le GEDCOM.

## Explorer

Un clic sur une personne ouvre sa fiche, un double clic la met au centre. La touche `C` permet d'en choisir une autre par son nom.

| Vue | Ce qu'elle montre |
| --- | --- |
| Fil | tout l'arbre, une couleur par lignée |
| Ascendance, Descendance, Sablier | des fiches datées, sur le nombre de générations voulu |
| Relationnel | l'entourage : parents, conjoints, enfants, fratrie |
| Roue | les ancêtres en éventail |
| Temporel | la durée de chaque vie sur une frise |
| Carte | les lieux de la famille, sans connexion, avec des boutons à la taille des personnes retenues par le filtre |
| Liste | toutes les personnes, triables par colonne |
| Cadre | l'ascendance peinte à l'encre, à imprimer et à encadrer |
| Anomalies | les dates impossibles et les doublons |

Les signes habituels sont partout : `°` naissance, `~` baptême, `x` mariage, `)(` divorce, `+` décès, `[]` inhumation. Leur liste complète et les raccourcis clavier sont dans le menu, sous « Signes et raccourcis ».

## Chercher

La recherche accepte un nom, un lieu, un métier, une année, une période (`1780-1820`) ou un numéro Sosa, dans n'importe quel ordre. « morel » trouve aussi Maurel. Les filtres se combinent et s'appliquent à toutes les vues, ainsi qu'aux statistiques de l'onglet Chiffres. Sur un arbre de 50 000 personnes, une recherche prend de 15 à 100 millisecondes sur la machine de développement (`test/speed_test.dart`).

## Fusionner deux fichiers

« Comparer et fusionner un GEDCOM », dans le menu, rapproche un autre fichier de l'arbre ouvert, même si ses fiches ont été renumérotées. Filiation montre les nouvelles personnes, les informations qui manquaient et les contradictions. Vous cochez ce que vous gardez, et la fusion entière s'annule d'un coup. Rien n'est retiré de votre arbre : une personne supprimée dans l'autre fichier reste dans le vôtre.

Quand un autre logiciel modifie le fichier ouvert, un bandeau propose de le recharger ou de fusionner les deux versions.

## Anomalies

Dix-huit contrôles : baptême avant la naissance, mariage avant 15 ans, personne encore en vie à plus de 110 ans, parent trop jeune, naissance après le décès de la mère, etc. Deux fiches en double peuvent être fusionnées, et la fusion s'annule. Un constat relu peut être marqué comme vérifié ; il revient si les dates changent.

Les lignes se cochent dans toutes les catégories, une par une, par plage avec Maj, ou toutes à la fois. La sélection peut être marquée comme vérifiée d'un coup. Pour les personnes encore en vie à plus de 110 ans, « Décédé sans date » note le décès sans ouvrir la fiche, pour une ligne ou pour la sélection.

## Exporter

Quinze rapports, de la fiche individuelle au livre de famille, en PDF, Word, page web, Markdown ou texte, et en CSV pour les tableaux. Le nombre de générations va de 1 à 30, ou toutes. Chaque vue dessinée s'exporte aussi en PDF ou en PNG, jusqu'au format A2, avec ou sans le cadre pour la vue Cadre.

« Imprimer un arbre » prépare un arbre ascendant, descendant, en sablier, en cercle ou en hémicycle, depuis la personne de votre choix. On règle le nombre de générations, on retire une branche en cliquant dessus, et on peut écarter les personnes en vie. Filiation conseille un format, puis découpe l'arbre en feuilles A4, A3 ou A2 à assembler, avec les marges et une bande de collage. « Une seule feuille » garde les personnes les plus proches et les mieux connues, autant qu'il en tient avec un texte lisible.

Un GEDCOM peut être limité à une branche. Les personnes en vie peuvent être masquées, dans les rapports comme dans le GEDCOM.

## Thèmes

Six thèmes sont fournis : Laine, Lin, Nuit, Bordeaux, Sépia et Contraste élevé. Leurs couleurs respectent les seuils de contraste WCAG AA, soit 4,5 pour les textes et 3 pour les fils et les icônes. `test/look_test.dart` le vérifie.

Pour créer le vôtre, ouvrez « Thème » dans le menu, puis « Créer un modèle ». Vous obtenez un fichier JSON avec les couleurs en cours et leur explication, le même que [themes/modele.json](themes/modele.json). Cinq champs suffisent :

```json
{
  "nom": "Été à la mer",
  "fond": "#FFFFFF",
  "panneau": "#F4F8FA",
  "texte": "#10222B",
  "accent": "#006080"
}
```

« Importer un thème » l'applique. Une couleur trop peu contrastée est ajustée, et Filiation vous dit laquelle.

## Vie privée

L'arbre ne quitte pas l'ordinateur. La carte et ses 112 000 noms de lieux sont fournis avec le logiciel. Seuls les liens de recherche d'une fiche (Geneanet, Gallica…) ouvrent votre navigateur, quand vous cliquez dessus, avec le nom de la personne.

Au démarrage, Filiation demande à GitHub le numéro de la dernière version publiée. La requête ne contient rien de votre arbre. Elle se désactive dans le menu, sous « Mises à jour ». « Mettre à jour » télécharge la nouvelle version, contrôle son empreinte et la prépare, puis « Redémarrer maintenant » enregistre l'arbre, remplace l'application et le rouvre. Sous macOS, glissez d'abord Filiation dans le dossier Applications, sinon le système empêche son remplacement. Si le dossier d'installation est protégé, l'archive arrive dans vos téléchargements et vous la remplacez à la main.

## Compiler

Il faut [Flutter 3.27](https://docs.flutter.dev/get-started/install) et les outils de votre système.

```bash
flutter pub get
flutter run -d macos   # ou windows, linux
flutter test
```

Pour essayer les tests sur votre propre arbre et garder une image de chaque écran :

```bash
GED=mon-arbre.ged SHOTS=/un/dossier flutter test
```

### Publier une version

1. Mettre à jour la version dans `pubspec.yaml` et `lib/update.dart`, puis écrire `notes/vX.Y.Z.md` et trois à cinq lignes dans `lib/news.dart`, montrées après la mise à jour.
2. Envoyer sur `main` et attendre que la compilation réussisse.
3. Poser le tag `vX.Y.Z` sur ce commit et l'envoyer. GitHub Actions crée la release avec les fichiers Windows et Linux déjà compilés sur `main`.
4. Sur un Mac, lancer `tool/release_macos.sh vX.Y.Z`. Le script compile le tag et dépose l'archive avec [`gh`](https://cli.github.com), ou montre le fichier à glisser dans la release si `gh` n'est pas connecté.

## Licences

Le code est sous licence MIT. Les polices Bricolage Grotesque, Alfa Slab One et Alegreya Sans sont sous licence OFL. Les communes viennent de [geo.api.gouv.fr](https://geo.api.gouv.fr) (Licence Ouverte), les villes étrangères de [GeoNames](https://www.geonames.org) (CC BY 4.0) et les contours de [Natural Earth](https://www.naturalearthdata.com) (domaine public).

La famille de l'exemple est inventée.
