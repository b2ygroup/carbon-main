// lib/screens/construction/construction_claim_screen.dart
import 'package:carbon/services/construction_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

class ConstructionClaimScreen extends StatefulWidget {
  final String siteId;
  const ConstructionClaimScreen({super.key, required this.siteId});

  @override
  State<ConstructionClaimScreen> createState() =>
      _ConstructionClaimScreenState();
}

class _ConstructionClaimScreenState extends State<ConstructionClaimScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _titulo = TextEditingController();
  final TextEditingController _baseline = TextEditingController();
  final TextEditingController _alternativa = TextEditingController();
  final TextEditingController _kg = TextEditingController();
  final TextEditingController _evidencias = TextEditingController();

  String _tipo = 'material_menor_emissao';
  bool _saving = false;

  static const Map<String, String> _tipos = {
    'material_menor_emissao': 'Material de menor emissão',
    'aco_reciclado': 'Aço com conteúdo reciclado',
    'concreto_menor_clinquer': 'Concreto com menos clínquer',
    'area_verde_preservada': 'Área verde preservada',
    'equipamento_eletrico': 'Equipamento elétrico no lugar de diesel',
    'residuos_reciclados': 'Resíduos reciclados ou reutilizados',
    'outro': 'Outro',
  };

  @override
  void dispose() {
    _titulo.dispose();
    _baseline.dispose();
    _alternativa.dispose();
    _kg.dispose();
    _evidencias.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ConstructionService.submitClaim({
        'siteId': widget.siteId,
        'claimType': _tipo,
        'titulo': _titulo.text.trim(),
        'baselineDescription': _baseline.text.trim(),
        'alternativeDescription': _alternativa.text.trim(),
        'declaredKgCO2e': double.tryParse(_kg.text.trim().replaceAll(',', '.')),
        'evidenceNote': _evidencias.text.trim(),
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

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(
        title: Text('Registrar redução',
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
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border:
                        Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                  ),
                  child: const Text(
                      'Reduzir é emitir menos do que a linha de base, não remover carbono. Descreva o que seria feito sem a mudança e o que foi feito. A equipe revisa antes de qualquer coin ou crédito.',
                      style: TextStyle(color: Colors.amber, fontSize: 12.5)),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _tipo,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Tipo'),
                  items: _tipos.entries
                      .map((e) =>
                          DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) => setState(() => _tipo = v ?? _tipo),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _titulo,
                  decoration: const InputDecoration(labelText: 'Título'),
                  validator: (v) => (v == null || v.trim().length < 3)
                      ? 'Dê um título'
                      : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _baseline,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText:
                          'Linha de base: o que seria usado sem a mudança'),
                  validator: (v) => (v == null || v.trim().length < 10)
                      ? 'Descreva com pelo menos 10 caracteres'
                      : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _alternativa,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'Alternativa adotada na obra'),
                  validator: (v) => (v == null || v.trim().length < 10)
                      ? 'Descreva com pelo menos 10 caracteres'
                      : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _kg,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                  ],
                  decoration: const InputDecoration(
                      labelText: 'Estimativa da redução (declarada por você)',
                      suffixText: 'kg CO₂e'),
                  validator: (v) {
                    final n = double.tryParse((v ?? '').replaceAll(',', '.'));
                    return (n == null || n <= 0)
                        ? 'Informe a estimativa'
                        : null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _evidencias,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText:
                          'Evidências disponíveis (notas, laudos, fotos)',
                      helperText:
                          'O envio de arquivos entra na próxima etapa; a equipe pedirá os documentos.'),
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
                        : const Text('Enviar para revisão',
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
