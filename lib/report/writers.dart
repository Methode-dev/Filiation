/// Mise en page des rapports : PDF, Word, page web, Markdown, texte, tableur.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../gedcom/date.dart';
import '../gedcom/node.dart';
import '../i18n.dart';
import '../model/line.dart';
import '../model/proof.dart' show proofParentTag, proofTag;
import '../model/tree.dart';
import '../model/witness.dart';
import 'report.dart';

enum ReportFormat { pdf, docx, html, md, txt, csv }

extension FormatInfo on ReportFormat {
  String get label => switch (this) {
        ReportFormat.pdf => 'PDF',
        ReportFormat.docx => 'Word',
        ReportFormat.html => tr('Page web', 'Web page'),
        ReportFormat.md => 'Markdown',
        ReportFormat.txt => tr('Texte', 'Text'),
        ReportFormat.csv => tr('Tableur (CSV)', 'Spreadsheet (CSV)'),
      };
}

Future<Uint8List> writeReport(Report r, ReportFormat f) async {
  switch (f) {
    case ReportFormat.pdf:
      final fonts = [
        for (final n in ['AlegreyaSans-Regular', 'AlegreyaSans-Bold', 'AlfaSlabOne']) (await rootBundle.load('assets/fonts/$n.ttf')).buffer.asUint8List()
      ];
      final fr = isFrench;
      return Isolate.run(() {
        isFrench = fr;
        return _pdf(r, fonts);
      });
    case ReportFormat.docx:
      return Isolate.run(() => _docx(r));
    case ReportFormat.html:
      return _utf(_html(r));
    case ReportFormat.md:
      return _utf(_md(r));
    case ReportFormat.txt:
      return _utf(_txt(r));
    case ReportFormat.csv:
      return _utf('\uFEFF${_csv(r)}');
  }
}

Uint8List _utf(String s) => Uint8List.fromList(utf8.encode(s));

// ----------------------------------------------------------------------- PDF

Future<Uint8List> _pdf(Report r, List<Uint8List> fonts) async {
  final f = [for (final b in fonts) pw.Font.ttf(ByteData.sublistView(b))];
  final doc = pw.Document(title: r.title, creator: 'Filiation');
  const ink = PdfColor.fromInt(0xFF1A1C1C), dim = PdfColor.fromInt(0xFF5A605D), red = PdfColor.fromInt(0xFFB3200F), rule = PdfColor.fromInt(0xFFCFCBBE);
  final wide = r.blocks.any((b) => b is Grid && b.head.length > 5);

  List<pw.Widget> body() => [
        pw.Text(r.title, style: pw.TextStyle(font: f[2], fontSize: 25, color: ink)),
        if (r.subtitle.isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.only(top: 4), child: pw.Text(r.subtitle, style: const pw.TextStyle(fontSize: 12, color: dim))),
        pw.Container(margin: const pw.EdgeInsets.only(top: 12, bottom: 12), height: 2, width: 46, color: red),
        for (final b in r.blocks)
          switch (b) {
            Heading() => pw.Padding(
                padding: pw.EdgeInsets.only(top: b.level == 1 ? 16 : 11, bottom: 4),
                child: pw.Text(b.text, style: pw.TextStyle(font: b.level == 1 ? f[2] : f[1], fontSize: b.level == 1 ? 15 : 12.5, color: ink))),
            Para() => pw.Padding(
                padding: pw.EdgeInsets.only(left: 15.0 * b.indent, bottom: 3),
                child: pw.RichText(
                    text: pw.TextSpan(children: [
                  for (final s in b.spans)
                    pw.TextSpan(text: s.text, style: pw.TextStyle(font: s.bold ? f[1] : f[0], fontSize: b.small ? 9 : 10.5, lineSpacing: 1.6, color: b.small || s.italic ? dim : ink))
                ]))),
            Grid() => pw.TableHelper.fromTextArray(
                headers: b.head,
                data: b.rows,
                border: null,
                headerAlignment: pw.Alignment.centerLeft,
                cellAlignment: pw.Alignment.topLeft,
                headerStyle: pw.TextStyle(font: f[1], fontSize: 9.5, color: ink),
                cellStyle: pw.TextStyle(font: f[0], fontSize: 9, color: ink),
                headerDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: ink, width: 1))),
                rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: rule, width: .5))),
                cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3.5),
                columnWidths: {for (var i = 0; i < b.widths.length; i++) i: pw.FlexColumnWidth(b.widths[i].toDouble())}),
            Picture() => _picture(b, dim),
          }
      ];

  doc.addPage(pw.MultiPage(
      maxPages: 5000,
      pageTheme: pw.PageTheme(
          pageFormat: wide ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(50, 48, 50, 44),
          theme: pw.ThemeData.withFont(base: f[0], bold: f[1], italic: f[0], boldItalic: f[1])),
      footer: (c) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 10),
          child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text(r.title, style: const pw.TextStyle(fontSize: 8, color: dim)),
            pw.Text('${c.pageNumber} / ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: dim))
          ])),
      build: (_) => body()));
  return doc.save();
}

