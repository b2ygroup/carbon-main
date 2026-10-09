// lib/screens/construction/construction_site_create_screen.dart
import 'package:carbon/services/construction_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

class ConstructionSiteCreateScreen extends StatefulWidget {
  const ConstructionSiteCreateScreen({super.key});

  @override
  State<ConstructionSiteCreateScreen> createState() =>
      _ConstructionSiteCreateScreenState();
}

class _ConstructionSiteCreateScreenState
    extends State<ConstructionSiteCreateScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _nome = TextEditingController();
  final TextEditingController _cidade = TextEditingController();
  final TextEditingController _uf = TextEditingController();
  final TextEditingController _area = TextEditingController();
  final TextEditingController _terreno = TextEditingController();
  final TextEditingController _verde = TextEditingController();
  final TextEditingController _cnpjObra = TextEditingController();
  final TextEditingController _resp = TextEditingController();
  final TextEditingController _registro = TextEditingController();

  String _tipoObra = 'residencial_vertical';
  String _sistema = 'alvenaria_convencional';
  DateTime? _inicio;
  bool _saving = false;

  static const Map<String, String> _tipos = {
    'residencial_vertical': 'Residencial vertical (prédio)',
    'residencial_horizontal': 'Residencial horizontal (casas)',
    'comercial': 'Comercial',
    'industrial': 'Industrial',
    'infraestrutura': 'Infraestrutura',
    'reforma': 'Reforma',
  };

  static const Map<String, String> _sistemas = {
    'alvenaria_convencional': 'Alvenaria e estrutura convencional',
    'parede_concreto': 'Parede de concreto',
    'estrutura_metalica': 'Estrutura metálica',
    'madeira': 'Madeira',
    'outro': 'Outro',
  };

  @override
  void dispose() {
    for (final c in [
      _nome,
      _cidade,
      _uf,
      _area,
      _terreno,
      _verde,
      _cnpjObra,
      _resp,
      _registro
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _num(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _inicio ?? now,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 10),
    );
    if (d != null) setState(() => _inicio = d);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ConstructionService.createSite({
        'nome': _nome.text.trim(),
        'cidade': _cidade.text.trim(),
        'uf': _uf.text.trim().toUpperCase(),
        'tipoObra': _tipoObra,
        'sistemaConstrutivo': _sistema,
        'areaConstruidaM2': _num(_area.text),
        'areaTerrenoM2': _terreno.text.trim().isEmpty ? 0 : _num(_terreno.text),
        'areaVerdePreservadaM2':
            _verde.text.trim().isEmpty ? 0 : _num(_verde.text),
        'cnpjObra': _cnpjObra.text.trim(),
        'responsavelTecnico': _resp.text.trim(),
        'registroProfissional': _registro.text.trim(),
        'dataInicio': _inicio?.toIso8601String(),
      });
      if (mounted) Navigator.of(context).pop(true);
    } on ConstructionException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _dec(String label, {String? hint, String? suffix}) =>
      InputDecoration(labelText: label, hintText: hint, suffixText: suffix);

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final numFormat = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    return Scaffold(
      appBar: AppBar(
        title: Text('Nova obra',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _nome,
                  textCapitalization: TextCapitalization.words,
                  decoration: _dec('Nome da obra'),
                  validator: (v) => (v == null || v.trim().length < 3)
                      ? 'Informe o nome da obra'
                      : null,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        controller: _cidade,
                        textCapitalization: TextCapitalization.words,
                        decoration: _dec('Cidade'),
                        validator: (v) => (v == null || v.trim().length < 2)
                            ? 'Informe a cidade'
                            : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _uf,
                        maxLength: 2,
                        textCapitalization: TextCapitalization.characters,
                        decoration: _dec('UF').copyWith(counterText: ''),
                        validator: (v) =>
                            (v == null || v.trim().length != 2) ? 'UF' : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _tipoObra,
                  isExpanded: true,
                  decoration: _dec('Tipo de obra'),
                  items: _tipos.entries
                      .map((e) =>
                          DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) => setState(() => _tipoObra = v ?? _tipoObra),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _sistema,
                  isExpanded: true,
                  decoration: _dec('Sistema construtivo'),
                  items: _sistemas.entries
                      .map((e) =>
                          DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) => setState(() => _sistema = v ?? _sistema),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _area,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: numFormat,
                  decoration:
                      _dec('Área construída', hint: 'ex.: 4500', suffix: 'm²'),
                  validator: (v) {
                    final n = _num(v ?? '');
                    return (n == null || n <= 0) ? 'Informe a área' : null;
                  },
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _terreno,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: numFormat,
                        decoration: _dec('Terreno', suffix: 'm²'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _verde,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: numFormat,
                        decoration: _dec('Área verde preservada', suffix: 'm²'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _cnpjObra,
                  keyboardType: TextInputType.number,
                  decoration: _dec('CNPJ da obra (opcional)',
                      hint: 'se as notas saem no CNPJ da obra'),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _resp,
                  textCapitalization: TextCapitalization.words,
                  decoration: _dec('Responsável técnico (opcional)'),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _registro,
                  decoration: _dec('CREA ou CAU (opcional)'),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.event),
                  label: Text(_inicio == null
                      ? 'Data de início (opcional)'
                      : 'Início: ${_inicio!.day.toString().padLeft(2, '0')}/${_inicio!.month.toString().padLeft(2, '0')}/${_inicio!.year}'),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _submit,
                    style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 16)),
                    child: _saving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Cadastrar obra',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
