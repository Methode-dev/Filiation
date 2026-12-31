import 'dart:convert';

import 'dart:io';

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
  });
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