pw.Widget _picture(Picture b, PdfColor dim) {
  try {
    final img = pw.MemoryImage(File(b.path).readAsBytesSync());
    return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 8),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Container(constraints: pw.BoxConstraints(maxHeight: b.large ? 560 : 190, maxWidth: b.large ? 495 : 240), child: pw.Image(img, fit: pw.BoxFit.contain)),
          pw.Text(b.caption, style: pw.TextStyle(fontSize: 8.5, color: dim))
        ]));
  } catch (_) {
    if (b.large) return pw.Text(tr('${b.caption} : image illisible', '${b.caption}: unreadable image'), style: pw.TextStyle(fontSize: 8.5, color: dim));
    return pw.SizedBox();
  }
}

/// Une image pleine page, à la taille du papier choisi.
Future<Uint8List> posterPdf(Uint8List rgba, int w, int h, double longSideMm) => Isolate.run(() {
      final k = longSideMm * PdfPageFormat.mm / (w > h ? w : h);
      final doc = pw.Document(creator: 'Filiation');
      doc.addPage(pw.Page(
          pageFormat: PdfPageFormat(w * k, h * k),
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.RawImage(bytes: rgba, width: w, height: h), width: w * k, height: h * k, fit: pw.BoxFit.fill)));
      return doc.save();
    });

// ---------------------------------------------------------------------- Word

String _x(String s) => s
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

