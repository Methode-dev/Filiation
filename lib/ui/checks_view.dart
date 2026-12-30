import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n.dart';
import '../model/checks.dart';
import '../model/tree.dart';
import 'person_card.dart';
import 'state.dart';
import 'theme.dart';

class ChecksView extends StatefulWidget {
  final AppState state;
  const ChecksView(this.state, {super.key});
  @override
  State<ChecksView> createState() => _ChecksViewState();
}

class _ChecksViewState extends State<ChecksView> {
  Rule? only;
  bool showAccepted = false;

  /// Lignes cochées, et la dernière touchée pour étendre avec Maj.
  final Set<String> picked = {};
  String? _last;

  void _pick(List<Issue> rows, Issue i) => setState(() {
        final on = !picked.contains(i.key), from = rows.indexWhere((x) => x.key == _last), to = rows.indexOf(i);
        final range = HardwareKeyboard.instance.isShiftPressed && from >= 0 ? rows.sublist(min(from, to), max(from, to) + 1) : [i];
        for (final x in range) {
          on ? picked.add(x.key) : picked.remove(x.key);
        }
        _last = i.key;
      });

  void _dead(Iterable<Issue> list) {
    markDead(context, widget.state, {for (final i in list) if (i.rule == Rule.noDeath) ...i.persons}.toList());
    picked.clear();
  }

