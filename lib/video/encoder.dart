/// Écrit un MP4 avec ce que le système fournit : rien n'est téléchargé.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../i18n.dart';

class VideoFailure implements Exception {
  final String message;
  const VideoFailure(this.message);
  @override
  String toString() => message;
}

abstract class VideoEncoder {
  Future<void> start(String path, int width, int height, int fps);

  /// Une image, quatre octets par point, de haut en bas.
  Future<void> add(Uint8List rgba);
  Future<void> finish();
  Future<void> cancel();

  static VideoEncoder forSystem() => Platform.isLinux ? FfmpegEncoder() : SystemEncoder();
}

/// AVAssetWriter sous macOS, Media Foundation sous Windows.
class SystemEncoder implements VideoEncoder {
  static const _channel = MethodChannel('filiation/video');
  Future<void> _call(String name, [Object? args]) async {
    try {
      await _channel.invokeMethod<void>(name, args);
    } on PlatformException catch (e) {
      throw VideoFailure(e.code == 'absent'
          ? tr('Cette édition de Windows n’a pas les fonctions multimédias. Ajoutez le « Media Feature Pack » dans les fonctionnalités facultatives de Windows, puis recommencez.',
              'This edition of Windows has no media features. Add the “Media Feature Pack” in the optional features of Windows, then try again.')
          : tr('L’encodeur vidéo du système a refusé : ${e.message}', 'The system’s video encoder refused: ${e.message}'));
    } on MissingPluginException {
      throw VideoFailure(tr('L’encodeur vidéo est absent de cette version de Filiation.', 'This version of Filiation has no video encoder.'));
    }
  }

  @override
  Future<void> start(String path, int width, int height, int fps) => _call('start', {'path': path, 'width': width, 'height': height, 'fps': fps});
  @override
  Future<void> add(Uint8List rgba) => _call('frame', rgba);
  @override
  Future<void> finish() => _call('finish');
  @override
  Future<void> cancel() => _call('cancel');
}

/// Sous Linux, le programme ffmpeg installé sur l'ordinateur.
class FfmpegEncoder implements VideoEncoder {
  final String program;
  FfmpegEncoder([this.program = 'ffmpeg']);
  Process? _run;
  final _errors = StringBuffer();
  Object? _broken;

  @override
  Future<void> start(String path, int width, int height, int fps) async {
    final ProcessResult known;
    try {
      known = await Process.run(program, ['-hide_banner', '-encoders']);
    } on ProcessException {
      throw VideoFailure(tr('L’export vidéo demande le programme ffmpeg. Installez-le depuis la logithèque de votre système, puis recommencez.', 'Video export needs the ffmpeg program. Install it from your system’s software centre, then try again.'));
    }
    final h264 = '${known.stdout}'.contains(' libx264 ');
    final run = _run = await Process.start(program, [
      '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', '${width}x$height', '-r', '$fps', '-i', '-', //
      '-vf', 'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p', '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709',
      ...h264 ? ['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18'] : ['-c:v', 'mpeg4', '-q:v', '3'],
      '-movflags', '+faststart', path,
    ]);
    unawaited(run.stdout.drain<void>());
    run.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen(_errors.write);
    // Un arrêt de ffmpeg se voit à l'écriture suivante.
    unawaited(run.stdin.done.then((_) {}, onError: (Object e) => _broken = e));
  }

  VideoFailure get _failure => VideoFailure(tr('ffmpeg s’est arrêté : ${_errors.toString().trim()}', 'ffmpeg stopped: ${_errors.toString().trim()}'));

  @override
  Future<void> add(Uint8List rgba) async {
    final run = _run;
    if (run == null || _broken != null) throw _failure;
    try {
      run.stdin.add(rgba);
      await run.stdin.flush();
    } catch (_) {
      throw _failure;
    }
  }

  @override
  Future<void> finish() async {
    final run = _run!;
    try {
      await run.stdin.close();
    } catch (_) {
      // Le code de sortie dira ce qu'il en est.
    }
    final code = await run.exitCode;
    _run = null;
    if (code != 0) throw _failure;
  }

  @override
  Future<void> cancel() async {
    final run = _run;
    _run = null;
    if (run == null) return;
    run.kill(ProcessSignal.sigkill);
    await run.exitCode;
  }
}