Uint8List _docx(Report r) {
  final body = StringBuffer(), rels = StringBuffer();
  final zip = Archive();
  void put(String name, List<int> data) => zip.addFile(ArchiveFile(name, data.length, data));
  String run(Span s, {bool small = false}) {
    final p = '${s.bold ? '<w:b/>' : ''}${s.italic ? '<w:i/>' : ''}${small ? '<w:color w:val="5A605D"/><w:sz w:val="18"/>' : ''}';
    final lines = s.text.split('\n').map((l) => '<w:t xml:space="preserve">${_x(l)}</w:t>').join('<w:br/>');
    return '<w:r>${p.isEmpty ? '' : '<w:rPr>$p</w:rPr>'}$lines</w:r>';
  }

  void para(String style, String runs, {int indent = 0}) => body.write(
      '<w:p><w:pPr>${style.isEmpty ? '' : '<w:pStyle w:val="$style"/>'}${indent > 0 ? '<w:ind w:left="${indent * 340}"/>' : ''}</w:pPr>$runs</w:p>');

  para('Title', run(Span(r.title)));
  if (r.subtitle.isNotEmpty) para('Subtitle', run(Span(r.subtitle)));
  var pic = 0;
  for (final b in r.blocks) {
    switch (b) {
      case Heading():
        para('Heading${b.level}', run(Span(b.text)));
      case Para():
        para('', b.spans.map((s) => run(s, small: b.small)).join(), indent: b.indent);
      case Grid():
        final total = b.widths.fold(0, (a, w) => a + w);
        String cell(String t, int i, bool head) =>
            '<w:tc><w:tcPr><w:tcW w:w="${b.widths[i] * 9600 ~/ total}" w:type="dxa"/></w:tcPr><w:p>${run(Span(t, bold: head))}</w:p></w:tc>';
        body.write('<w:tbl><w:tblPr><w:tblW w:w="9600" w:type="dxa"/><w:tblBorders><w:top w:val="single" w:sz="8" w:color="1A1C1C"/><w:bottom w:val="single" w:sz="4" w:color="CFCBBE"/><w:insideH w:val="single" w:sz="4" w:color="CFCBBE"/></w:tblBorders></w:tblPr><w:tblGrid>');
        for (final w in b.widths) {
          body.write('<w:gridCol w:w="${w * 9600 ~/ total}"/>');
        }
        body.write('</w:tblGrid><w:tr><w:trPr><w:tblHeader/></w:trPr>');
        for (var i = 0; i < b.head.length; i++) {
          body.write(cell(b.head[i], i, true));
        }
        body.write('</w:tr>');
        for (final row in b.rows) {
          body.write('<w:tr>');
          for (var i = 0; i < row.length; i++) {
            body.write(cell(row[i], i, false));
          }
          body.write('</w:tr>');
        }
        body.write('</w:tbl><w:p/>');
      case Picture():
        final ext = b.path.split('.').last.toLowerCase();
        if (!{'jpg', 'jpeg', 'png'}.contains(ext) || !File(b.path).existsSync()) continue;
        final data = File(b.path).readAsBytesSync();
        final size = imageSize(data);
        if (size == null) continue;
        pic++;
        put('word/media/image$pic.$ext', data);
        rels.write('<Relationship Id="img$pic" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/image$pic.$ext"/>');
        final k = 2300000 / (size.$1 > size.$2 ? size.$1 : size.$2);
        final cx = (size.$1 * k).round(), cy = (size.$2 * k).round();
        para('', '<w:r><w:drawing><wp:inline><wp:extent cx="$cx" cy="$cy"/><wp:docPr id="$pic" name="Image $pic" descr="${_x(b.caption)}"/><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="$pic" name="Image $pic"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="img$pic"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>');
        para('', run(Span(b.caption), small: true));
    }
  }
  String style(String id, String name, int size, {bool bold = true, String color = '1A1C1C', int before = 240, int? outline}) =>
      '<w:style w:type="paragraph" w:styleId="$id"><w:name w:val="$name"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="$before" w:after="80"/>${outline == null ? '' : '<w:outlineLvl w:val="$outline"/>'}</w:pPr><w:rPr>${bold ? '<w:b/>' : ''}<w:color w:val="$color"/><w:sz w:val="$size"/></w:rPr></w:style>';
  const head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  const w = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"';
  put('[Content_Types].xml', _utf('$head<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="jpg" ContentType="image/jpeg"/><Default Extension="jpeg" ContentType="image/jpeg"/><Default Extension="png" ContentType="image/png"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/></Types>'));
  put('_rels/.rels', _utf('$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="r1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'));
  put('word/_rels/document.xml.rels', _utf('$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="st" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>$rels</Relationships>'));
  put('word/styles.xml', _utf('$head<w:styles $w><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri"/><w:sz w:val="21"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="60"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>${style('Title', 'Title', 48, before: 0)}${style('Subtitle', 'Subtitle', 24, bold: false, color: '5A605D', before: 0)}${style('Heading1', 'heading 1', 30, outline: 0, before: 320)}${style('Heading2', 'heading 2', 24, outline: 1)}</w:styles>'));
  put('word/document.xml', _utf('$head<w:document $w xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>$body<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="600" w:footer="600" w:gutter="0"/></w:sectPr></w:body></w:document>'));
  return Uint8List.fromList(ZipEncoder().encode(zip));
}

