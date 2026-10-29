// lib/screens/inventory/inventory_dossier.dart
//
// Gera o PDF do dossiê de verificação a partir do que o servidor devolve
// (getInventoryDossier): empresa, totais, lançamentos com dados de atividade,
// documentos com hash SHA-256, resultado da pré-validação e trilha de auditoria.
// O texto é convertido para ASCII para não depender de fontes extras.

import 'package:carbon/screens/inventory/inventory_models.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

const Map<String, String> _asciiMap = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ç': 'c', 'ñ': 'n',
  'Á': 'A', 'À': 'A', 'Â': 'A', 'Ã': 'A', 'Ä': 'A',
  'É': 'E', 'È': 'E', 'Ê': 'E', 'Ë': 'E',
  'Í': 'I', 'Ì': 'I', 'Î': 'I', 'Ï': 'I',
  'Ó': 'O', 'Ò': 'O', 'Ô': 'O', 'Õ': 'O', 'Ö': 'O',
  'Ú': 'U', 'Ù': 'U', 'Û': 'U', 'Ü': 'U',
  'Ç': 'C', 'Ñ': 'N',
  '–': '-', '—': '-', '·': '-', '“': '"', '”': '"', '‘': "'", '’': "'",
  '×': 'x', '≥': '>=', '≤': '<=', '•': '-',
};

String _a(Object? value) {
  final s = (value ?? '').toString();
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    if (_asciiMap.containsKey(ch)) {
      b.write(_asciiMap[ch]);
    } else if (r < 128) {
      b.write(ch);
    } else {
      b.write('?');
    }
  }
  return b.toString();
}

String _short(Object? h) {
  final s = _a(h);
  return s.length > 16 ? s.substring(0, 16) : s;
}

