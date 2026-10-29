// lib/screens/company/company_esg_dashboard_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class CompanyEsgDashboardScreen extends StatefulWidget {
  final String companyId;
  final String companyName;

  const CompanyEsgDashboardScreen({
    super.key,
    required this.companyId,
    required this.companyName,
  });

  @override
  State<CompanyEsgDashboardScreen> createState() =>
      _CompanyEsgDashboardScreenState();
}

class _CompanyEsgDashboardScreenState extends State<CompanyEsgDashboardScreen> {
  static const Color primaryColor = Color(0xFF00BFFF);

  bool _isLoading = true;
  bool _loadFailed = false;
  bool _isExporting = false;
  double _totalCo2Emitted = 0;
  double _totalCo2Saved = 0;
  double _totalDistanceKm = 0;
  int _tripCount = 0;
  int _vehicleCount = 0;
  int _driverCount = 0;
  double _totalDeforestationTons = 0;
  double _totalDeforestationHectares = 0;

  final NumberFormat _numberFormatter = NumberFormat("#,##0.0", "pt_BR");

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      final tripsSnapshot = await FirebaseFirestore.instance
          .collection('trips')
          .where('companyId', isEqualTo: widget.companyId)
          .get();

      double co2Emitted = 0, co2Saved = 0, distance = 0;
      int approvedTrips = 0;
      for (final doc in tripsSnapshot.docs) {
        final data = doc.data();
        // Só viagem aprovada pelo gestor conta nos indicadores.
        if ((data['approvalStatus'] as String? ?? 'approved') != 'approved') {
          continue;
        }
        approvedTrips++;
        co2Emitted += (data['co2EmittedKg'] as num?)?.toDouble() ?? 0;
        co2Saved += (data['co2SavedKg'] as num?)?.toDouble() ?? 0;
        distance += (data['distanceKm'] as num?)?.toDouble() ?? 0;
      }

      final vehiclesSnapshot = await FirebaseFirestore.instance
          .collection('vehicles')
          .where('companyId', isEqualTo: widget.companyId)
          .get();

      final driversSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .where('companyId', isEqualTo: widget.companyId)
          .get();

      final deforestationSnapshot = await FirebaseFirestore.instance
          .collection('deforestation_records')
          .where('companyId', isEqualTo: widget.companyId)
          .get();

      double defTons = 0, defHectares = 0;
      for (final doc in deforestationSnapshot.docs) {
        final data = doc.data();
        defTons += (data['co2EquivalentTons'] as num?)?.toDouble() ?? 0;
        defHectares += (data['areaHectares'] as num?)?.toDouble() ?? 0;
      }

