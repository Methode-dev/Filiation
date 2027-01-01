/// Le réglage « réduire les animations » de l'ordinateur. Flutter ne le
/// transmet pas aux applications de bureau : on le demande au système.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('filiation/system');

/// Vrai quand l'ordinateur demande moins d'animations.
final calmed = ValueNotifier(false);

Future<void> readMotion() async {
  try {
    if (Platform.isLinux) {
      final r = await Process.run('gsettings', ['get', 'org.gnome.desktop.interface', 'enable-animations']).timeout(const Duration(seconds: 2));
      if (r.exitCode == 0) calmed.value = '${r.stdout}'.trim() == 'false';
    } else {
      calmed.value = await _channel.invokeMethod<bool>('calm') ?? false;
    }
  } on Exception {
    // Système sans ce réglage : les animations restent.
  }
}
