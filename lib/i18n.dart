/// Deux langues, écrites côte à côte dans le code : `tr('Naissance', 'Birth')`.
library;

bool isFrench = true;

String tr(String fr, String en) => isFrench ? fr : en;

String count(int n, String one, String many) => '$n ${n.abs() < 2 && (isFrench || n == 1) ? one : many}';

const _from = 'àáâãäåçćčèéêëěìíîïñńňòóôõöøřśšùúûüýÿźž';
const _to = 'aaaaaaccceeeeeiiiinnnoooooorssuuuuyyzz';
final _map = {for (var i = 0; i < _from.length; i++) _from.codeUnitAt(i): _to[i]};

/// Minuscules sans accents, pour comparer et chercher.
String fold(String s) {
  final out = StringBuffer();
  for (final c in s.toLowerCase().codeUnits) {
    if (c == 0x153) {
      out.write('oe');
    } else if (c == 0xE6) {
      out.write('ae');
    } else if (c == 0x2019) {
      out.write("'");
    } else {
      final r = _map[c];
      r == null ? out.writeCharCode(c) : out.write(r);
    }
  }
  return out.toString();
}