/// Dimensions d'un PNG ou d'un JPEG, lues dans l'en-tête.
(int, int)? imageSize(Uint8List b) {
  final d = ByteData.sublistView(b);
  if (b.length > 24 && b[0] == 0x89 && b[1] == 0x50) return (d.getUint32(16), d.getUint32(20));
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
  for (var i = 2; i + 9 < b.length;) {
    if (b[i] != 0xFF) return null;
    final m = b[i + 1];
    if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) return (d.getUint16(i + 7), d.getUint16(i + 5));
    i += 2 + d.getUint16(i + 2);
  }
  return null;
}

// ----------------------------------------------------------- formats en texte

String _html(Report r) {
  final b = StringBuffer();
  String t(String s) => _x(s).replaceAll('\n', '<br>');
  for (final k in r.blocks) {
    switch (k) {
      case Heading():
        b.writeln('<h${k.level + 1}>${t(k.text)}</h${k.level + 1}>');
      case Para():
        final s = k.spans.map((s) => s.bold ? '<b>${t(s.text)}</b>' : s.italic ? '<i>${t(s.text)}</i>' : t(s.text)).join();
        b.writeln('<p${k.small ? ' class="s"' : ''}${k.indent > 0 ? ' style="margin-left:${k.indent * 1.4}em"' : ''}>$s</p>');
      case Grid():
        b.writeln('<div class="t"><table><thead><tr>${k.head.map((h) => '<th>${t(h)}</th>').join()}</tr></thead><tbody>');
        for (final row in k.rows) {
          b.writeln('<tr>${row.map((c) => '<td>${t(c)}</td>').join()}</tr>');
        }
        b.writeln('</tbody></table></div>');
      case Picture():
        final f = File(k.path);
        if (!f.existsSync()) continue;
        final ext = k.path.split('.').last.toLowerCase().replaceFirst('jpg', 'jpeg');
        b.writeln('<figure><img alt="${t(k.caption)}" src="data:image/$ext;base64,${base64Encode(f.readAsBytesSync())}"><figcaption>${t(k.caption)}</figcaption></figure>');
    }
  }
  return '<!DOCTYPE html>\n<html lang="${isFrench ? 'fr' : 'en'}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${t(r.title)}</title>'
      '<style>body{font:17px/1.5 "Alegreya Sans",Optima,Candara,sans-serif;max-width:50rem;margin:3rem auto;padding:0 1.2rem;color:#1a1c1c;background:#f6f4ec}'
      'h1{font-size:2.1rem;line-height:1.1;margin:0}h1+p{color:#5a605d;margin:.4rem 0 2rem}h2{margin:2.2rem 0 .5rem}h3{margin:1.5rem 0 .3rem}p{margin:.25rem 0}.s,i,figcaption{color:#5a605d;font-size:.9em}'
      '.t{overflow-x:auto}table{border-collapse:collapse;width:100%;font-size:.92em}th,td{text-align:left;vertical-align:top;padding:.4em .6em .4em 0;border-bottom:1px solid #cfcbbe}th{border-color:#1a1c1c}'
      'figure{margin:1rem 0}img{max-width:15rem;max-height:18rem}@media print{body{margin:0;background:none;max-width:none}}</style></head><body>'
      '<h1>${t(r.title)}</h1><p>${t(r.subtitle)}</p>\n$b</body></html>';
}

