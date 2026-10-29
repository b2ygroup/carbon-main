// lib/screens/company/company_esg_dashboard_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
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
      for (final doc in tripsSnapshot.docs) {
        final data = doc.data();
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
          _tripCount = tripsSnapshot.docs.length;
          _vehicleCount = vehiclesSnapshot.docs.length;
          _driverCount = driversSnapshot.docs.length;
          _totalDeforestationTons = defTons;
          _totalDeforestationHectares = defHectares;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _exportPdf() async {
    setState(() => _isExporting = true);
    try {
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
                  _pdfRow('Viagens registradas', '$_tripCount'),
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
                    'Metodologia: emissões de viagem calculadas por coeficiente de consumo/combustível '
                    'por categoria de veículo, verificadas por foto e geolocalização. Fatores de conversão '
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
