// lib/screens/inventory/inventory_entry_screen.dart
//
// Formulário para declarar (ou editar) uma fonte de emissão da empresa.

import 'dart:typed_data';

import 'package:carbon/screens/inventory/inventory_models.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class InventoryEntryScreen extends StatefulWidget {
  final EmissionDeclaration? existing;
  final int defaultYear;

  const InventoryEntryScreen({
    super.key,
    this.existing,
    required this.defaultYear,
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

  final _tonsController = TextEditingController();
  final _verifierController = TextEditingController();
  final _notesController = TextEditingController();

  String _evidenceUrl = '';
  String _evidenceName = '';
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
      _verification =
          kVerificationLabels.containsKey(e.verification) ? e.verification : 'declared';
      _tonsController.text = e.tons.toString().replaceAll('.', ',');
      _verifierController.text = e.verifier;
      _notesController.text = e.notes;
      _evidenceUrl = e.evidenceUrl;
      _evidenceName = e.evidenceName;
    } else {
      _year = widget.defaultYear;
      _scope = 1;
      _category = InventoryCatalog.forScope(1).first.key;
      _method = 'calculado';
      _verification = 'declared';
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
    super.dispose();
  }

  double? _parseNumber(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    if (s.contains(',')) {
      s = s.replaceAll('.', '').replaceAll(',', '.');
    }
    return double.tryParse(s);
  }

  String _contentTypeFor(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.png')) return 'image/png';
    return 'image/jpeg';
  }

  Future<void> _pickEvidence() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg'],
        withData: true,
      );
      if (res == null || res.files.isEmpty) return;
      final f = res.files.first;
      if (f.bytes == null) return;
      if (f.size > 14 * 1024 * 1024) {
        _snack('Arquivo muito grande. O limite é 14 MB.');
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
    final tons = _parseNumber(_tonsController.text);
    if (tons == null || tons <= 0) {
      _snack('Informe a quantidade em tCO2e (maior que zero).');
      return;
    }
    if (_verification == 'third_party' &&
        _verifierController.text.trim().isEmpty) {
      _snack('Informe quem verificou este dado.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      var url = _evidenceUrl;
      var name = _evidenceName;
      if (_pickedBytes != null) {
        final safeName = _pickedName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
        final ref = FirebaseStorage.instance
            .ref()
            .child('emission_evidence')
            .child(user.uid)
            .child('${DateTime.now().millisecondsSinceEpoch}_$safeName');
        final bytes = Uint8List.fromList(_pickedBytes!);
        final task = await ref.putData(
            bytes, SettableMetadata(contentType: _contentTypeFor(_pickedName)));
        url = await task.ref.getDownloadURL();
        name = _pickedName;
      }

      final data = <String, dynamic>{
        'companyId': user.uid,
        'year': _year,
        'scope': _scope,
        'category': _category,
        'tco2e': tons,
        'method': _method,
        'verification': _verification,
        'verifier':
            _verification == 'third_party' ? _verifierController.text.trim() : '',
        'notes': _notesController.text.trim(),
        'evidenceUrl': url,
        'evidenceName': name,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      final col = FirebaseFirestore.instance.collection('emission_declarations');
      if (widget.existing != null) {
        await col.doc(widget.existing!.id).update(data);
      } else {
        data['createdAt'] = FieldValue.serverTimestamp();
        await col.add(data);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      _snack('Erro ao salvar: $e', color: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: const TextStyle(color: Colors.white54),
        hintStyle: const TextStyle(color: Colors.white30),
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
    final hasEvidence = _pickedBytes != null || _evidenceUrl.isNotEmpty;
    final evidenceLabel =
        _pickedBytes != null ? _pickedName : _evidenceName;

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
            const SizedBox(height: 16),
            TextField(
              controller: _tonsController,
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
                decoration: _dec('Quem verificou', hint: 'Ex.: nome da certificadora'),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _notesController,
              style: const TextStyle(color: Colors.white),
              maxLines: 3,
              decoration: _dec('Observações (opcional)',
                  hint: 'Fonte do dado, fator usado, período'),
            ),
            const SizedBox(height: 22),
            OutlinedButton.icon(
              onPressed: _saving ? null : _pickEvidence,
              icon: const Icon(Icons.attach_file, color: _primary),
              label: Text(
                  hasEvidence
                      ? 'Evidência: $evidenceLabel'
                      : 'Anexar evidência (PDF ou imagem)',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _primary)),
              style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: _primary),
                  padding: const EdgeInsets.symmetric(vertical: 14)),
            ),
            if (hasEvidence)
              TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                          _pickedBytes = null;
                          _pickedName = '';
                          _evidenceUrl = '';
                          _evidenceName = '';
                        }),
                child: const Text('Remover evidência',
                    style: TextStyle(color: Colors.white54)),
              ),
            const SizedBox(height: 14),
            const Text(
              'Este valor é declarado pela sua empresa. A B2Y Carbon não audita nem certifica o inventário.',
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
