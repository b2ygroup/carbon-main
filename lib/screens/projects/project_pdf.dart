// lib/screens/projects/project_pdf.dart
//
// Pasta de entrega do projeto em PDF: resumo, checklist por etapa, índice de documentos com
// SHA-256 e a trilha de ações. É o que se entrega ao validador (VVB), ao registro, ao banco
// ou ao comprador junto com os arquivos. Só texto Latin-1 (a fonte padrão do PDF não tem
// acentos fora dele nem subscritos): por isso "CO2" e a remoção de alguns símbolos.

import 'package:carbon/screens/projects/project_service.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

const String _from = 'áàâãäéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ';
const String _to = 'aaaaaeeeeiiiiooooouuuucnAAAAAEEEEIIIIOOOOOUUUUCN';

/// Texto seguro para a fonte padrão do PDF.
String _a(dynamic v) {
  final s = (v ?? '').toString();
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final i = _from.indexOf(ch);
    if (i >= 0) {
      b.write(_to[i]);
    } else if (r == 0x2082) {
      b.write('2');
    } else if (r == 0x2026) {
      b.write('...');
    } else if (r == 0x2013 || r == 0x2014) {
      b.write('-');
    } else if (r == 0x2018 || r == 0x2019) {
      b.write("'");
    } else if (r == 0x201C || r == 0x201D) {
      b.write('"');
    } else if (r == 0x2192) {
      b.write('->');
    } else if (r == 10 || r == 13) {
      b.write(' ');
    } else if (r >= 32 && r < 127) {
      b.write(ch);
    }
  }
  return b.toString();
}

pw.Widget _h(String t) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
      child: pw.Text(_a(t), style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
    );

pw.Widget _kv(String k, String v) {
  if (v.trim().isEmpty) return pw.SizedBox();
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(width: 120, child: pw.Text(_a(k), style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700))),
        pw.Expanded(child: pw.Text(_a(v), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold))),
      ],
    ),
  );
}

