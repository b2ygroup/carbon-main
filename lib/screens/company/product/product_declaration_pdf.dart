// lib/screens/company/product/product_declaration_pdf.dart
//
// Declaração de pegada do produto, por nota fiscal, em PDF. Só texto Latin-1
// (a fonte padrão do PDF não tem subscritos): por isso "CO2" aqui.

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../incentives/incentives_common.dart';

final NumberFormat _f0 = NumberFormat('#,##0', 'pt_BR');
final NumberFormat _f3 = NumberFormat('#,##0.000', 'pt_BR');

const String kProductVerifyBase = 'https://appcarbon.com.br/verificar/';

String productVerifyUrl(String code) => '$kProductVerifyBase?c=$code';

String _kg(dynamic v) => '${_f3.format((v as num?)?.toDouble() ?? 0)} kg CO2e';

String _cnpj(String raw) {
  final d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.length != 14) return raw;
  return '${d.substring(0, 2)}.${d.substring(2, 5)}.${d.substring(5, 8)}/${d.substring(8, 12)}-${d.substring(12)}';
}

pw.Widget _h(String t) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
      child: pw.Text(t, style: pw.TextStyle(fontSize: 12.5, fontWeight: pw.FontWeight.bold)),
    );

pw.Widget _row(String a, String b) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(child: pw.Text(a, style: const pw.TextStyle(fontSize: 10))),
          pw.SizedBox(width: 10),
          pw.Text(b, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
        ],
      ),
    );

Future<void> shareProductDeclaration({
  required String code,
  required Map<String, dynamic> declaration,
}) async {
  final d = declaration;
  final items = incList(d['items']);
  final df = DateFormat('dd/MM/yyyy');
  String day(dynamic v) {
    final dt = DateTime.tryParse((v ?? '').toString());
    return dt == null ? '-' : df.format(dt);
  }

  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('B2Y Carbon - Declaracao de pegada do produto - pagina ${c.pageNumber}/${c.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
      ),
      build: (c) => [
        pw.Text('Declaracao de pegada de carbono do produto',
            style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text('Codigo de verificacao: $code',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.green800)),
        pw.Text('Confira a autenticidade em: ${productVerifyUrl(code)}',
            style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700)),
        _h('Partes e nota fiscal'),
        _row('Fornecedor', '${d['supplierName'] ?? '-'} (CNPJ ${_cnpj((d['supplierCnpj'] ?? '').toString())})'),
        _row('Comprador', (d['buyerName'] ?? '-').toString()),
        _row('Nota fiscal', '${d['invoiceNumber'] ?? '-'} - emitida em ${day(d['issuedDay'])}'),
        _row('Chave de acesso', (d['chave'] ?? '-').toString()),
        _row('Declaracao emitida em', day(d['issuedAtIso'])),
        _h('Resultado'),
        _row('Unidades na nota', _f0.format((d['totalUnits'] as num?)?.toDouble() ?? 0)),
        _row('Emissao total estimada', _kg(d['totalKg'])),
        _h('Itens'),
        pw.TableHelper.fromTextArray(
          headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          cellStyle: const pw.TextStyle(fontSize: 9),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
          headers: ['Produto', 'Qtd', 'kg CO2e/un', 'kg CO2e total', 'Qualidade do dado'],
          data: items
              .map((i) => [
                    (i['productName'] ?? '').toString(),
                    _f0.format((i['quantity'] as num?)?.toDouble() ?? 0),
                    _f3.format((i['unitKg'] as num?)?.toDouble() ?? 0),
                    _f3.format((i['totalKg'] as num?)?.toDouble() ?? 0),
                    (i['qualityLabel'] ?? '').toString(),
                  ])
              .toList(),
        ),
        ...items.expand((i) {
          final b = incMap(i['breakdown']);
          final comp = incList(i['composition']);
          return <pw.Widget>[
            _h('${i['productName'] ?? 'Produto'} - composicao da estimativa (por unidade)'),
            _row('Materiais', _kg(b['materialsKg'])),
            _row('Energia da fabrica', _kg(b['energyKg'])),
            _row('Outras emissoes', _kg(b['otherKg'])),
            if (comp.isNotEmpty) ...[
              pw.SizedBox(height: 4),
              pw.Text('Materiais e fatores informados pelo fornecedor:',
                  style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800)),
              ...comp.map((m) => pw.Text(
                  '- ${m['name']}: ${_f3.format((m['massKg'] as num?)?.toDouble() ?? 0)} kg x ${_f3.format((m['factor'] as num?)?.toDouble() ?? 0)} kg CO2e/kg (${m['source'] ?? ''})',
                  style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey800))),
            ],
          ];
        }),
        _h('Metodo e limites'),
        pw.Text((d['boundary'] ?? '').toString(), style: const pw.TextStyle(fontSize: 9.5)),
        pw.SizedBox(height: 4),
        pw.Text('Fatores padrao: versao ${d['factorsVersion'] ?? '-'} (em validacao).',
            style: const pw.TextStyle(fontSize: 9.5)),
        pw.SizedBox(height: 8),
        pw.Container(
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey500)),
          child: pw.Text((d['disclaimer'] ?? '').toString(), style: const pw.TextStyle(fontSize: 9)),
        ),
      ],
    ),
  );
  final bytes = await doc.save();
  await Printing.sharePdf(bytes: bytes, filename: 'declaracao-pegada-$code.pdf');
}
