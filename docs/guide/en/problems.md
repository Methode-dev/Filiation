# If something goes wrong

[Guide](README.md) · [Français](../fr/problemes.md)

## I made a mistake

“Undo”, in the menu, takes back your latest changes one at a time. Ctrl+Z does the same (Cmd+Z on a Mac).

For an older mistake, open “Go back to a backup” in the menu. Choose a copy: Filiation says what going back would change, then waits for “Go back to this version”. The current tree is copied first as well, and going back can be undone.

![The backups](images/backups.jpg)

The copies are next to your tree, in the folder whose name ends in “sauvegardes”. They are ordinary GEDCOM files, which you can open without Filiation.

## It says “Not saved”

Filiation could not write to your file. Your changes are still on screen, so do not close the window. A banner gives the reason, such as a full disk or a protected file. “Save a copy” puts everything safely in another folder.

## Another program changed the file

Filiation refuses to overwrite that change. “Reload” takes the version on the disk and drops what was not saved. “Compare and merge” shows the differences and lets you choose.

## Two versions to choose from

Two devices changed the same information in a shared tree. Click “Choose”, then “Keep this one” next to the right version. The details are in [Several devices](sharing.md).

## My computer shows a security warning

Filiation has no paid certificate from Microsoft or Apple, so your computer warns you. Check that the file comes from [the official page](https://github.com/Methode-dev/Filiation/releases), then follow [the installation steps](../../../README.md#installer).

## Pictures are missing

<!-- montrer: medias -->

Open “Media location” in the menu, then “Choose the new folder”. Filiation looks in the folders inside it too.

## The update failed

Your current version is untouched, and so is your tree. Try “Try again”, or “Download the archive” to replace Filiation by hand. On a Mac, the app has to be in the Applications folder.

## The tree opens for reading only

It was saved by a newer version of Filiation. Update this one: until then, nothing will be written to the tree.

## Report a fault without sending your tree

[Describe it here](https://github.com/Methode-dev/Filiation/issues), in English or French. The page is public. **Do not attach your tree, or a screenshot showing the name of a living person.**

Say what you did, what you expected and what happened. Add your system and the version of Filiation, which is in the menu under “Updates”.

If the fault depends on your data, try to make it happen with “See an example”, or with a tree of three invented people. That is often what helps most to fix it.