String _md(Report r) {
  final b = StringBuffer('# ${r.title}\n\n${r.subtitle}\n\n');
  String e(String s) => s.replaceAll('|', '\\|').replaceAll('*', '\\*').replaceAll('\n', ' ');
  for (final k in r.blocks) {
    switch (k) {
      case Heading():
        b.write('\n${'#' * (k.level + 1)} ${k.text}\n\n');
      case Para():
        final s = k.spans.map((s) {
          if (!s.bold && !s.italic) return e(s.text);
          final m = s.bold ? '**' : '*', core = e(s.text).trim();
          return core.isEmpty ? s.text : s.text.replaceFirst(s.text.trim(), '$m$core$m');
        }).join();
        b.write(k.indent == 0 ? '$s\n\n' : '${'  ' * (k.indent - 1)}- $s\n');
      case Grid():
        b.write('\n| ${k.head.map(e).join(' | ')} |\n|${' --- |' * k.head.length}\n');
        for (final row in k.rows) {
          b.write('| ${row.map(e).join(' | ')} |\n');
        }
        b.write('\n');
      case Picture():
        b.write('![${e(k.caption)}](<${k.path}>)\n\n');
    }
  }
  return b.toString();
}

String _txt(Report r) {
  final b = StringBuffer('${r.title}\r\n${'=' * r.title.length}\r\n${r.subtitle}\r\n\r\n');
  for (final k in r.blocks) {
    switch (k) {
      case Heading():
        b.write('\r\n${k.level == 1 ? k.text.toUpperCase() : k.text}\r\n\r\n');
      case Para():
        b.write('${'   ' * k.indent}${k.plain.replaceAll('\n', '\r\n${'   ' * k.indent}')}\r\n');
      case Grid():
        for (final row in k.rows) {
          b.write('${row.where((c) => c.isNotEmpty).join(', ')}\r\n');
        }
      case Picture():
    }
  }
  return b.toString();
}

/// Les personnes choisies, une par ligne, pour un tableur.
Report peopleTable(Iterable<Person> who, Map<Person, BigInt> sosa, {required bool hideLiving}) {
  String all(Iterable<String?> l) => l.nonNulls.where((s) => s.isNotEmpty).join(', ');
  String when(GedDate? d) => d?.label ?? '';
  String named(Person p) => hideLiving && p.maybeLiving ? tr('En vie', 'Living') : p.name;
  return Report(tr('Personnes', 'People'), '', [
    Grid([
      tr('Nom', 'Surname'), tr('Prénoms', 'Given names'), tr('Sexe', 'Sex'), 'Sosa', tr('Naissance', 'Birth'), tr('Lieu de naissance', 'Birthplace'), //
      tr('Conjoints', 'Partners'), tr('Mariages', 'Marriages'), tr('Décès', 'Death'), tr('Lieu de décès', 'Place of death'), tr('Professions', 'Occupations'), tr('Père', 'Father'), tr('Mère', 'Mother'), tr('Référence', 'Reference')
    ], [
      for (final p in who)
        if (hideLiving && p.maybeLiving)
          [p.surname, tr('En vie', 'Living'), p.sex == 'U' ? '' : p.sex, '${sosa[p] ?? ''}', '', '', '', '', '', '', '', '', '', p.ref]
        else
          [
            p.surname, p.given, p.sex == 'U' ? '' : p.sex, '${sosa[p] ?? ''}', when(p.birthDate), p.birthPlace ?? '', //
            all(p.partners.map(named)),
            all(p.families.where((f) => !hideLiving || !f.partners.any((x) => x.maybeLiving)).map((f) => all([f.marriage?.date?.label, f.marriage?.place]))),
            when(p.deathDate), (p.death ?? p.burial)?.place ?? '', all(p.occupations), p.father == null ? '' : named(p.father!), p.mother == null ? '' : named(p.mother!), p.ref
          ]
    ], const [])
  ]);
}

String _csv(Report r) {
  // Le point-virgule est ce qu'attend un tableur réglé en français.
  final sep = isFrench ? ';' : ',';
  String q(String s) {
    // Un texte qui commence comme une formule serait exécuté par le tableur.
    final v = RegExp(r'^[=+\-@]').hasMatch(s) ? "'$s" : s;
    return v.contains(RegExp('["\n$sep]')) ? '"${v.replaceAll('"', '""')}"' : v;
  }

  return [
    for (final g in r.blocks.whereType<Grid>()) [g.head, ...g.rows].map((row) => row.map(q).join(sep)).join('\r\n')
  ].join('\r\n\r\n');
}

// -------------------------------------------------------------------- GEDCOM

/// Une copie de l'arbre réduite à [keep], où les personnes de [mask] ne
/// gardent que leur nom de famille et leurs liens.
FamilyTree partialTree(FamilyTree t, Set<Person> keep, Set<Person> mask) {
  final kept = {for (final p in keep) p.id}, masked = {for (final p in mask) p.id};
  final gone = {for (final id in t.persons.keys) if (!kept.contains(id)) id};
  final out = <GedNode>[];
  for (final r in t.roots) {
    if (r.tag == 'INDI') {
      if (!kept.contains(r.xref)) continue;
      final n = GedNode('INDI', xref: r.xref);
      if (masked.contains(r.xref)) {
        final p = t.persons[r.xref]!;
        n.add('NAME', TreeEdit.nameValue(tr('En vie', 'Living'), p.surname));
        n.children.addAll(r.children.where((c) => {'SEX', 'FAMC', 'FAMS'}.contains(c.tag)).map((c) => GedNode(c.tag, value: c.value)));
      } else {
        n.children.addAll(r.children.map((c) => c.clone()));
      }
      out.add(n);
    } else if (r.tag == 'FAM') {
      final f = t.families[r.xref]!;
      final n = r.clone();
      n.children.removeWhere((c) => {'HUSB', 'WIFE', 'CHIL'}.contains(c.tag) && gone.contains(c.pointer));
      if (n.children.where((c) => {'HUSB', 'WIFE', 'CHIL'}.contains(c.tag)).length < 2) {
        gone.add(r.xref!);
        continue;
      }
      // Une adoption ne se lit pas à côté d'une personne masquée.
      for (final c in n.children) {
        if (c.tag == 'CHIL' && masked.contains(c.pointer)) c.children.clear();
      }
      if (f.partners.any((p) => masked.contains(p.id))) {
        n.children.removeWhere((c) => !{'HUSB', 'WIFE', 'CHIL'}.contains(c.tag));
      }
      out.add(n);
    } else {
      out.add(r.clone());
    }
  }
  // Une fiche de lignée ne part qu'avec son ancêtre, et jamais pour un vivant.
  out.removeWhere((r) => r.tag == lineTag && (!kept.contains(r.child(headTag)?.pointer) || masked.contains(r.child(headTag)?.pointer)));
  // Retire les liens vers ce qui n'est plus là, puis les fiches orphelines.
  final v7 = isVersion7(t.roots);
  void strip(GedNode n) {
    for (final c in n.children) {
      // Un témoin hors du choix reste nommé dans l'acte, sauf s'il peut être en vie.
      final p = isWitness(c) && gone.contains(c.pointer) ? t.persons[c.pointer] : null;
      if (p != null && !p.maybeLiving) writeWho(c, name: p.name, v7: v7);
    }
    n.children.removeWhere((c) => gone.contains(c.pointer));
    // Une preuve cite le parent par son nom : elle ne part pas sans lui.
    n.children.removeWhere((c) => c.tag == proofTag && (gone.contains(c.child(proofParentTag)?.pointer) || masked.contains(c.child(proofParentTag)?.pointer)));
    n.children.forEach(strip);
  }

  out.forEach(strip);
  if (mask.isNotEmpty) {
    for (final r in out) {
      final Rec? owner = t.persons[r.xref] ?? t.families[r.xref];
      if (owner == null) continue;
      bool secret(GedNode n, Event? e) {
        final w = Witness.read(t, n);
        return w != null && w.person == null && witnessMaybeLiving(t, w, owner, e);
      }

      r.children.removeWhere((c) => secret(c, null));
      for (final c in r.children) {
        if (eventTags.containsKey(c.tag)) c.children.removeWhere((x) => secret(x, Event(c, owner.id, 0)));
      }
    }
  }
  final used = <String>{};
  void see(GedNode n) {
    if (n.pointer != null) used.add(n.pointer!);
    n.children.forEach(see);
  }

  out.forEach(see);
  out.removeWhere((r) => {'OBJE', 'NOTE', 'SNOTE', 'SOUR'}.contains(r.tag) && !used.contains(r.xref));
  return FamilyTree(out);
}