Map<String, dynamic> _m(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<dynamic> _l(Object? v) => v is List ? v : <dynamic>[];
double _d(Object? v) => v is num ? v.toDouble() : 0;

Future<void> shareInventoryDossier(Map<String, dynamic> dossier) async {
  final manifest = _m(dossier['manifest']);
  final packageHash = (dossier['packageHash'] ?? '').toString();
  final events = _l(dossier['events']).map(_m).toList();
  final company = _m(manifest['company']);
  final totals = _m(manifest['totals']);
  final validation = _m(manifest['validation']);
  final head = _m(manifest['chainHead']);
  final year = (manifest['year'] as num?)?.toInt() ?? 0;
  final decls = _l(manifest['declarations']).map(_m).toList();
  final docs = _l(manifest['documents']).map(_m).toList();
  final findings = _l(validation['findings']).map(_m).toList();

  final fmt = NumberFormat('#,##0.00', 'pt_BR');
  final fmtQty = NumberFormat('#,##0.###', 'pt_BR');
  final dateFmt = DateFormat('dd/MM/yyyy HH:mm');
  String when(Object? iso) {
    final dt = DateTime.tryParse((iso ?? '').toString());
    return dt == null ? '-' : dateFmt.format(dt.toLocal());
  }

  final mono = pw.Font.courier();

  pw.Widget cell(String t,
          {bool bold = false, double size = 8, pw.Font? font, bool right = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.all(3),
        child: pw.Text(_a(t),
            textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
            style: pw.TextStyle(
                fontSize: size,
                font: font,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      );

  pw.Widget table(List<String> head, List<List<String>> rows,
      Map<int, pw.TableColumnWidth> widths,
      {Set<int> rightCols = const {}}) {
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
      columnWidths: widths,
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.grey200),
          children: [
            for (var i = 0; i < head.length; i++)
              cell(head[i], bold: true, right: rightCols.contains(i)),
          ],
        ),
        for (final r in rows)
          pw.TableRow(children: [
            for (var i = 0; i < r.length; i++)
              cell(r[i], right: rightCols.contains(i)),
          ]),
      ],
    );
  }

  pw.Widget h2(String t) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 5),
        child: pw.Text(_a(t),
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
      );

  final children = <pw.Widget>[
    pw.Text('Dossie de verificacao do inventario de emissoes',
        style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold)),
    pw.SizedBox(height: 3),
    pw.Text(
        'Ano-base $year - gerado em ${when(manifest['generatedAtIso'])} pela plataforma B2Y Carbon',
        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
    pw.SizedBox(height: 10),
    pw.Container(
      padding: const pw.EdgeInsets.all(8),
      color: PdfColors.amber50,
      child: pw.Text(_a(manifest['disclaimer']),
          style: const pw.TextStyle(fontSize: 8.5)),
    ),
    h2('1. Empresa'),
    table(['Campo', 'Valor'], [
      ['Razao social', (company['name'] ?? '').toString()],
      ['Nome fantasia', (company['tradeName'] ?? '').toString()],
      ['CNPJ', (company['cnpj'] ?? '').toString()],
      ['Ramo de atividade', (company['businessSector'] ?? '').toString()],
    ], {0: const pw.FixedColumnWidth(110), 1: const pw.FlexColumnWidth()}),
    h2('2. Resumo (tCO2e declaradas)'),
    table(['Escopo 1', 'Escopo 2', 'Escopo 3', 'Total'], [
      [
        fmt.format(_d(totals['scope1'])),
        fmt.format(_d(totals['scope2'])),
        fmt.format(_d(totals['scope3'])),
        fmt.format(_d(totals['total'])),
      ]
    ], {
      0: const pw.FlexColumnWidth(),
      1: const pw.FlexColumnWidth(),
      2: const pw.FlexColumnWidth(),
      3: const pw.FlexColumnWidth(),
    }, rightCols: {0, 1, 2, 3}),
    if ((manifest['byFacility'] is List) &&
        (manifest['byFacility'] as List).isNotEmpty) ...[
      h2('2.1 Totais por unidade operacional (tCO2e)'),
      table(['Unidade', 'Escopo 1', 'Escopo 2', 'Escopo 3', 'Total'], [
        for (final f in (manifest['byFacility'] as List))
          [
            (f['facility'] ?? '').toString(),
            fmt.format(_d(f['scope1'])),
            fmt.format(_d(f['scope2'])),
            fmt.format(_d(f['scope3'])),
            fmt.format(_d(f['total'])),
          ]
      ], {
        0: const pw.FlexColumnWidth(2),
        1: const pw.FlexColumnWidth(),
        2: const pw.FlexColumnWidth(),
        3: const pw.FlexColumnWidth(),
        4: const pw.FlexColumnWidth(),
      }, rightCols: {1, 2, 3, 4}),
    ],
    h2('3. Lancamentos e dados de atividade'),
    table(
      ['Esc.', 'Categoria', 'tCO2e', 'Metodo', 'Atividade x fator', 'Fonte do fator / obs.'],
      decls.map((d) {
        final qty = d['activityQty'];
        final factor = d['factor'];
        final activity = (qty is num && factor is num)
            ? '${fmtQty.format(qty)} ${d['activityUnit'] ?? ''} x ${fmtQty.format(factor)}'
            : 'nao informado';
        final ver = d['verification'] == 'third_party'
            ? 'verificado por ${d['verifier']} (informado pela empresa)'
            : 'sem verificacao externa';
        final notes = (d['notes'] ?? '').toString();
        return [
          '${d['scope']}',
          '${InventoryCatalog.labelOf((d['category'] ?? '').toString())}${(d['facility'] ?? '').toString().isEmpty ? '' : '\n${d['facility']}'}',
          fmt.format(_d(d['tco2e'])),
          '${kMethodLabels[d['method']] ?? d['method']}\n$ver',
          activity,
          '${d['factorSource'] ?? ''}${notes.isEmpty ? '' : '\n$notes'}',
        ];
      }).toList(),
      {
        0: const pw.FixedColumnWidth(26),
        1: const pw.FlexColumnWidth(2.2),
        2: const pw.FixedColumnWidth(48),
        3: const pw.FlexColumnWidth(2),
        4: const pw.FlexColumnWidth(1.6),
        5: const pw.FlexColumnWidth(2),
      },
      rightCols: {2},
    ),
    h2('4. Documentos de evidencia (hash SHA-256)'),
  ];

  if (docs.isEmpty) {
    children.add(pw.Text('Nenhum documento enviado.',
        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)));
  } else {
    for (final d in docs) {
      final linked = decls.where((x) => x['id'] == d['declarationId']).toList();
      final link = linked.isEmpty
          ? 'material de apoio'
          : InventoryCatalog.labelOf((linked.first['category'] ?? '').toString());
      children.add(pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 6),
        padding: const pw.EdgeInsets.all(5),
        decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.grey400, width: 0.4)),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
                _a('${d['fileName']} - ${kDocTypeLabels[d['docType']] ?? d['docType']} - ${formatBytes((d['size'] as num?)?.toInt() ?? 0)} - enviado em ${when(d['uploadedAtIso'])}'),
                style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
            pw.Text(_a('Vinculado a: $link'),
                style: const pw.TextStyle(fontSize: 8)),
            pw.Text('SHA-256: ${_a(d['sha256'])}',
                style: pw.TextStyle(fontSize: 6.8, font: mono)),
          ],
        ),
      ));
    }
  }

  children.add(h2('5. Pre-validacao automatica da plataforma'));
  children.add(pw.Text(
      'Erros: ${validation['errors'] ?? 0}   Avisos: ${validation['warnings'] ?? 0}   Informacoes: ${validation['infos'] ?? 0}',
      style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)));
  children.add(pw.SizedBox(height: 4));
  if (findings.isEmpty) {
    children.add(pw.Text('Nenhum apontamento.',
        style: const pw.TextStyle(fontSize: 9)));
  } else {
    for (final f in findings) {
      final sev = f['severity'] == 'error'
          ? 'ERRO'
          : f['severity'] == 'warning'
              ? 'AVISO'
              : 'INFO';
      children.add(pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.Text(_a('[$sev ${f['code']}] ${f['message']}'),
            style: const pw.TextStyle(fontSize: 8.5)),
      ));
    }
  }

  children.add(h2('6. Trilha de auditoria (eventos do ano)'));
  if (events.isEmpty) {
    children.add(pw.Text('Sem eventos.', style: const pw.TextStyle(fontSize: 9)));
  } else {
    children.add(table(
      ['#', 'Data e hora', 'Evento', 'Hash (inicio)'],
      events
          .map((e) => [
                '${e['seq']}',
                when(e['atIso']),
                '${kEventLabels[e['type']] ?? e['type']}: ${e['summary'] ?? ''}',
                _short(e['hash']),
              ])
          .toList(),
      {
        0: const pw.FixedColumnWidth(28),
        1: const pw.FixedColumnWidth(78),
        2: const pw.FlexColumnWidth(),
        3: const pw.FixedColumnWidth(88),
      },
    ));
  }

  children.add(h2('7. Integridade do dossie'));
  children.add(pw.Text(
      'Cada evento da trilha guarda o hash do anterior (cadeia encadeada), gerada no servidor. O hash do pacote abaixo identifica o conteudo deste dossie (empresa, lancamentos e documentos); se qualquer dado mudar, o hash muda.',
      style: const pw.TextStyle(fontSize: 8.5)));
  children.add(pw.SizedBox(height: 4));
  children.add(pw.Text('Hash do pacote: ${_a(packageHash)}',
      style: pw.TextStyle(fontSize: 7.5, font: mono)));
  children.add(pw.Text(
      'Ultimo evento da cadeia no momento da geracao: #${head['seq'] ?? 0}  ${_a(head['hash'])}',
      style: pw.TextStyle(fontSize: 7.5, font: mono)));
  children.add(pw.SizedBox(height: 14));
  children.add(pw.Text(
      'Este documento nao e parecer de verificacao nem certificado. Ele reune os dados declarados e as evidencias para analise de um organismo de verificacao independente.',
      style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)));

  final doc = pw.Document();
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(30),
    footer: (ctx) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text('B2Y Carbon - dossie $year - pagina ${ctx.pageNumber}/${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600)),
    ),
    build: (ctx) => children,
  ));

  final name = _a(company['name'] ?? 'empresa')
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  await Printing.sharePdf(
    bytes: await doc.save(),
    filename: 'dossie-inventario-$year-$name.pdf',
  );
}
