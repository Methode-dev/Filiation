/// Un chemin de preuve à garder : chaque lien, ses actes, leurs passages et images.
library;

import '../i18n.dart';
import '../model/proof.dart';
import '../model/tree.dart';
import 'masked.dart' show maskedTree;
import 'report.dart';

/// [way] part de [start]. [file] donne l'image sur cet ordinateur.
Report chainReport(Proofs all, List<Link> way, Person start, String? Function(Media) file, {bool hideLiving = false}) {
  bool hides(Person p) => hideLiving && p.maybeLiving;
  String name(Person p) => hides(p) ? tr('Personne peut-être en vie', 'Person who may be living') : '${p.name} ${p.span}'.trim();
  // L'état des liens vient de l'arbre entier ; les mots, d'une copie sans les vivants.
  final told = hideLiving ? Proofs.of(maskedTree(start.tree)) : all;
  Link safe(Link l) => hideLiving ? (told.tree.persons[l.$1.id]!, told.tree.persons[l.$2.id]!) : l;
  final weakest = all.weakest(way), out = <Block>[], shown = <String>{};
  out.add(Para([
    Span(
        weakest == LinkState.proven
            ? tr('Chaque lien de ce chemin est prouvé.', 'Every link of this chain is proven.')
            : tr('Ce chemin vaut son maillon le plus faible : ${weakest.label.toLowerCase()}, pour ${count(way.where((l) => all.state(l) == weakest).length, 'lien', 'liens')} sur ${way.length}.',
                'This chain is worth its weakest link: ${weakest.label.toLowerCase()}, for ${way.where((l) => all.state(l) == weakest).length} of ${count(way.length, 'link', 'links')}.'),
        bold: true)
  ]));
  var at = start;
  for (final (i, l) in way.indexed) {
    final (child, parent) = l;
    final s = all.state(l);
    at = child == at ? parent : child;
    out
      ..add(Heading(1, '${i + 1}. ${name(child)}'))
      ..add(Para([
        Span(parent.isFemale ? tr('Mère : ', 'Mother: ') : parent.isMale ? tr('Père : ', 'Father: ') : tr('Parent : ', 'Parent: ')),
        Span(name(parent), bold: true),
      ]))
      ..add(Para([Span(tr('Lien : ', 'Link: ')), Span(all.known(l) ? tr('connu de la famille', 'known in the family') : s.label.toLowerCase(), bold: true)]));
    if (hides(child) || hides(parent)) continue;
    for (final p in told.proofs(safe(l))) {
      out.add(Para([
        Span('${p.role.label} : ', bold: true),
        Span([p.title, p.page, p.source?.where, if (p.quality != null) qualityLabel(p.quality!).toLowerCase()].nonNulls.join(', ')),
      ], indent: 1));
      if (p.passage != null) out.add(Para([Span('« ${p.passage} »', italic: true)], indent: 2));
      if (p.remark != null) out.add(Para([Span(p.remark!)], indent: 2));
      if (p.aside != null) out.add(Para([Span(tr('Contradiction écartée : ${p.aside}', 'Contradiction set aside: ${p.aside}'))], indent: 2));
      final when = p.date?.label ?? '';
      if (p.by != null) out.add(Para([Span(tr('Déclaré par ${p.by}${when.isEmpty ? '' : ', $when'}', 'Declared by ${p.by}${when.isEmpty ? '' : ', $when'}'))], indent: 2, small: true));
      if (p.by == null && when.isNotEmpty) out.add(Para([Span(tr('Déclaré : $when', 'Declared: $when'))], indent: 2, small: true));
      if (p.role == ProofRole.silent) continue;
      for (final m in p.images) {
        final f = m.isImage ? file(m) : null;
        // Un acte qui nomme les deux parents n'est reproduit qu'une fois.
        if (f != null && shown.add(f)) out.add(Picture(f, [p.title, p.page].nonNulls.join(', '), large: true));
      }
    }
    final left = all.unread(l).length;
    if (left > 0) out.add(Para([Span(tr(count(left, 'acte cité reste à relire', 'actes cités restent à relire'), count(left, 'cited record is still to review', 'cited records are still to review')))], indent: 1, small: true));
  }
  return Report(tr('Chemin de preuve', 'Proof chain'), tr('De ${name(start)} à ${name(at)}', 'From ${name(start)} to ${name(at)}'), out);
}
