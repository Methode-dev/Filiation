# Development · Développement

## Build · Compiler

You need [Flutter 3.27](https://docs.flutter.dev/get-started/install) and your system's build tools.

> Il faut [Flutter 3.27](https://docs.flutter.dev/get-started/install) et les outils de votre système.

```bash
flutter pub get
flutter run -d macos   # or windows, linux
flutter test
```

To run the tests on your own tree and keep a picture of each screen:

> Pour essayer les tests sur votre propre arbre et garder une image de chaque écran :

```bash
GED=my-tree.ged SHOTS=/some/folder flutter test
```

`flutter test tool/readme_images.dart` takes the README pictures again, as PNG files in `docs/images`.

> `flutter test tool/readme_images.dart` refait les images du README, en PNG dans `docs/images`.

`flutter test tool/guide_images.dart` then `tool/guide_images.sh` do the same for the guides, in both languages. `test/docs_test.dart` checks their links, and that every button they quote exists in the program.

The guide is also bundled with the program: `docs/guide` is read by `lib/ui/guide.dart`, without a connection. It only understands headings, paragraphs, lists, tables, links and pictures. A new page goes in `guidePages`, in both languages with the same sections. `<!-- montrer: name -->` under a heading adds the button that points at a place on screen; the places are listed in `lib/ui/guide_spots.dart`. `HelpTopic` says which page F1 opens.

> `flutter test tool/guide_images.dart` puis `tool/guide_images.sh` font de même pour les guides, dans les deux langues. `test/docs_test.dart` contrôle leurs liens, et que chaque bouton cité existe dans le programme.
>
> Le guide est aussi livré avec le programme : `lib/ui/guide.dart` lit `docs/guide`, sans connexion. Il ne comprend que les titres, les paragraphes, les listes, les tableaux, les liens et les images. Une nouvelle page s'ajoute à `guidePages`, dans les deux langues et avec les mêmes parties. `<!-- montrer: nom -->` sous un titre ajoute le bouton qui désigne un endroit de l'écran ; ces endroits sont dans `lib/ui/guide_spots.dart`. `HelpTopic` dit quelle page F1 ouvre.

## How it works · Fonctionnement

There is no database: the GEDCOM file is the document. Tags that Filiation does not know are kept as they are. If another program changes the file while it is open, Filiation refuses to overwrite it and offers to reload or merge.

> Il n'y a pas de base de données : le fichier GEDCOM est le document. Les balises que Filiation ne connaît pas sont conservées telles quelles. Si un autre logiciel change le fichier pendant qu'il est ouvert, Filiation refuse de l'écraser et propose de le recharger ou de fusionner.

On a tree of 50,000 people, a search takes 15 to 100 milliseconds on the development machine (`test/speed_test.dart`).

> Sur un arbre de 50 000 personnes, une recherche prend de 15 à 100 millisecondes sur la machine de développement (`test/speed_test.dart`).

<a id="themes"></a>

## Make a theme · Créer un thème

In the menu, open “Theme”, then “Create a template”. You get a JSON file with the current colours and notes on each field, like [themes/modele.json](../themes/modele.json). Edit it in a text editor, then choose “Import a theme”. Five fields are enough:

> Dans le menu, ouvrez « Thème », puis « Créer un modèle ». Vous obtenez un fichier JSON avec les couleurs en cours et l'explication de chaque champ, comme [themes/modele.json](../themes/modele.json). Modifiez-le dans un éditeur de texte, puis choisissez « Importer un thème ». Cinq champs suffisent :

```json
{
  "nom": "Été à la mer",
  "fond": "#FFFFFF",
  "panneau": "#F4F8FA",
  "texte": "#10222B",
  "accent": "#006080"
}
```

They are the name, background, panel, text and accent. A colour without enough contrast is adjusted, and Filiation tells you which one. The built-in themes meet WCAG AA: 4.5 for text, 3 for threads and icons (`test/look_test.dart`).

> Ce sont le nom, le fond, le panneau, le texte et l'accent. Une couleur trop peu contrastée est ajustée, et Filiation vous dit laquelle. Les thèmes fournis respectent les seuils WCAG AA : 4,5 pour les textes, 3 pour les fils et les icônes (`test/look_test.dart`).

## Release · Publier une version

1. Update the version in `pubspec.yaml` and `lib/update.dart`. Write `notes/vX.Y.Z.md`, and three to six lines in `lib/news.dart`, shown after the update.
2. Push to `main` and wait for the build to pass.
3. Tag that commit `vX.Y.Z` and push the tag. GitHub Actions creates the release with the Windows and Linux files already built on `main`.
4. On a Mac, run `tool/release_macos.sh vX.Y.Z`. It builds the tag and uploads the archive with [`gh`](https://cli.github.com), or shows you the file to add if `gh` is not logged in.

> 1. Mettre à jour la version dans `pubspec.yaml` et `lib/update.dart`. Écrire `notes/vX.Y.Z.md`, et trois à six lignes dans `lib/news.dart`, montrées après la mise à jour.
> 2. Envoyer sur `main` et attendre que la compilation réussisse.
> 3. Poser le tag `vX.Y.Z` sur ce commit et l'envoyer. GitHub Actions crée la release avec les fichiers Windows et Linux déjà compilés sur `main`.
> 4. Sur un Mac, lancer `tool/release_macos.sh vX.Y.Z`. Le script compile le tag et dépose l'archive avec [`gh`](https://cli.github.com), ou montre le fichier à ajouter si `gh` n'est pas connecté.

A candidate is numbered `1.0.0-rc.1`. Its tag creates a pre-release, which Filiation never offers by itself. Testers install it by hand, with [these instructions](TESTEURS.md).

> Une candidate porte un numéro comme `1.0.0-rc.1`. Son tag crée une version provisoire, que Filiation ne propose jamais de lui-même. Les testeurs l'installent à la main, avec [ces consignes](TESTEURS.md).

## Video · Vidéo

`lib/video/film.dart` draws each frame and `lib/video/encoder.dart` hands them to the system: AVAssetWriter on macOS (`macos/Runner/VideoEncoder.swift`), Media Foundation on Windows (`windows/runner/video_encoder.cpp`), the installed `ffmpeg` program on Linux. No library is added. `tool/essai_video.cpp` checks the Windows encoder during the GitHub build.

> `lib/video/film.dart` dessine chaque image, `lib/video/encoder.dart` les confie au système : AVAssetWriter sous macOS (`macos/Runner/VideoEncoder.swift`), Media Foundation sous Windows (`windows/runner/video_encoder.cpp`), le programme `ffmpeg` installé sous Linux. Aucune bibliothèque n'est ajoutée. `tool/essai_video.cpp` contrôle l'encodeur Windows pendant la compilation sur GitHub.

## Credits · Crédits

The code is under the MIT licence. The fonts Bricolage Grotesque, Alfa Slab One and Alegreya Sans are under the OFL licence. French towns come from [geo.api.gouv.fr](https://geo.api.gouv.fr) (Licence Ouverte), foreign cities from [GeoNames](https://www.geonames.org) (CC BY 4.0) and outlines from [Natural Earth](https://www.naturalearthdata.com) (public domain).

> Le code est sous licence MIT. Les polices Bricolage Grotesque, Alfa Slab One et Alegreya Sans sont sous licence OFL. Les communes viennent de [geo.api.gouv.fr](https://geo.api.gouv.fr) (Licence Ouverte), les villes étrangères de [GeoNames](https://www.geonames.org) (CC BY 4.0) et les contours de [Natural Earth](https://www.naturalearthdata.com) (domaine public).
