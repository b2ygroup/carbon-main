// lib/screens/inventory/inventory_entry_screen.dart
//
// Formulário para declarar (ou editar) uma fonte de emissão da empresa.
// Além do valor em tCO2e, aceita os dados de atividade (quantidade, unidade,
// fator e fonte do fator) para que o verificador consiga reproduzir o cálculo,
// e um documento de evidência. A gravação passa pelo servidor, que registra a
// ação na trilha de auditoria.

import 'package:carbon/screens/inventory/audit_service.dart';
import 'package:carbon/screens/inventory/inventory_models.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class InventoryEntryScreen extends StatefulWidget {
  final EmissionDeclaration? existing;
  final int defaultYear;
  final List<String> knownFacilities;

  /// Categoria sugerida pelo guia do setor (só vale para lançamento novo).
  final String? initialCategory;

  const InventoryEntryScreen({
    super.key,
    this.existing,
    required this.defaultYear,
    this.knownFacilities = const [],
    this.initialCategory,
  });

  @override
  State<InventoryEntryScreen> createState() => _InventoryEntryScreenState();
}

class _InventoryEntryScreenState extends State<InventoryEntryScreen> {
  static const Color _primary = Color(0xFF00BFFF);

  late int _year;
  late int _scope;
  late String _category;
  late String _method;
  late String _verification;
  String _docType = 'nota_fiscal';

  final _tonsController = TextEditingController();
  final _verifierController = TextEditingController();
  final _notesController = TextEditingController();
  final _qtyController = TextEditingController();
  final _unitController = TextEditingController();
  final _factorController = TextEditingController();
  final _factorSourceController = TextEditingController();
  final _facilityController = TextEditingController();

