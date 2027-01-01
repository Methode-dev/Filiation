import 'dart:convert';

import 'dart:io';

import 'package:filiation/install.dart';
import 'package:filiation/update.dart';
import 'package:flutter_test/flutter_test.dart';

String release({String tag = 'v0.2.0', String host = 'github.com', String repo = 'Methode-dev/Filiation', bool pre = false}) =>
    '{"tag_name":"$tag","draft":false,"prerelease":$pre,"html_url":"https://github.com/$repo/releases/tag/$tag","assets":['
    '{"name":"Filiation-macos.zip","digest":"sha256:abc","browser_download_url":"https://$host/$repo/releases/download/$tag/Filiation-macos.zip"},'
    '{"name":"Filiation-linux.tar.gz","browser_download_url":"https://$host/$repo/releases/download/$tag/Filiation-linux.tar.gz"}]}';

void main() {
  test('la version affichée est celle de pubspec.yaml', () => expect(File('pubspec.yaml').readAsStringSync(), contains('version: $appVersion+')));
  test('ordre des versions', () {
    expect(newer('v0.10.0', '0.9.2'), isTrue);
    expect(newer('0.1.0', '0.1.0'), isFalse);
    expect(newer('0.1.0', '0.2.0'), isFalse);
    expect(newer('n’importe quoi', '0.1.0'), isFalse);
    // Une version candidate reçoit la suivante, puis la version finale.
    expect(newer('v1.0.0', '1.0.0-rc.1'), isTrue);
    expect(newer('1.0.0-rc.10', '1.0.0-rc.9'), isTrue);
    expect(newer('1.0.0-rc.1', '1.0.0'), isFalse);
    expect(newer('1.0.0-rc.1', '0.11.0'), isTrue);
    for (final v in ['0.10.0', '0.11.0']) {
      expect(newer('v1.0.0', v), isTrue);
    }
  });
  test('Windows : le numéro écrit dans l’archive est celui que Filiation attend', () {
    final yml = File('.github/workflows/compilation.yml').readAsStringSync();
    final rule = RegExp(r"Select-String '(\^version:[^']+)' pubspec").firstMatch(yml)![1]!;
    for (final v in ['1.0.0', '1.0.0-rc.1', '0.11.0']) {
      expect(RegExp(rule).firstMatch('version: $v+23')![1], v);
    }
  });
  test('Mac : le numéro attendu est celui que Flutter écrit', () {
    for (final (v, plist) in [('1.0.0', '1.0.0'), ('1.0.0-rc.1', '1.0.0.1'), ('0.11.0', '0.11.0')]) {
      expect(Installation.plistVersion(v), plist);
    }
  });
  test('une version candidate est publiée comme provisoire', () {
    final yml = File('.github/workflows/compilation.yml').readAsStringSync();
    final rule = RegExp(r'case "\$GITHUB_REF_NAME" in .*esac').firstMatch(yml)![0]!;
    for (final (tag, flags) in [('v1.0.0-rc.1', '--prerelease --latest=false'), ('v1.0.0', ''), ('v1.0.1', '')]) {
      final r = Process.runSync('bash', ['-c', '$rule; echo "\$test"'], environment: {'GITHUB_REF_NAME': tag});
      expect('${r.stdout}'.trim(), flags, reason: tag);
    }
    expect(yml, contains(r'$files $test --verify-tag'));
  }, skip: Platform.isWindows);
  test('lecture d’une release', () {
    final r = Release.parse(release(), 'macos')!;
    expect((r.version, r.name, r.sha256), ('0.2.0', 'Filiation-macos.zip', 'abc'));
    expect(Release.parse(release(), 'windows')!.file, isNull);
    expect(Release.parse(release(pre: true), 'macos'), isNull);
    expect(Release.parse(release(host: 'exemple.net'), 'macos')!.file, isNull, reason: 'adresse étrangère au dépôt');
    expect(Release.parse(release(repo: 'Methode-dev/Autre-nom'), 'macos')!.file, isNotNull, reason: 'le dépôt peut être renommé');
    expect(Release.parse(release(repo: 'quelqu-un/Filiation'), 'macos'), isNull, reason: 'compte étranger');
    Release? noted(String body) => Release.parse(jsonEncode({...jsonDecode(release()) as Map<String, dynamic>, 'body': body}), 'macos');
    expect(noted('\r\nUn nouveau logo.\r\n\r\n## Logo\r\n\r\nDétail.')!.summary, 'Un nouveau logo.');
    expect(noted('## Logo\n\nDétail.')!.summary, isNull);
    expect(r.summary, isNull);
  });
}
