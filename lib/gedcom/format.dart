/// Le numéro du format des fichiers de Filiation, écrit dans l'en-tête.
///
/// Il n'augmente que si une ancienne version, en réécrivant le fichier,
/// pourrait en perdre ou en fausser le contenu. Une balise de plus, que les
/// anciennes versions gardent telle quelle, ne le change pas. Voir docs/FORMAT.md.
library;

import '../i18n.dart';
import 'node.dart';

const formatTag = '_FILI', treeFormat = 1;

/// 0 : fichier d'un autre logiciel, ou de Filiation avant la 1.0. Un numéro
/// illisible compte comme plus récent : mieux vaut ne pas y toucher.
int formatOf(List<GedNode> roots) {
  final n = roots.firstOrNull?.child(formatTag);
  return n == null ? 0 : int.tryParse(n.value.trim()) ?? treeFormat + 1;
}

bool isNewer(List<GedNode> roots) => formatOf(roots) > treeFormat;

String get newerText => tr('Cet arbre vient d’une version plus récente de Filiation. Vous pouvez le lire, mais pas le modifier : cette version risquerait d’en perdre une partie. Mettez Filiation à jour.',
    'This tree comes from a newer version of Filiation. You can read it but not change it, because this version could lose part of it. Update Filiation.');
