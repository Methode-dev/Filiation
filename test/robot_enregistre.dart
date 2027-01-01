// Lancé par safety_test.dart, qui l'arrête brutalement en plein enregistrement.
import 'dart:io';

import 'package:filiation/gedcom/store.dart';

Future<void> main(List<String> args) async {
  final text = List.filled(60000, '1 NOTE Une ligne assez longue pour occuper le disque').join('\n');
  stdout.writeln('pret');
  for (var i = 0;; i++) {
    await writeTextSafely(args.single, '0 HEAD $i\n$text\n0 TRLR $i\n');
  }
}
