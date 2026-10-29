// lib/screens/company/incentives/incentive_dossier_pdf.dart
//
// Dossiê de evidências da frota em PDF. Só texto Latin-1 (a fonte padrão do
// PDF não tem subscritos): por isso "CO2" aqui.

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'incentives_common.dart';

final NumberFormat _f0 = NumberFormat('#,##0', 'pt_BR');
final NumberFormat _f1 = NumberFormat('#,##0.0', 'pt_BR');
final NumberFormat _f2 = NumberFormat('#,##0.00', 'pt_BR');

String _kg(dynamic v) => '${_f1.format((v as num?)?.toDouble() ?? 0)} kg CO2';
String _num(dynamic v) => _f0.format((v as num?)?.toDouble() ?? 0);

pw.Widget _h(String t) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
      child: pw.Text(t,
          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
    );

pw.Widget _row(String a, String b) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [pw.Text(a, style: const pw.TextStyle(fontSize: 10.5)), pw.Text(b, style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold))],
      ),
    );

pw.Widget _bullet(String t) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 3),
      child: pw.Text('- $t', style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey800)),
    );

Future<void> shareIncentiveDossier(Map<String, dynamic> d) async {
  final company = incMap(d['company']);
  final period = incMap(d['period']);
  final totals = incMap(d['totals']);
  final fleet = incMap(d['fleet']);
  final quality = incMap(d['quality']);
  final scopes = incMap(d['scopes']);
  final driverType = incMap(d['byDriverType']);
  final months = (period['months'] as num?)?.toInt() ?? 12;
  final from = DateTime.fromMillisecondsSinceEpoch((period['fromMs'] as num?)?.toInt() ?? 0);
  final to = DateTime.fromMillisecondsSinceEpoch((period['toMs'] as num?)?.toInt() ?? 0);
  final df = DateFormat('dd/MM/yyyy');
  final name = (company['name'] ?? 'Empresa').toString();

  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('B2Y Carbon - Dossie de evidencias - pagina ${c.pageNumber}/${c.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
      ),
      build: (c) => [
        pw.Text('Dossie de evidencias de emissoes da frota',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text(name, style: const pw.TextStyle(fontSize: 12)),
        if ((company['cnpj'] ?? '').toString().isNotEmpty)
          pw.Text('CNPJ ${company['cnpj']}', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
        pw.Text('Periodo: ${df.format(from)} a ${df.format(to)} ($months meses) - Gerado em ${df.format(DateTime.now())}',
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
        _h('Resumo'),
        _row('Veiculos / motoristas cadastrados', '${_num(fleet['vehicles'])} / ${_num(fleet['drivers'])}'),
        _row('Viagens no periodo', _num(totals['trips'])),
        _row('Distancia percorrida', '${_f1.format((totals['km'] as num?)?.toDouble() ?? 0)} km'),
        _row('CO2 emitido', _kg(totals['co2EmittedKg'])),
        _row('CO2 evitado (veiculos eletricos)', _kg(totals['co2SavedKg'])),
        _row('Compensado com B2Y Coin (uso interno)', _kg(totals['offsetKg'])),
        _row('Saldo a compensar', _kg(totals['netKg'])),
        _row('Emissao por km', '${_f2.format((d['co2PerKm'] as num?)?.toDouble() ?? 0)} kg CO2/km'),
        _h('Enquadramento indicativo por escopo'),
        _row('Escopo 1 - veiculos da empresa (combustao movel)', _kg(scopes['scope1Kg'])),
        _row('Escopo 3 - veiculos de motoristas/terceiros', _kg(scopes['scope3Kg'])),
        pw.Text('Classificacao indicativa: o enquadramento final depende do criterio de controle adotado no inventario.',
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600)),
        _h('Por mes'),
        pw.TableHelper.fromTextArray(
          headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          cellStyle: const pw.TextStyle(fontSize: 9),
          headers: ['Mes', 'Viagens', 'Km', 'CO2 emitido (kg)', 'Evitado (kg)', 'Compensado (kg)'],
          data: [
            for (final m in incList(d['byMonth']))
              [
                m['month'],
                _num(m['trips']),
                _f0.format((m['km'] as num?)?.toDouble() ?? 0),
                _f0.format((m['co2EmittedKg'] as num?)?.toDouble() ?? 0),
                _f0.format((m['co2SavedKg'] as num?)?.toDouble() ?? 0),
                _f0.format((m['offsetKg'] as num?)?.toDouble() ?? 0),
              ],
          ],
        ),
        _h('Por tipo de veiculo'),
        pw.TableHelper.fromTextArray(
          headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          cellStyle: const pw.TextStyle(fontSize: 9),
          headers: ['Tipo', 'Viagens', 'Km', 'CO2 emitido (kg)'],
          data: [
            for (final v in incList(d['byVehicleType']))
              [
                v['vehicleType'],
                _num(v['trips']),
                _f0.format((v['km'] as num?)?.toDouble() ?? 0),
                _f0.format((v['co2EmittedKg'] as num?)?.toDouble() ?? 0),
              ],
          ],
        ),
        _h('Maiores emissores (veiculos)'),
        pw.TableHelper.fromTextArray(
          headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          cellStyle: const pw.TextStyle(fontSize: 9),
          headers: ['Placa', 'Veiculo', 'Viagens', 'CO2 emitido (kg)'],
          data: [
            for (final v in incList(d['byVehicle']))
              [
                v['licensePlate'] ?? '-',
                v['name'] ?? '-',
                _num(v['trips']),
                _f0.format((v['co2EmittedKg'] as num?)?.toDouble() ?? 0),
              ],
          ],
        ),
        _h('Qualidade e prova dos dados'),
        _row('Viagens com foto da placa e do hodometro', '${_f1.format((quality['tripsWithProofPct'] as num?)?.toDouble() ?? 0)}%'),
        _row('Viagens com rota registrada', '${_f1.format((quality['withRoutePct'] as num?)?.toDouble() ?? 0)}%'),
        _row('Viagens sinalizadas para revisao', '${_f1.format((quality['flaggedPct'] as num?)?.toDouble() ?? 0)}%'),
        _row('Motoristas proprios / terceiros (viagens)', '${_num(driverType['own'])} / ${_num(driverType['third_party'])}'),
        _h('Metodologia'),
        for (final t in (d['method'] as List? ?? const [])) _bullet(t.toString()),
        pw.SizedBox(height: 8),
        pw.Divider(),
        for (final t in (d['disclaimers'] as List? ?? const [])) _bullet(t.toString()),
      ],
    ),
  );

  await Printing.sharePdf(
    bytes: await doc.save(),
    filename: 'dossie-evidencias-${name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').toLowerCase()}.pdf',
  );
}
