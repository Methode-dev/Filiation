/// Un bloc-notes par arbre, en texte simple à côté du fichier. Il n'entre ni
/// dans le GEDCOM, ni dans les exports, ni dans ce que lit un assistant.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../gedcom/store.dart';
import '../i18n.dart';
import 'theme.dart';

class Notepad extends ChangeNotifier {
  final text = TextEditingController();
  String? _tree, _onDisk;
  String _last = '';
  Timer? _timer;
  bool failed = false;

  Notepad() {
    text.addListener(() {
      if (text.text == _last) return; // le curseur seul a bougé
      _last = text.text;
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 700), save);
    });
  }

  static File fileFor(String ged) => File(p.join(p.dirname(ged), '${p.basenameWithoutExtension(ged)} - bloc-notes.txt'));
  File? get file => _tree == null ? null : fileFor(_tree!);

  /// Passe au bloc-notes de [ged], ou à un bloc vide que rien n'enregistre.
  void follow(String? ged) {
    if (ged == _tree) return;
    save();
    _timer?.cancel();
    _tree = ged;
    failed = false;
    _take(_onDisk = _read());
    notifyListeners();
  }

  /// « Enregistrer une copie » : la copie part avec les notes, sans écraser les siennes.
  void copyTo(String ged) {
    final to = fileFor(ged);
    if (ged == _tree || text.text.isEmpty || to.existsSync()) return;
    save();
    try {
      writeTextSafelySync(to, text.text);
    } on FileSystemException {
      // L'arbre est copié ; les notes restent à côté de l'original.
    }
  }

  /// Reprend ce qu'un autre programme aurait écrit entre-temps.
  void refresh() {
    if (_tree == null || text.text != (_onDisk ?? '')) return;
    final now = _read();
    if (now != _onDisk) _take(_onDisk = now);
  }

  void _take(String? s) {
    _last = s ?? '';
    text.value = TextEditingValue(text: _last, selection: TextSelection.collapsed(offset: _last.length));
  }

  String? _read() {
    final f = file;
    try {
      if (f == null || !f.existsSync()) return null;
      final bytes = f.readAsBytesSync();
      String s;
      try {
        s = utf8.decode(bytes);
      } on FormatException {
        s = latin1.decode(bytes); // un vieil éditeur de texte
      }
      return s.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n');
    } on FileSystemException {
      return _onDisk;
    }
  }

  void save() {
    _timer?.cancel();
    final f = file;
    if (f == null || text.text == (_onDisk ?? '')) return;
    try {
      // Modifié ailleurs pendant la saisie : les deux textes restent.
      final there = _read();
      if (there != null && there != _onDisk && there.trim().isNotEmpty && there != text.text) {
        final at = text.selection;
        final both = '${text.text}\n\n--- ${tr('Aussi dans le fichier', 'Also in the file')} ---\n$there';
        _last = both;
        text.value = TextEditingValue(text: both, selection: at);
      }
      writeTextSafelySync(f, text.text);
      _onDisk = text.text;
      if (failed) {
        failed = false;
        notifyListeners();
      }
    } on FileSystemException {
      failed = true;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    save();
    text.dispose();
    super.dispose();
  }
}

class NotepadPanel extends StatefulWidget {
  final Notepad pad;
  final VoidCallback onClose;
  const NotepadPanel(this.pad, {super.key, required this.onClose});
  @override
  State<NotepadPanel> createState() => _NotepadPanelState();
}

class _NotepadPanelState extends State<NotepadPanel> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.pad.refresh();
    // L'arbre tient déjà le clavier : « autofocus » ne le lui prendrait pas.
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _focus.requestFocus() : null);
  }

  @override
  void dispose() {
    widget.pad.save();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.onClose},
      child: Semantics(
          container: true,
          label: tr('Bloc-notes', 'Notepad'),
          child: Material(
              color: C.deep,
              elevation: 10,
              shadowColor: C.shade(.5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: C.line)),
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
                  child: ListenableBuilder(
                      listenable: widget.pad,
                      builder: (_, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(child: Text(tr('Bloc-notes', 'Notepad'), style: h3)),
                              Btn(icon: Icons.close, tip: tr('Fermer le bloc-notes', 'Close the notepad'), onTap: widget.onClose),
                            ]),
                            const SizedBox(height: 4),
                            Expanded(
                                child: TextField(
                                    controller: widget.pad.text,
                                    focusNode: _focus,
                                    expands: true,
                                    maxLines: null,
                                    textAlignVertical: TextAlignVertical.top,
                                    style: const TextStyle(height: 1.45),
                                    decoration: InputDecoration(
                                        hintText: tr('Une piste, une cote, une question à poser…', 'A lead, a call number, a question to ask…'),
                                        filled: false,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        contentPadding: const EdgeInsets.only(right: 8)))),
                            const SizedBox(height: 6),
                            Text(
                                widget.pad.failed
                                    ? tr('Non enregistré : le dossier de l’arbre refuse l’écriture.', 'Not saved: the tree’s folder cannot be written to.')
                                    : widget.pad.file == null
                                        ? tr('L’exemple ne garde pas vos notes.', 'The example does not keep your notes.')
                                        : tr('Propre à cet arbre, et jamais exporté.', 'For this tree only, and never exported.'),
                                style: small.copyWith(color: widget.pad.failed ? C.redSoft : null)),
                          ]))))));
}
