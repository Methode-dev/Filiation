# Venir d'un autre logiciel

[Guide](README.md) · [English](../en/other-program.md)

Filiation travaille sur un fichier GEDCOM, le format commun aux logiciels de généalogie. Gardez votre ancien arbre tant que vous n'avez pas tout vérifié.

## Heredis

<!-- montrer: import -->

Filiation lit directement l'arbre d'Heredis. Fermez Heredis, puis cliquez sur « Venir d'un autre logiciel » à l'accueil ou dans le menu.

![Le choix du logiciel d'origine](images/import.jpg)

« Choisir le dossier » attend celui de votre arbre, dont le nom finit par `.hmw`. Filiation affiche ensuite le nombre de personnes, d'unions, d'événements, de sources et de médias. Comparez ces nombres avec ceux d'Heredis avant de cliquer sur « Enregistrer et ouvrir ». L'arbre d'Heredis n'est pas modifié.

| Repris | Non repris, ou à vérifier |
| --- | --- |
| Personnes, noms, surnoms et autres noms | Confiance accordée aux sources |
| Unions, enfants et leur ordre | Tâches |
| Événements, dates, lieux et lieux-dits | Nature de certaines filiations |
| Témoins, parrains et personnes liées | Images absentes de leur emplacement d'origine |
| Notes, sources, dépôts et cotes | Notes privées : reprises, mais Filiation ne les cache pas dans ses exports |

Filiation donne ces points, avec leur nombre, à la fin de la lecture. Un arbre créé par une ancienne version d'Heredis, ou chiffré, ne peut pas être lu. Ouvrez-le dans un Heredis récent ou exportez-le en GEDCOM.

## Généatique

Généatique ne publie pas la façon dont il range ses données. Exportez votre généalogie en GEDCOM, puis cliquez sur « Ouvrir un fichier GEDCOM ».

## Gramps, Geneanet et les autres

Exportez votre arbre en GEDCOM depuis le logiciel ou le site, puis ouvrez le fichier. Si l'export propose un codage, choisissez UTF-8. Filiation lit aussi les anciens codages.

Un GEDCOM contient les personnes, les familles, les événements, les notes et les sources. Il ne contient pas les images, seulement leur adresse sur le disque. Si elles ont bougé, ouvrez « Emplacement des médias » dans le menu et indiquez leur dossier.

Chaque logiciel laisse de côté une partie de ce qu'il sait faire. Après l'ouverture, regardez quelques fiches que vous connaissez bien, avec leurs témoins et leurs sources, et comparez le nombre de personnes.

## Ce que Filiation ne comprend pas

Certains logiciels ajoutent leurs propres lignes au fichier. Filiation garde celles qu'il ne connaît pas et les réécrit telles quelles, même s'il ne les affiche pas.

## Repartir

Votre arbre reste un GEDCOM ordinaire : ouvrez-le dans un autre logiciel quand vous voulez. Ce qui est propre à Filiation, comme les preuves ou les registres, y est écrit dans des lignes que les autres logiciels ignorent le plus souvent. [La liste est ici](../../FORMAT.md).
