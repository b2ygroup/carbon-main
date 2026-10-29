// lib/screens/aviation/aviation_add_flight_screen.dart
import 'package:carbon/services/aviation_service.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:image_picker/image_picker.dart';

class AviationAddFlightScreen extends StatefulWidget {
  const AviationAddFlightScreen({super.key});

  @override
  State<AviationAddFlightScreen> createState() =>
      _AviationAddFlightScreenState();
}

class _AviationAddFlightScreenState extends State<AviationAddFlightScreen> {
  static const Map<String, String> _cabinLabels = {
    'economy': 'Econômica',
    'premium': 'Premium econômica',
    'business': 'Executiva',
    'first': 'Primeira classe',
  };

  final ImagePicker _picker = ImagePicker();
  final TextEditingController _originCtrl = TextEditingController();
  final TextEditingController _destCtrl = TextEditingController();
  final TextEditingController _flightCtrl = TextEditingController();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  DateTime? _date;
  String _manualCabin = 'economy';
  bool _busy = false;

  @override
  void dispose() {
    _originCtrl.dispose();
    _destCtrl.dispose();
    _flightCtrl.dispose();
    super.dispose();
  }

  void _snack(String message, {bool error = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? Colors.redAccent : Colors.green,
    ));
  }

  String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _brDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// Lê o código de barras (PDF417, Aztec ou QR) de uma foto ou captura de tela.
  Future<String?> _readBarcode(String path) async {
    final scanner = BarcodeScanner(formats: [
      BarcodeFormat.pdf417,
      BarcodeFormat.aztec,
      BarcodeFormat.qrCode,
      BarcodeFormat.dataMatrix,
    ]);
    try {
      final codes = await scanner.processImage(InputImage.fromFilePath(path));
      for (final code in codes) {
        final value = code.rawValue ?? code.displayValue;
        if (value != null && value.length >= 58 && value.startsWith('M')) {
          return value;
        }
      }
      return null;
    } finally {
      await scanner.close();
    }
  }

  Future<void> _scan(ImageSource source) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final picked = await _picker.pickImage(source: source);
      if (picked == null) return;
      final raw = await _readBarcode(picked.path);
      if (raw == null) {
        _snack(
            'Não encontrei o código do cartão de embarque na imagem. Aproxime, use boa luz ou envie uma captura de tela do cartão digital.');
        return;
      }
      final result = await AviationService.submitBoardingPass(raw);
      await _showResult(AviationService.asMap(result['flight']));
    } on AviationException catch (e) {
      _snack(e.message);
    } catch (_) {
      _snack('Não foi possível ler a imagem. Tente de novo.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 30)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _submitManual() async {
    if (_busy) return;
    if (!_formKey.currentState!.validate()) return;
    if (_date == null) {
      _snack('Escolha a data do voo.');
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await AviationService.submitManual(
        origin: _originCtrl.text.trim().toUpperCase(),
        destination: _destCtrl.text.trim().toUpperCase(),
        date: _isoDate(_date!),
        flightNumber: _flightCtrl.text.trim(),
        cabin: _manualCabin,
      );
      await _showResult(AviationService.asMap(result['flight']));
    } on AviationException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showResult(Map<String, dynamic> flight) async {
    if (!mounted) return;
    final kg = AviationService.asDouble(flight['co2Kg']);
    final review = flight['flaggedForReview'] == true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Voo registrado'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${flight['origin']} → ${flight['destination']}',
                style: GoogleFonts.rajdhani(
                    fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(
                '${AviationService.asDouble(flight['distanceKm']).round()} km · ${_cabinLabels[flight['cabin']] ?? 'Econômica'}'),
            const SizedBox(height: 12),
            Text('${kg.toStringAsFixed(1)} kg de CO₂',
                style: GoogleFonts.rajdhani(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: Colors.lightBlueAccent)),
            const SizedBox(height: 12),
            const Text(
                'Cálculo inicial, em validação. Cada cartão de embarque conta uma única vez.',
                style: TextStyle(color: Colors.white60, fontSize: 12)),
            if (review) ...[
              const SizedBox(height: 10),
              const Text(
                  'O nome do cartão não confere com o da conta. O voo ficou em revisão e a compensação libera depois da conferência.',
                  style: TextStyle(color: Colors.orangeAccent, fontSize: 12)),
            ],
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK')),
        ],
      ),
    );
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Adicionar voo',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
      ),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Ler cartão de embarque',
                style: GoogleFonts.rajdhani(
                    fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text(
                'Fotografe o código do cartão ou envie uma captura de tela do cartão digital. É o jeito com comprovante.',
                style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 14),
            if (kIsWeb)
              const Text(
                  'A leitura do cartão por foto funciona só no app Android ou iPhone. No navegador, preencha os dados do voo abaixo.',
                  style: TextStyle(color: Colors.orangeAccent))
            else
              Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _scan(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Tirar foto'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _scan(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Da galeria'),
                  ),
                ),
              ],
            ),
            if (_busy) ...[
              const SizedBox(height: 16),
              const Center(child: CircularProgressIndicator()),
            ],
            const SizedBox(height: 28),
            const Divider(color: Colors.white24),
            const SizedBox(height: 18),
            Text('Ou preencher manualmente',
                style: GoogleFonts.rajdhani(
                    fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text(
                'Sem cartão de embarque o voo entra sem comprovante e aparece assim nos relatórios.',
                style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 14),
            Form(
              key: _formKey,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _originCtrl,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: 3,
                          decoration: const InputDecoration(
                              labelText: 'Origem (ex.: GRU)',
                              counterText: ''),
                          validator: (v) =>
                              RegExp(r'^[A-Za-z]{3}$').hasMatch((v ?? '').trim())
                                  ? null
                                  : '3 letras',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _destCtrl,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: 3,
                          decoration: const InputDecoration(
                              labelText: 'Destino (ex.: GIG)',
                              counterText: ''),
                          validator: (v) =>
                              RegExp(r'^[A-Za-z]{3}$').hasMatch((v ?? '').trim())
                                  ? null
                                  : '3 letras',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _flightCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                        labelText: 'Número do voo (opcional)'),
                  ),
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: _pickDate,
                    child: InputDecorator(
                      decoration: const InputDecoration(
                          labelText: 'Data do voo',
                          suffixIcon: Icon(Icons.calendar_today_outlined)),
                      child: Text(_date == null
                          ? 'Escolher data'
                          : _brDate(_date!)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _manualCabin,
                    decoration: const InputDecoration(labelText: 'Classe'),
                    items: _cabinLabels.entries
                        .map((e) => DropdownMenuItem<String>(
                            value: e.key, child: Text(e.value)))
                        .toList(),
                    onChanged: (v) =>
                        setState(() => _manualCabin = v ?? 'economy'),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _submitManual,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('Registrar voo'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
