// lib/screens/inventory/inventory_import_screen.dart
//
// Importação em lote de lançamentos por planilha CSV. Fluxo em duas etapas:
// 1) escolher o arquivo e ver a PRÉVIA (nada é gravado);
// 2) confirmar. A importação é tudo-ou-nada e a mesma planilha não entra duas
// vezes. Cada lançamento importado entra na trilha de auditoria.

import 'dart:convert';

import 'package:carbon/screens/inventory/audit_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class InventoryImportScreen extends StatefulWidget {
  final int year;

  const InventoryImportScreen({super.key, required this.year});

  @override
  State<InventoryImportScreen> createState() => _InventoryImportScreenState();
}

class _InventoryImportScreenState extends State<InventoryImportScreen> {
  static const Color _primary = Color(0xFF00BFFF);
  final NumberFormat _fmt = NumberFormat('#,##0.###', 'pt_BR');

  String _fileName = '';
  String _csvText = '';
  Map<String, dynamic>? _preview;
  bool _busy = false;
  String? _problem;

  List<Map<String, dynamic>> _list(String key) {
    final raw = _preview?[key];
    if (raw is! List) return const [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> _copyTemplate() async {
    try {
      final refs = await AuditService.call('getInventoryReferences', {});
      final categories = ((refs['categories'] ?? []) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .map((c) => '${c['key']} = ${c['label']}')
          .join('\n');
      final template = (refs['importTemplate'] ?? '').toString();
      await Clipboard.setData(ClipboardData(text: template));
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.grey[900],
          title: const Text('Modelo copiado',
              style: TextStyle(color: Colors.white)),
          content: SingleChildScrollView(
            child: Text(
                'O cabeçalho do modelo foi copiado. Cole numa planilha, preencha uma linha por fonte e salve como CSV.\n\n'
                'Na coluna "categoria" use o código ou o nome:\n$categories\n\n'
                'Números aceitam vírgula ou ponto (1.250,5). Se informar quantidade e fator, deixe tco2e em branco: o servidor calcula.',
                style: const TextStyle(color: Colors.white70, height: 1.4)),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Entendi')),
          ],
        ),
      );
    } catch (e) {
      _msg('Não foi possível carregar o modelo: ${AuditService.errorText(e)}');
    }
  }

  void _msg(String text, {Color color = Colors.orangeAccent}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text), backgroundColor: color));
  }

  String _decode(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      // Excel em português costuma salvar CSV em Windows-1252/Latin-1.
      return latin1.decode(bytes);
    }
  }

  Future<void> _pick() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['csv', 'txt'],
        withData: true,
      );
      if (res == null || res.files.isEmpty) return;
      final f = res.files.first;
      if (f.bytes == null) return;
      setState(() {
        _busy = true;
        _problem = null;
        _preview = null;
        _fileName = f.name;
        _csvText = _decode(f.bytes!);
      });
      final r = await AuditService.call('importEmissionDeclarations', {
        'year': widget.year,
        'csvText': _csvText,
        'fileName': f.name,
        'dryRun': true,
      });
      if (!mounted) return;
      setState(() => _preview = r);
    } catch (e) {
      if (!mounted) return;
      setState(() => _problem = AuditService.errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    setState(() => _busy = true);
    try {
      final r = await AuditService.call('importEmissionDeclarations', {
        'year': widget.year,
        'csvText': _csvText,
        'fileName': _fileName,
        'dryRun': false,
      });
      _msg('${r['imported']} lançamentos importados.', color: Colors.green);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      _msg(AuditService.errorText(e), color: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _card(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(8),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  Widget _previewView() {
    final p = _preview!;
    final errors = _list('errors');
    final warnings = _list('warnings');
    final problems = ((p['problems'] ?? []) as List).map((e) => '$e').toList();
    final totals = Map<String, dynamic>.from((p['totals'] ?? {}) as Map);
    final byFacility = _list('byFacility');
    final valid = (p['valid'] as num?)?.toInt() ?? 0;
    final rows = (p['rows'] as num?)?.toInt() ?? 0;
    double t(String k) => (totals[k] as num?)?.toDouble() ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card([
          Text('Prévia de $_fileName',
              style: GoogleFonts.rajdhani(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text('$valid de $rows linhas válidas · ano ${widget.year}',
              style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 6),
          Text(
              'Escopo 1: ${_fmt.format(t('scope1'))} · Escopo 2: ${_fmt.format(t('scope2'))} · Escopo 3: ${_fmt.format(t('scope3'))}\nTotal: ${_fmt.format(t('total'))} tCO2e',
              style: const TextStyle(
                  color: _primary, fontWeight: FontWeight.w600, height: 1.4)),
          if (byFacility.isNotEmpty) ...[
            const SizedBox(height: 8),
            ...byFacility.map((f) => Text(
                '${f['facility']}: ${_fmt.format((f['total'] as num).toDouble())} tCO2e',
                style: const TextStyle(color: Colors.white54, fontSize: 12.5))),
          ],
        ]),
        if (problems.isNotEmpty)
          _card([
            ...problems.map((x) =>
                Text(x, style: const TextStyle(color: Colors.orangeAccent))),
          ]),
        if (errors.isNotEmpty)
          _card([
            Text('${errors.length} linha(s) com erro — nada será gravado',
                style: const TextStyle(
                    color: Colors.redAccent, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            ...errors.take(30).map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text('Linha ${e['line']}: ${e['message']}',
                      style: const TextStyle(color: Colors.white70, fontSize: 13)),
                )),
            if (errors.length > 30)
              Text('… e mais ${errors.length - 30}.',
                  style: const TextStyle(color: Colors.white54)),
            const SizedBox(height: 6),
            const Text('Corrija a planilha e escolha o arquivo de novo.',
                style: TextStyle(color: Colors.white54, fontSize: 12.5)),
          ]),
        if (warnings.isNotEmpty)
          _card([
            Text('${warnings.length} aviso(s)',
                style: const TextStyle(
                    color: Colors.amber, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            ...warnings.take(10).map((w) => Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text('Linha ${w['line']}: ${w['message']}',
                      style: const TextStyle(color: Colors.white60, fontSize: 12.5)),
                )),
            if (warnings.length > 10)
              Text('… e mais ${warnings.length - 10}.',
                  style: const TextStyle(color: Colors.white54)),
          ]),
        const SizedBox(height: 4),
        FilledButton.icon(
          onPressed: (_busy || errors.isNotEmpty || valid == 0) ? null : _confirm,
          style: FilledButton.styleFrom(
              backgroundColor: _primary,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 14)),
          icon: const Icon(Icons.playlist_add_check),
          label: Text('Importar $valid lançamentos',
              style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
        const SizedBox(height: 6),
        const Text(
            'Os dados são declarados pela empresa. Depois de importar, anexe as evidências (faturas, notas) a cada lançamento e rode a pré-validação.',
            style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.35)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Importar planilha',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.grey[900],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _card([
            Text('Muitas fontes? Importe de uma vez.',
                style: GoogleFonts.rajdhani(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text(
                'Uma linha por fonte de emissão, com categoria, unidade operacional, quantidade, fator e fonte do fator. Aceita CSV do Excel (separador ; ou ,). Até 150 linhas por arquivo. Você vê uma prévia antes de gravar.',
                style: TextStyle(color: Colors.white60, height: 1.4)),
            const SizedBox(height: 10),
            Wrap(spacing: 10, runSpacing: 8, children: [
              FilledButton.icon(
                onPressed: _busy ? null : _pick,
                style: FilledButton.styleFrom(
                    backgroundColor: _primary, foregroundColor: Colors.black),
                icon: const Icon(Icons.upload_file),
                label: const Text('Escolher planilha (.csv)'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _copyTemplate,
                icon: const Icon(Icons.content_copy, size: 18),
                label: const Text('Copiar modelo'),
              ),
            ]),
          ]),
          if (_busy) const Center(child: Padding(
              padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
          if (_problem != null)
            _card([
              Text(_problem!, style: const TextStyle(color: Colors.redAccent)),
            ]),
          if (_preview != null) _previewView(),
        ],
      ),
    );
  }
}