      if (mounted) {
        setState(() {
          _totalCo2Emitted = co2Emitted;
          _totalCo2Saved = co2Saved;
          _totalDistanceKm = distance;
          _tripCount = approvedTrips;
          _vehicleCount = vehiclesSnapshot.docs.length;
          _driverCount = driversSnapshot.docs.length;
          _totalDeforestationTons = defTons;
          _totalDeforestationHectares = defHectares;
          _isLoading = false;
          _loadFailed = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadFailed = true;
        });
      }
    }
  }


  // Rastreabilidade do dado (servidor): o que foi registrado, calculado,
  // validado e comprovado. Se falhar, o relatório sai sem essa página e avisa.
  Future<Map<String, dynamic>?> _loadTraceability() async {
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('getFleetCockpit')
          .call<dynamic>({'range': 'month'});
      final data = res.data;
      if (data is Map && data['traceability'] is Map) {
        return Map<String, dynamic>.from(data['traceability'] as Map);
      }
    } catch (_) {}
    return null;
  }

  static Map<String, dynamic> _asMap(dynamic v) =>
      v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

  static List<Map<String, dynamic>> _asList(dynamic v) => v is List
      ? v.map((e) => _asMap(e)).toList()
      : <Map<String, dynamic>>[];

  // O PDF usa fonte padrão, que não tem o "2" subscrito.
  static String _pdfText(String s) => s.replaceAll('\u2082', '2');

  List<pw.Widget> _traceabilityPage(Map<String, dynamic>? t, DateTime now) {
    final dateTime = DateFormat('dd/MM/yyyy HH:mm');
    pw.Widget cell(String text, {bool bold = false}) => pw.Padding(
          padding: const pw.EdgeInsets.all(6),
          child: pw.Text(_pdfText(text),
              style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        );
    pw.TableRow row(String item, String info) => pw.TableRow(
          verticalAlignment: pw.TableCellVerticalAlignment.top,
          children: [cell(item, bold: true), cell(info)],
        );
    final head = <pw.Widget>[
      pw.Text('Rastreabilidade do dado',
          style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 4),
      pw.Text(
          'O que foi registrado, o que foi calculado, o que foi validado e o que tem comprovação. '
          'Estimativa de emissões não é medição direta nem compensação efetivada.',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
      pw.SizedBox(height: 12),
    ];
    if (t == null) {
      return [
        ...head,
        pw.Text(
            'O detalhamento não pode ser carregado agora (sem conexão ou sem permissão). '
            'Gere o relatório novamente para incluir esta pagina.',
            style: const pw.TextStyle(fontSize: 11)),
      ];
    }
    final km = _asMap(t['km']);
    final trips = _asMap(t['trips']);
    final credits = _asMap(t['credits']);
    final validation = _asMap(t['validation']);
    String n1(dynamic v) => _numberFormatter.format((v as num?) ?? 0);
    String n0(dynamic v) => ((v as num?) ?? 0).round().toString();
    final fuelLines = _asList(t['fuels']).map((f) {
      final km1 = n1(f['km']);
      final emitted = n1(f['co2EmittedKg']);
      final saved = (f['co2SavedKg'] as num?) ?? 0;
      final factor = ((f['factorKgPerKm'] as num?) ?? 0).toStringAsFixed(3).replaceAll('.', ',');
      final base = '${f['fuel']}: ${f['basis']}. ';
      return saved > 0
          ? '$base$km1 km, ${n1(saved)} kg de CO2 evitado (elétrico).'
          : '$base$km1 km x $factor kg de CO2/km (média aplicada) = $emitted kg.';
    }).toList();
    final issuedMs = (validation['issuedAtMs'] as num?)?.toInt();
    final issued = issuedMs == null
        ? dateTime.format(now)
        : dateTime.format(DateTime.fromMillisecondsSinceEpoch(issuedMs));
    final by = (validation['validatedBy'] as String?)?.trim() ?? '';
    return [
      ...head,
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
        columnWidths: {
          0: const pw.FixedColumnWidth(120),
          1: const pw.FlexColumnWidth(),
        },
        children: [
          row('Quilômetros registrados',
              '${n1(km['registered'])} km de viagens aprovadas. Fonte: ${km['source']}. '
              '${n1(km['withFullProof'])} km com prova completa; ${n1(km['withOdometerCheck'])} km com leitura de hodômetro conferida.'),
          row('Combustível e fator de emissão',
              fuelLines.isEmpty ? 'Sem viagens aprovadas.' : fuelLines.join('\n')),
          row('Status das viagens',
              'Total ${n0(trips['total'])}: ${n0(trips['approved'])} aprovadas pelo gestor, '
              '${n0(trips['pending'])} aguardando aprovação, ${n0(trips['rejected'])} recusadas. '
              'Completas (GPS conferido e fotos): ${n0(trips['complete'])}. '
              'Incompletas (sem foto, rota calculada ou com alerta): ${n0(trips['incomplete'])}.'),
          row('Emissões estimadas',
              '${n1(t['estimatedCo2Kg'])} kg de CO2. ${t['method']}'),
          row('Créditos de carbono',
              'B2Y Coin (uso interno, não é crédito certificado): ${n1(credits['b2yCoinOffsetKg'])} kg compensados. '
              'Créditos certificados adquiridos: ${_numberFormatter.format((credits['certifiedAcquiredTonnes'] as num?) ?? 0)} t. '
              'Aposentados em registro: ${_numberFormatter.format((credits['certifiedRetiredTonnes'] as num?) ?? 0)} t '
              '(${n0(credits['certifiedRetiredOrders'])} pedido(s), ${n0(credits['certifiedRetiredWithEvidence'])} com evidência registrada).'),
          row('Validação do relatório',
              'Viagens aprovadas por ${by.isEmpty ? 'gestor da conta' : 'gestor da conta $by'}. Emitido em $issued. '
              'Não substitui verificação por terceiro independente.'),
        ],
      ),
    ];
  }

  Future<void> _exportPdf() async {
    setState(() => _isExporting = true);
    try {
      final trace = await _loadTraceability();
      final doc = pw.Document();
      final now = DateTime.now();
      final dateFormatter = DateFormat('dd/MM/yyyy');

      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (context) {
            return pw.Padding(
              padding: const pw.EdgeInsets.all(32),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Relatório de Emissões — ${widget.companyName}',
                      style: pw.TextStyle(
                          fontSize: 20, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 4),
                  pw.Text(
                      'Gerado em ${dateFormatter.format(now)} pela plataforma B2Y Carbon',
                      style: const pw.TextStyle(
                          fontSize: 10, color: PdfColors.grey700)),
                  pw.SizedBox(height: 24),
                  pw.Text('Frota',
                      style: pw.TextStyle(
                          fontSize: 14, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 8),
                  _pdfRow('Veículos cadastrados', '$_vehicleCount'),
                  _pdfRow('Motoristas', '$_driverCount'),
                  _pdfRow('Viagens aprovadas pelo gestor', '$_tripCount'),
                  _pdfRow('Distância total percorrida',
                      '${_numberFormatter.format(_totalDistanceKm)} km'),
                  pw.SizedBox(height: 20),
                  pw.Text('Emissões de Carbono (viagens)',
                      style: pw.TextStyle(
                          fontSize: 14, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 8),
                  _pdfRow('CO2 emitido (veículos a combustão)',
                      '${_numberFormatter.format(_totalCo2Emitted)} kg'),
                  _pdfRow('CO2 evitado/sequestrado (veículos elétricos)',
                      '${_numberFormatter.format(_totalCo2Saved)} kg'),
                  pw.SizedBox(height: 20),
                  pw.Text('Compensação por Desmatamento',
                      style: pw.TextStyle(
                          fontSize: 14, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 8),
                  _pdfRow('Área registrada',
                      '${_numberFormatter.format(_totalDeforestationHectares)} ha'),
                  _pdfRow('CO2 equivalente a compensar',
                      '${_numberFormatter.format(_totalDeforestationTons)} t'),
                  pw.SizedBox(height: 24),
                  pw.Divider(),
                  pw.SizedBox(height: 8),
                  pw.Text(
                    'Metodologia: emissões de viagem estimadas por coeficiente de consumo/combustível '
                    'por categoria de veículo, a partir dos km registrados por GPS e conferidos no servidor, '
                    'com fotos da placa e do hodômetro. É estimativa, não medição direta. Fatores de conversão '
                    'de desmatamento por bioma são estimativas baseadas em dados públicos (IPAM/SEEG, Atlas '
                    'SOS Mata Atlântica) e devem ser validados com fonte oficial antes de uso em auditoria formal.',
                    style: const pw.TextStyle(
                        fontSize: 9, color: PdfColors.grey600),
                  ),
                ],
              ),
            );
          },
        ),
      );

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(32),
          build: (context) => _traceabilityPage(trace, now),
        ),
      );

      await Printing.sharePdf(
        bytes: await doc.save(),
        filename:
            'relatorio-esg-${widget.companyName.replaceAll(' ', '-').toLowerCase()}.pdf',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao gerar PDF: $e'),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  pw.Widget _pdfRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 11)),
          pw.Text(value,
              style:
                  pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _statCard(String title, String value, IconData icon, Color color) {
    return Card(
      color: Colors.grey[850]?.withAlpha(200),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    style: GoogleFonts.rajdhani(
                        color: Colors.white70,
                        fontWeight: FontWeight.bold,
                        fontSize: 13)),
              ),
            ]),
            const SizedBox(height: 10),
            Text(value,
                style: GoogleFonts.orbitron(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Painel ESG — ${widget.companyName}',
            style: GoogleFonts.orbitron()),
        backgroundColor: Colors.black.withValues(alpha: 0.3),
        elevation: 0,
        actions: [
          IconButton(
            icon: _isExporting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: primaryColor))
                : const Icon(Icons.picture_as_pdf_outlined),
            tooltip: 'Exportar relatório PDF',
            onPressed: _isExporting ? null : _exportPdf,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: primaryColor))
          : _loadFailed
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Não foi possível carregar os dados da empresa. '
                          'Confira a conexão e tente de novo.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white70),
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: () {
                            setState(() {
                              _isLoading = true;
                              _loadFailed = false;
                            });
                            _loadData();
                          },
                          icon: const Icon(Icons.refresh),
                          label: const Text('Tentar de novo'),
                        ),
                      ],
                    ),
                  ),
                )
              : SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Frota',
                      style: GoogleFonts.orbitron(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.white)),
                  const SizedBox(height: 12),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.8,
                    children: [
                      _statCard('Veículos', '$_vehicleCount',
                          Icons.directions_car, Colors.blueAccent),
                      _statCard('Motoristas', '$_driverCount', Icons.people,
                          Colors.purpleAccent),
                      _statCard('Viagens', '$_tripCount', Icons.route,
                          Colors.cyanAccent),
                      _statCard(
                          'Distância Total',
                          '${_numberFormatter.format(_totalDistanceKm)} km',
                          Icons.drive_eta,
                          Colors.orangeAccent),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text('Carbono',
                      style: GoogleFonts.orbitron(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.white)),
                  const SizedBox(height: 12),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.8,
                    children: [
                      _statCard(
                          'CO2 Emitido',
                          '${_numberFormatter.format(_totalCo2Emitted)} kg',
                          Icons.local_gas_station,
                          Colors.redAccent),
                      _statCard(
                          'CO2 Sequestrado',
                          '${_numberFormatter.format(_totalCo2Saved)} kg',
                          Icons.eco,
                          Colors.greenAccent),
                      _statCard(
                          'Desmatamento',
                          '${_numberFormatter.format(_totalDeforestationHectares)} ha',
                          Icons.forest_outlined,
                          Colors.brown),
                      _statCard(
                          'A Compensar (Desmat.)',
                          '${_numberFormatter.format(_totalDeforestationTons)} t',
                          Icons.balance,
                          Colors.amberAccent),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}
