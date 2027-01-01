# Contribute · Contribuer

You do not need to write code to help. A clear description of something that went wrong, or of a sentence you did not understand, is useful. So is a reading by someone whose first language is English.

> Il n'est pas nécessaire de programmer pour aider. La description claire d'un défaut, ou d'une phrase que vous n'avez pas comprise, est utile. La relecture par une personne de langue maternelle anglaise l'est aussi.

## Report a fault · Signaler un défaut

[Open an issue](https://github.com/Methode-dev/Filiation/issues), in English or French. Never attach a real family tree: the page is public. [This page](docs/guide/en/problems.md#report-a-fault-without-sending-your-tree) says what to include.

> [Ouvrez un signalement](https://github.com/Methode-dev/Filiation/issues), en français ou en anglais. Ne joignez jamais un vrai arbre : la page est publique. [Cette page](docs/guide/fr/problemes.md#signaler-un-défaut-sans-envoyer-son-arbre) dit quoi indiquer.

Versions numbered 1.0.x hold corrections only. New functions go into 1.1 and later: describe your idea in an issue before writing any code.

> Les versions 1.0.x ne contiennent que des corrections. Les nouvelles fonctions vont dans la 1.1 et les suivantes : décrivez votre idée dans un signalement avant d'écrire du code.

## Propose a correction · Proposer une correction

1. Build the program and run its tests: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).
2. Write a test that fails because of the fault, then correct it.
3. Run `flutter analyze --no-fatal-infos` and `flutter test`.
4. Open a pull request that deals with one thing, and say how you checked it.

> 1. Compilez le programme et lancez ses tests : [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).
> 2. Écrivez un test qui échoue à cause du défaut, puis corrigez-le.
> 3. Lancez `flutter analyze --no-fatal-infos` et `flutter test`.
> 4. Ouvrez une demande de fusion qui traite un seul sujet, et dites comment vous l'avez vérifiée.

Every text in the program is written in both languages, side by side: `tr('Naissance', 'Birth')`. Comments in the code are in French. Tests and pictures use the invented family or made-up names, never a real one.

> Chaque texte du programme est écrit dans les deux langues, côte à côte : `tr('Naissance', 'Birth')`. Les commentaires du code sont en français. Les tests et les images utilisent la famille inventée ou des noms fictifs, jamais une vraie famille.

## Two rules that do not bend · Deux règles sans exception

A tag that Filiation does not know stays in the file. A new tag is described in [docs/FORMAT.md](docs/FORMAT.md) in the same pull request.

> Une balise que Filiation ne connaît pas reste dans le fichier. Une nouvelle balise est décrite dans [docs/FORMAT.md](docs/FORMAT.md) dans la même demande.

Anything that leaves the program must respect the setting that hides living people. `test/privacy_test.dart` checks each output: add yours to it.

> Tout ce qui sort du programme respecte le réglage qui masque les personnes en vie. `test/privacy_test.dart` contrôle chaque sortie : ajoutez-y la vôtre.