Future<void> shareProjectPackage(Map<String, dynamic> pack) async {
  final pj = _asMap(pack['project']);
  final items = (pack['items'] as List? ?? const <dynamic>[])
      .whereType<Map>()
      .map((m) => PrjItem.fromMap((m['id'] ?? '').toString(), Map<String, dynamic>.from(m)))
      .toList();
  final docs = (pack['documents'] as List? ?? const <dynamic>[]).whereType<Map>().toList();
  final events = (pack['events'] as List? ?? const <dynamic>[]).whereType<Map>().toList();
  final trail = _asMap(pack['trail']);
  final stages = (pj['stages'] as List? ?? const <dynamic>[])
      .whereType<Map>()
      .map((s) => PrjStage((s['id'] ?? '').toString(), (s['label'] ?? '').toString()))
      .toList();
  final df = DateFormat('dd/MM/yyyy HH:mm');
  String ts(dynamic ms) {
    final n = (ms is num) ? ms.toInt() : 0;
    return n <= 0 ? '' : df.format(DateTime.fromMillisecondsSinceEpoch(n));
  }

  final kind = prjKind((pj['kind'] ?? '').toString());
  final role = prjRole((pj['role'] ?? '').toString());
  final name = (pj['name'] ?? 'Projeto').toString();
  final doneCount = items.where((i) => i.done).length;
  final nf = NumberFormat('#,##0', 'pt_BR');

  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('B2Y Carbon - Pasta do projeto - pagina ${c.pageNumber}/${c.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
      ),
      build: (c) => [
        pw.Text('Pasta do projeto de carbono',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text(_a(name), style: const pw.TextStyle(fontSize: 13)),
        pw.Text('Gerada em ${ts(pack['generatedMs'])}',
            style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700)),
        _h('Dados do projeto'),
        _kv('Tipo', kind.title),
        _kv('Papel de quem organiza', role.title),
        _kv('Padrao', (pj['standard'] ?? '').toString()),
        _kv('Local', (pj['location'] ?? '').toString()),
        _kv('Titular', (pj['holderName'] ?? '').toString()),
        _kv('Contraparte', (pj['counterpart'] ?? '').toString()),
        if (pj['areaHa'] is num) _kv('Area', '${nf.format(pj['areaHa'])} ha'),
        if (pj['estimatedTco2e'] is num) _kv('Estimativa', '${nf.format(pj['estimatedTco2e'])} tCO2e por ano'),
        _kv('Situacao', '$doneCount de ${items.length} itens prontos (${pj['progress'] ?? 0}%)'),
        _kv('Etapa atual', stages.where((s) => s.id == (pj['stage'] ?? '')).map((s) => s.label).join()),
        for (final s in stages) ...[
          _h(s.label),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellAlignment: pw.Alignment.centerLeft,
            columnWidths: <int, pw.TableColumnWidth>{
              0: const pw.FlexColumnWidth(4.2),
              1: const pw.FlexColumnWidth(1.5),
              2: const pw.FlexColumnWidth(1.6),
              3: const pw.FlexColumnWidth(3.2),
            },
            headers: const <String>['Item', 'Situacao', 'Responsavel', 'Arquivo ou informacao'],
            data: <List<String>>[
              for (final i in items.where((x) => x.stage == s.id))
                <String>[
                  _a('${i.critical ? '* ' : ''}${i.title}'),
                  _a(prjStatus(i.status).label),
                  _a(prjWho(i.who)),
                  _a(i.valueText.isNotEmpty
                      ? i.valueText
                      : i.docCount > 0
                          ? '${i.docName} (${i.docCount} arq.) ${prjShortHash(i.sha256)}'
                          : (i.status == 'na' ? 'Nao se aplica: ${i.note}' : '')),
                ],
            ],
          ),
        ],
        pw.SizedBox(height: 4),
        pw.Text('* item essencial da etapa', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
        _h('Indice de documentos (SHA-256)'),
        if (docs.isEmpty)
          pw.Text('Nenhum documento enviado.', style: const pw.TextStyle(fontSize: 9.5))
        else
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 7.5),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellAlignment: pw.Alignment.centerLeft,
            columnWidths: <int, pw.TableColumnWidth>{
              0: const pw.FlexColumnWidth(3),
              1: const pw.FlexColumnWidth(1.4),
              2: const pw.FlexColumnWidth(5.2),
            },
            headers: const <String>['Arquivo', 'Enviado em', 'SHA-256'],
            data: <List<String>>[
              for (final d in docs)
                <String>[
                  _a('${d['fileName']} (v${d['version'] ?? 1})'),
                  _a(ts(d['uploadedMs'])),
                  _a(d['sha256']),
                ],
            ],
          ),
        _h('Trilha de acoes'),
        pw.Text(
          _a('${trail['events'] ?? 0} registros encadeados por hash. Conferencia da cadeia: ${trail['chainOk'] == true ? 'integra' : 'ATENCAO, a cadeia nao confere'}. Cabeca da cadeia: ${trail['head'] ?? ''}'),
          style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey800),
        ),
        pw.SizedBox(height: 6),
        for (final e in events.reversed.take(60))
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 2),
            child: pw.Text(
              _a('${ts(e['atMs'])}  #${e['seq']}  ${e['summary']}  [${prjShortHash((e['hash'] ?? '').toString())}]'),
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey800),
            ),
          ),
        pw.SizedBox(height: 14),
        pw.Container(
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey500)),
          child: pw.Text(_a(pack['disclaimer']), style: const pw.TextStyle(fontSize: 8.5)),
        ),
      ],
    ),
  );
  final bytes = await doc.save();
  final safe = _a(name).replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
  await Printing.sharePdf(bytes: bytes, filename: 'Pasta_$safe.pdf');
}

Map<String, dynamic> _asMap(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
