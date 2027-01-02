# Come from another program

[Guide](README.md) · [Français](../fr/autre-logiciel.md)

Filiation works on a GEDCOM file, the format genealogy programs share. Keep your old tree until you have checked everything.

## Heredis

<!-- montrer: import -->

Filiation reads a Heredis tree directly. Close Heredis, then click “Come from another program” on the start screen or in the menu.

![Choosing the program you come from](images/import.jpg)

“Choose the folder” expects your tree's folder, whose name ends in `.hmw`. Filiation then shows how many people, unions, events, sources and media it found. Compare these numbers with those in Heredis before you click “Save and open”. The Heredis tree is not changed.

| Carried over | Not carried over, or to check |
| --- | --- |
| People, names, nicknames and other names | Confidence given to sources |
| Unions, children and their order | Tasks |
| Events, dates, places and localities | The kind of some parentages |
| Witnesses, godparents and associated people | Images missing from their original place |
| Notes, sources, repositories and call numbers | Private notes: kept, but Filiation does not hide them in its exports |

Filiation lists these points, with their number, once it has read the tree. A tree made by an old version of Heredis, or an encrypted one, cannot be read. Open it in a recent Heredis or export it as GEDCOM.

## Généatique

Généatique does not publish how it stores its data. Export your tree as GEDCOM, then click “Open a GEDCOM file”.

## Gramps, Geneanet and others

Export your tree as GEDCOM from the program or website, then open the file. If the export offers an encoding, choose UTF-8. Filiation also reads the older ones.

A GEDCOM file holds people, families, events, notes and sources. It does not hold the pictures, only where they are on the disk. If they have moved, open “Media location” in the menu and give their folder.

Every program leaves out part of what it can do. After opening the file, look at a few people you know well, with their witnesses and sources, and compare the number of people.

## What Filiation does not understand

Some programs add lines of their own to the file. Filiation keeps the ones it does not know and writes them back unchanged, even though it does not show them.

## Leaving

Your tree is still an ordinary GEDCOM file: open it in another program whenever you like. What belongs to Filiation, such as evidence or registers, is written in lines that other programs mostly ignore. [The list is here](../../FORMAT.md).