  Future<void> _merge(Issue i) async {
    final st = widget.state, a = i.persons[0], b = i.persons[1];
    Widget side(Person p) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.name, style: h3),
          Text(p.vitals, style: small),
          const SizedBox(height: 8),
          for (final e in p.events) Text('${e.symbol ?? e.label} ${[e.detail, e.date?.label, e.place].nonNulls.join(', ')}', style: const TextStyle(fontSize: 14)),
          if (p.parents.isNotEmpty) Text(tr('Parents : ${p.parents.map((q) => q.name).join(', ')}', 'Parents: ${p.parents.map((q) => q.name).join(', ')}'), style: small),
          if (p.partners.isNotEmpty) Text('x ${p.partners.map((q) => q.name).join(', ')}', style: small),
        ]));
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(tr('Est-ce la même personne ?', 'Is this the same person?')),
                content: SizedBox(
                    width: 620,
                    child: SingleChildScrollView(
                        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [side(a), const SizedBox(width: 24), side(b)]),
                      const SizedBox(height: 18),
                      Text(tr('La fusion garde la fiche de gauche et y ajoute les faits, sources, médias et liens de celle de droite. Vous pourrez l’annuler.',
                          'Merging keeps the left record and adds the facts, sources, media and links of the right one. You can undo it.'), style: small),
                    ]))),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Annuler', 'Cancel'))),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Fusionner', 'Merge'))),
                ]));
    if (ok != true) return;
    st.edit(tr('Fusion de ${a.name}', 'Merged ${a.name}'), (e) => e.merge(a.id, b.id));
    st.select(st.tree.persons[a.id]);
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state, accepted = st.accepted;
    final all = [for (final i in st.issues) if (showAccepted || !accepted.contains(i.key)) i];
    final counts = <Rule, int>{};
    for (final i in all) {
      counts[i.rule] = (counts[i.rule] ?? 0) + 1;
    }
    if (!counts.containsKey(only)) only = null;
    final rows = only == null ? all : all.where((i) => i.rule == only).toList();
    // Les contradictions d'abord, les points à relire ensuite.
    final sorted = [...rows.where((i) => i.rule.serious), ...rows.where((i) => !i.rule.serious && i.rule != Rule.noDeath), ...rows.where((i) => i.rule == Rule.noDeath)];
    picked.retainAll({for (final i in sorted) i.key});
    final chosen = [for (final i in sorted) if (picked.contains(i.key)) i];
    final undated = chosen.where((i) => i.rule == Rule.noDeath).length;
    final hidden = st.issues.where((i) => accepted.contains(i.key)).length;
    return Padding(
        padding: const EdgeInsets.fromLTRB(24, 78, 24, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              all.isEmpty
                  ? tr('Aucune anomalie. Les dates et les liens se tiennent.', 'No anomalies. Dates and links are consistent.')
                  : tr('${count(st.openIssues, 'contradiction', 'contradictions')} et ${count(all.where((i) => !i.rule.serious).length, 'point à relire', 'points à relire')}.',
                      '${count(st.openIssues, 'contradiction', 'contradictions')} and ${count(all.where((i) => !i.rule.serious).length, 'item', 'items')} to review.'),
              style: const TextStyle(fontSize: 17)),
          const SizedBox(height: 12),
          Wrap(spacing: 7, runSpacing: 7, children: [
            if (counts.length > 1) Btn(label: tr('Tout  ${all.length}', 'All  ${all.length}'), on: only == null, onTap: () => setState(() => only = null)),
            for (final r in Rule.values)
              if (counts[r] != null) Btn(label: '${r.label}  ${counts[r]}', on: only == r, onTap: () => setState(() => only = r)),
            if (hidden > 0)
              Btn(
                  icon: Icons.check,
                  label: tr('Vérifiées  $hidden', 'Checked  $hidden'),
                  on: showAccepted,
                  onTap: () => setState(() => showAccepted = !showAccepted)),
          ]),
          const SizedBox(height: 12),
          if (sorted.isNotEmpty)
            Wrap(spacing: 7, runSpacing: 7, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Btn(
                  icon: chosen.length == sorted.length ? Icons.check_box : chosen.isEmpty ? Icons.check_box_outline_blank : Icons.indeterminate_check_box,
                  label: chosen.isEmpty ? tr('Tout sélectionner', 'Select all') : tr('${count(chosen.length, 'sélectionnée', 'sélectionnées')} sur ${sorted.length}', '${chosen.length} of ${sorted.length} selected'),
                  tip: tr('Maj + clic coche toutes les lignes jusqu’à la précédente', 'Shift + click ticks every row since the last one'),
                  onTap: () => setState(() => chosen.length == sorted.length ? picked.clear() : picked.addAll([for (final i in sorted) i.key]))),
              if (undated > 0) Btn(label: tr('+  Décédés sans date ($undated)', '+  Deceased, undated ($undated)'), onTap: () => _dead(chosen)),
              if (chosen.isNotEmpty) ...[
                Btn(icon: Icons.done_all, label: tr('Marquer vérifiées', 'Mark as checked'), onTap: () {
                  st.acceptAll(chosen);
                  setState(picked.clear);
                }),
                Btn(icon: Icons.close, tip: tr('Tout désélectionner', 'Clear selection'), onTap: () => setState(picked.clear)),
              ],
            ]),
          const SizedBox(height: 12),
          const Divider(height: 1),
          Expanded(
              child: ListView.builder(
                  padding: const EdgeInsets.only(top: 6, bottom: 40),
                  itemCount: sorted.length,
                  itemBuilder: (_, k) {
                    final i = sorted[k], done = accepted.contains(i.key);
                    return Container(
                        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Semantics(
                              checked: picked.contains(i.key),
                              label: '${i.rule.label}, ${i.persons.map((p) => p.name).join(', ')}',
                              child: InkWell(
                                  onTap: () => _pick(sorted, i),
                                  child: Padding(
                                      padding: const EdgeInsets.fromLTRB(4, 8, 10, 8),
                                      child: Icon(picked.contains(i.key) ? Icons.check_box : Icons.check_box_outline_blank, size: 21, color: picked.contains(i.key) ? C.red : C.dim)))),
                          Padding(
                              padding: const EdgeInsets.only(top: 9, right: 12),
                              child: Icon(i.rule.serious ? Icons.error_outline : Icons.visibility_outlined, size: 19, color: i.rule.serious ? C.redSoft : C.dim)),
                          Expanded(child: LayoutBuilder(builder: (_, box) {
                            final what = Padding(
                                padding: const EdgeInsets.only(top: 7),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(i.rule.label, style: strong.copyWith(color: done ? C.dim : null)),
                                  if (i.detail.isNotEmpty) Text(i.detail, style: small)
                                ]));
                            final who = Column(children: [for (final p in i.persons) PersonRow(st, p)]);
                            return box.maxWidth < 560
                                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [what, const SizedBox(height: 4), who])
                                : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 230, child: what), const SizedBox(width: 12), Expanded(child: who)]);
                          })),
                          const SizedBox(width: 10),
                          if (i.rule == Rule.duplicate) ...[Btn(label: tr('Fusionner', 'Merge'), onTap: () => _merge(i)), const SizedBox(width: 6)],
                          if (i.rule == Rule.noDeath) ...[
                            Btn(label: tr('+  Décédé${i.persons.first.isFemale ? 'e' : ''} sans date', '+  Deceased, undated'), tip: tr('Noter le décès, date inconnue', 'Record the death, date unknown'), onTap: () => _dead([i])),
                            const SizedBox(width: 6)
                          ],
                          Btn(
                              icon: done ? Icons.undo : Icons.check,
                              tip: done ? tr('Remettre dans la liste', 'Put back in the list') : tr('C’est vérifié, ne plus signaler', 'Checked, stop flagging this'),
                              onTap: () => st.accept(i, !done)),
                        ]));
                  })),
        ]));
  }
}