  bool _tonsAuto = false;
  String _legacyEvidenceName = '';
  List<int>? _pickedBytes;
  String _pickedName = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _year = e.year;
      _scope = e.scope;
      _category = e.category;
      _method = kMethodLabels.containsKey(e.method) ? e.method : 'estimado';
      _verification = kVerificationLabels.containsKey(e.verification)
          ? e.verification
          : 'declared';
      _tonsController.text = _formatNumber(e.tons);
      _verifierController.text = e.verifier;
      _notesController.text = e.notes;
      _legacyEvidenceName = e.evidenceName;
      if (e.activityQty != null) {
        _qtyController.text = _formatNumber(e.activityQty!);
      }
      _unitController.text = e.activityUnit;
      if (e.factor != null) _factorController.text = _formatNumber(e.factor!);
      _factorSourceController.text = e.factorSource;
      _facilityController.text = e.facility;
    } else {
      _year = widget.defaultYear;
      final wanted = widget.initialCategory;
      final match = wanted == null
          ? null
          : InventoryCatalog.all.where((c) => c.key == wanted).toList();
      final found = (match != null && match.isNotEmpty) ? match.first : null;
      _scope = found?.scope ?? 1;
      _category = found?.key ?? InventoryCatalog.forScope(1).first.key;
      _method = 'calculado';
      _verification = 'declared';
      _tonsAuto = true;
    }
    if (InventoryCatalog.forScope(_scope).every((c) => c.key != _category)) {
      _category = InventoryCatalog.forScope(_scope).first.key;
    }
  }

  @override
  void dispose() {
    _tonsController.dispose();
    _verifierController.dispose();
    _notesController.dispose();
    _qtyController.dispose();
    _unitController.dispose();
    _factorController.dispose();
    _factorSourceController.dispose();
    _facilityController.dispose();
    super.dispose();
  }

  String _formatNumber(double v) {
    var s = v.toStringAsFixed(4);
    if (s.contains('.')) {
      s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    }
    return s.replaceAll('.', ',');
  }

  double? _parseNumber(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    if (s.contains(',')) {
      s = s.replaceAll('.', '').replaceAll(',', '.');
    }
    return double.tryParse(s);
  }

  double? get _computedTons {
    final q = _parseNumber(_qtyController.text);
    final f = _parseNumber(_factorController.text);
    if (q == null || f == null || q <= 0 || f <= 0) return null;
    return q * f / 1000;
  }

  void _onActivityChanged() {
    final c = _computedTons;
    setState(() {
      if (c != null && (_tonsAuto || _tonsController.text.trim().isEmpty)) {
        _tonsController.text = _formatNumber(c);
        _tonsAuto = true;
      }
    });
  }

  Future<void> _pickEvidence() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: AuditService.allowedExtensions,
        withData: true,
      );
      if (res == null || res.files.isEmpty) return;
      final f = res.files.first;
      if (f.bytes == null) return;
      if (f.size > AuditService.maxBytes) {
        _snack('Arquivo muito grande. O limite é 20 MB.');
        return;
      }
      setState(() {
        _pickedBytes = f.bytes;
        _pickedName = f.name;
      });
    } catch (e) {
      _snack('Não foi possível anexar o arquivo: $e');
    }
  }

  void _snack(String msg, {Color color = Colors.orangeAccent}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg), backgroundColor: color));
  }

  Future<void> _save() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final tons = _parseNumber(_tonsController.text) ?? _computedTons;
    if (tons == null || tons <= 0) {
      _snack('Informe a quantidade em tCO2e (maior que zero).');
      return;
    }
    if (_verification == 'third_party' &&
        _verifierController.text.trim().isEmpty) {
      _snack('Informe quem verificou este dado.');
      return;
    }
    final hasQty = _qtyController.text.trim().isNotEmpty;
    final hasFactor = _factorController.text.trim().isNotEmpty;
    if (hasQty != hasFactor) {
      _snack('Para o cálculo, informe a quantidade e o fator de emissão.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final saved = await AuditService.call('saveEmissionDeclaration', {
        if (widget.existing != null) 'id': widget.existing!.id,
        'year': _year,
        'scope': _scope,
        'category': _category,
        'tco2e': tons,
        'method': _method,
        'verification': _verification,
        'verifier':
            _verification == 'third_party' ? _verifierController.text.trim() : '',
        'notes': _notesController.text.trim(),
        'activityQty': _parseNumber(_qtyController.text),
        'activityUnit': _unitController.text.trim(),
        'factor': _parseNumber(_factorController.text),
        'factorSource': _factorSourceController.text.trim(),
        'facility': _facilityController.text.trim(),
      });

      final id = (saved['id'] ?? '').toString();
      final warn = (saved['recalculationWarning'] ?? '').toString();
      String? docProblem;
      if (_pickedBytes != null && id.isNotEmpty) {
        try {
          final r = await AuditService.uploadAndRegister(
            uid: user.uid,
            fileName: _pickedName,
            bytes: _pickedBytes!,
            year: _year,
            docType: _docType,
            declarationId: id,
          );
          if ((r['duplicateOf'] ?? '').toString().isNotEmpty) {
            _snack('Este arquivo já tinha sido enviado antes (mesmo conteúdo).');
          }
        } catch (e) {
          docProblem = AuditService.errorText(e);
        }
      }
      if (docProblem != null) {
        _snack(
            'Lançamento salvo, mas o documento não foi enviado: $docProblem');
      } else if (warn.isNotEmpty) {
        _snack('Salvo. Atenção: $warn');
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      _snack('Erro ao salvar: ${AuditService.errorText(e)}',
          color: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Lista os fatores de referência confirmados (rede elétrica brasileira) e
  /// preenche fator, unidade e fonte. Os fatores estão "em validação": o app
  /// avisa para conferir na fonte oficial antes de enviar a um verificador.
  Future<void> _pickReferenceFactor() async {
    Map<String, dynamic> refs;
    try {
      refs = await AuditService.call('getInventoryReferences', {});
    } catch (e) {
      _snack('Não foi possível carregar os fatores: ${AuditService.errorText(e)}');
      return;
    }
    final lib = Map<String, dynamic>.from((refs['factorLibrary'] ?? {}) as Map);
    final all = ((lib['factors'] ?? []) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .where((f) => f['categoryId'] == _category)
        .toList();
    if (!mounted) return;
    if (all.isEmpty) {
      _snack('Ainda não há fatores de referência para esta categoria.');
      return;
    }
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: Colors.grey[900],
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          child: ListView(
            padding: const EdgeInsets.all(16),
            shrinkWrap: true,
            children: [
              Text('Fatores de referência',
                  style: GoogleFonts.rajdhani(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(
                  'Situação: ${lib['status'] ?? 'em validação'}. ${lib['note'] ?? ''}',
                  style: const TextStyle(
                      color: Colors.white54, fontSize: 12.5, height: 1.35)),
              const SizedBox(height: 10),
              ...all.map((f) => Card(
                    color: Colors.white.withAlpha(10),
                    child: ListTile(
                      onTap: () => Navigator.of(ctx).pop(f),
                      title: Text('${f['label']}',
                          style: const TextStyle(color: Colors.white)),
                      subtitle: Text(
                          '${_formatNumber((f['factor'] as num).toDouble())} kg CO2e por ${f['activityUnit']}\n${f['source']}\n${f['caveat'] ?? ''}',
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12, height: 1.35)),
                      isThreeLine: true,
                    ),
                  )),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    setState(() {
      _factorController.text =
          _formatNumber((picked['factor'] as num).toDouble());
      _unitController.text = '${picked['activityUnit']}';
      _factorSourceController.text = '${picked['source']}';
    });
    _onActivityChanged();
  }

  InputDecoration _dec(String label, {String? hint, String? helper}) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 3,
        labelStyle: const TextStyle(color: Colors.white54),
        hintStyle: const TextStyle(color: Colors.white30),
        helperStyle: const TextStyle(color: Colors.white38),
        enabledBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: Colors.white24)),
      );

  @override
  Widget build(BuildContext context) {
    final nowYear = DateTime.now().year;
    final years = <int>{
      for (var y = nowYear; y >= nowYear - 6; y--) y,
      _year,
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    final categories = InventoryCatalog.forScope(_scope);
    final computed = _computedTons;

    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text(
            widget.existing == null ? 'Adicionar fonte' : 'Editar fonte',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.grey[900],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<int>(
              initialValue: _year,
              dropdownColor: Colors.grey[850],
              style: const TextStyle(color: Colors.white),
              decoration: _dec('Ano do inventário'),
              items: years
                  .map((y) => DropdownMenuItem(value: y, child: Text('$y')))
                  .toList(),
              onChanged: (v) => setState(() => _year = v ?? _year),
            ),
            const SizedBox(height: 20),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 1, label: Text('Escopo 1')),
                ButtonSegment(value: 2, label: Text('Escopo 2')),
                ButtonSegment(value: 3, label: Text('Escopo 3')),
              ],
              selected: {_scope},
              onSelectionChanged: (s) => setState(() {
                _scope = s.first;
                _category = InventoryCatalog.forScope(_scope).first.key;
              }),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 8),
              child: Text(InventoryCatalog.scopeHints[_scope] ?? '',
                  style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
            ),
            DropdownButtonFormField<String>(
              key: ValueKey<String>('cat_$_scope'),
              initialValue: _category,
              isExpanded: true,
              dropdownColor: Colors.grey[850],
              style: const TextStyle(color: Colors.white),
              decoration: _dec('Categoria'),
              items: categories
                  .map((c) => DropdownMenuItem(
                      value: c.key,
                      child: Text(c.label, overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (v) => setState(() => _category = v ?? _category),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _facilityController,
              style: const TextStyle(color: Colors.white),
              textCapitalization: TextCapitalization.words,
              decoration: _dec('Unidade operacional (opcional)',
                  hint: 'Ex.: Fábrica Guarulhos',
                  helper:
                      'Fábrica, filial ou planta. Com mais de uma unidade, informe em todos os lançamentos para o verificador delimitar o inventário.'),
            ),
            if (widget.knownFacilities.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: widget.knownFacilities
                      .map((f) => ActionChip(
                            label: Text(f),
                            onPressed: () =>
                                setState(() => _facilityController.text = f),
                          ))
                      .toList(),
                ),
              ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(8),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Dados de atividade (recomendado)',
                      style: GoogleFonts.rajdhani(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text(
                    'Com quantidade e fator, o verificador consegue reproduzir o cálculo e a plataforma confere o valor automaticamente.',
                    style: TextStyle(
                        color: Colors.white54, fontSize: 12.5, height: 1.35),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _qtyController,
                          onChanged: (_) => _onActivityChanged(),
                          style: const TextStyle(color: Colors.white),
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: _dec('Quantidade', hint: 'Ex.: 45.000'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _unitController,
                          style: const TextStyle(color: Colors.white),
                          decoration: _dec('Unidade', hint: 'litros'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _factorController,
                    onChanged: (_) => _onActivityChanged(),
                    style: const TextStyle(color: Colors.white),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: _dec('Fator de emissão (kg CO2e por unidade)',
                        hint: 'Ex.: 2,70'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _factorSourceController,
                    style: const TextStyle(color: Colors.white),
                    decoration: _dec('Fonte do fator',
                        hint: 'Ex.: nome da tabela e ano'),
                  ),
                  if (_category == 's2_localizacao')
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _pickReferenceFactor,
                        icon: const Icon(Icons.menu_book_outlined, size: 18),
                        label: const Text('Usar fator de referência (rede elétrica do Brasil)'),
                      ),
                    ),
                  if (computed != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        'Cálculo: ${_formatNumber(computed)} tCO2e',
                        style: const TextStyle(
                            color: _primary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _tonsController,
              onChanged: (_) => _tonsAuto = false,
              style: const TextStyle(color: Colors.white),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec('Emissões (tCO2e)', hint: 'Ex.: 1.250,5'),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _method,
              isExpanded: true,
              dropdownColor: Colors.grey[850],
              style: const TextStyle(color: Colors.white),
              decoration: _dec('Como o número foi obtido'),
              items: kMethodLabels.entries
                  .map((e) =>
                      DropdownMenuItem(value: e.key, child: Text(e.value)))
                  .toList(),
              onChanged: (v) => setState(() => _method = v ?? _method),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _verification,
              isExpanded: true,
              dropdownColor: Colors.grey[850],
              style: const TextStyle(color: Colors.white),
              decoration: _dec('Verificação'),
              items: kVerificationLabels.entries
                  .map((e) => DropdownMenuItem(
                      value: e.key,
                      child: Text(e.value, overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (v) =>
                  setState(() => _verification = v ?? _verification),
            ),
            if (_verification == 'third_party') ...[
              const SizedBox(height: 16),
              TextField(
                controller: _verifierController,
                style: const TextStyle(color: Colors.white),
                decoration:
                    _dec('Quem verificou', hint: 'Ex.: nome da certificadora'),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _notesController,
              style: const TextStyle(color: Colors.white),
              maxLines: 3,
              decoration: _dec('Observações (opcional)',
                  hint: 'Período, premissas, explicação de variações'),
            ),
            const SizedBox(height: 22),
            if (_legacyEvidenceName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('Evidência já anexada: $_legacyEvidenceName',
                    style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
              ),
            OutlinedButton.icon(
              onPressed: _saving ? null : _pickEvidence,
              icon: const Icon(Icons.attach_file, color: _primary),
              label: Text(
                  _pickedBytes != null
                      ? 'Documento: $_pickedName'
                      : 'Anexar documento (nota, fatura, laudo, planilha)',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _primary)),
              style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: _primary),
                  padding: const EdgeInsets.symmetric(vertical: 14)),
            ),
            if (_pickedBytes != null) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _docType,
                isExpanded: true,
                dropdownColor: Colors.grey[850],
                style: const TextStyle(color: Colors.white),
                decoration: _dec('Tipo do documento'),
                items: kDocTypeLabels.entries
                    .map((e) =>
                        DropdownMenuItem(value: e.key, child: Text(e.value)))
                    .toList(),
                onChanged: (v) => setState(() => _docType = v ?? _docType),
              ),
              TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                          _pickedBytes = null;
                          _pickedName = '';
                        }),
                child: const Text('Remover documento',
                    style: TextStyle(color: Colors.white54)),
              ),
            ],
            const SizedBox(height: 14),
            const Text(
              'Este valor é declarado pela sua empresa e cada alteração fica registrada na trilha de auditoria. A B2Y Carbon não audita nem certifica o inventário.',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
            const SizedBox(height: 20),
            _saving
                ? const Center(child: CircularProgressIndicator(color: _primary))
                : ElevatedButton(
                    onPressed: _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _primary,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: const Text('Salvar',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, color: Colors.black)),
                  ),
          ],
        ),
      ),
    );
  }
}
