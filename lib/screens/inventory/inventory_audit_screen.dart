// lib/screens/inventory/inventory_audit_screen.dart
//
// Auditoria do inventário: pré-validação automática, documentos de evidência
// (com hash SHA-256 calculado no servidor) e trilha de auditoria encadeada.
// Daqui a empresa gera o dossiê em PDF e o envia para verificação
// independente. A B2Y Carbon NÃO audita nem certifica.

import 'package:carbon/screens/inventory/audit_service.dart';
import 'package:carbon/screens/inventory/company_context.dart';
import 'package:carbon/screens/inventory/inventory_dossier.dart';
import 'package:carbon/screens/inventory/inventory_models.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

const Color _kPrimary = Color(0xFF00BFFF);
const Color _kCard = Color(0xFF1E1C27);

void _toast(BuildContext context, String msg,
    {Color color = Colors.orangeAccent}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(msg), backgroundColor: color));
}

class InventoryAuditScreen extends StatelessWidget {
  final int year;
  const InventoryAuditScreen({super.key, required this.year});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const Scaffold(
          body: Center(child: Text('Faça login para continuar.')));
    }
    final company = CompanyContext.current;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: Colors.grey[900],
        appBar: AppBar(
          title: Text('Auditoria · $year',
              style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
          backgroundColor: Colors.grey[900],
          bottom: const TabBar(
            indicatorColor: _kPrimary,
            labelColor: _kPrimary,
            unselectedLabelColor: Colors.white54,
            tabs: [
              Tab(text: 'Validação'),
              Tab(text: 'Documentos'),
              Tab(text: 'Trilha'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _ValidationTab(uid: company.companyId, year: year, company: company),
            _DocumentsTab(uid: company.companyId, year: year, company: company),
            _TrailTab(uid: company.companyId),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Aba 1: pré-validação, dossiê e envio
// ---------------------------------------------------------------------------

class _ValidationTab extends StatefulWidget {
  final String uid;
  final int year;
  final ActiveCompany company;
  const _ValidationTab(
      {required this.uid, required this.year, required this.company});

  @override
  State<_ValidationTab> createState() => _ValidationTabState();
}

class _ValidationTabState extends State<_ValidationTab> {
  bool _running = false;
  bool _generating = false;
  bool _submitting = false;
  List<AuditFinding>? _findings;
  int _errors = 0;
  int _warnings = 0;
  int _infos = 0;

  Future<void> _run() async {
    setState(() => _running = true);
    try {
      final res = await AuditService.call(
          'runInventoryValidation', {'year': widget.year});
      final list = (res['findings'] is List) ? res['findings'] as List : [];
      if (!mounted) return;
      setState(() {
        _findings = list
            .whereType<Map>()
            .map((m) => AuditFinding.fromMap(m))
            .toList();
        _errors = (res['errors'] as num?)?.toInt() ?? 0;
        _warnings = (res['warnings'] as num?)?.toInt() ?? 0;
        _infos = (res['infos'] as num?)?.toInt() ?? 0;
      });
    } catch (e) {
      _toast(context, 'Não foi possível validar: ${AuditService.errorText(e)}',
          color: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _dossier() async {
    setState(() => _generating = true);
    try {
      final res =
          await AuditService.call('getInventoryDossier', {'year': widget.year});
      await shareInventoryDossier(res);
    } catch (e) {
      _toast(context, 'Não foi possível gerar o dossiê: ${AuditService.errorText(e)}',
          color: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _submit() async {
    final noteController = TextEditingController();
    final verifierController = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: const Text('Enviar para verificação',
            style: TextStyle(color: Colors.white)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'O dossiê de ${widget.year} fica registrado como enviado, com o hash do conteúdo. A equipe B2Y acompanha o encaminhamento a um organismo de verificação independente. A verificação e qualquer certificação são feitas por esse organismo, não pela B2Y Carbon.',
                style: const TextStyle(
                    color: Colors.white70, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: verifierController,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Verificador de preferência (opcional)',
                  labelStyle: TextStyle(color: Colors.white54),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: noteController,
                maxLines: 3,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Observação (opcional)',
                  labelStyle: TextStyle(color: Colors.white54),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Enviar')),
        ],
      ),
    );
    final note = noteController.text.trim();
    final verifier = verifierController.text.trim();
    if (ok != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      final res = await AuditService.call('submitInventoryForVerification', {
        'year': widget.year,
        'note': note,
        'preferredVerifier': verifier,
      });
      final hash = (res['packageHash'] ?? '').toString();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.grey[900],
          title: const Text('Dossiê enviado',
              style: TextStyle(color: Colors.white)),
          content: Text(
            'Hash do pacote:\n$hash\n\nGuarde este código. Ele identifica exatamente o conteúdo enviado.',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          actions: [
            TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: hash));
                  Navigator.of(ctx).pop();
                },
                child: const Text('Copiar e fechar')),
          ],
        ),
      );
    } catch (e) {
      _toast(context, AuditService.errorText(e), color: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _statusCard() {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('inventory_cycles')
          .doc('${widget.uid}_${widget.year}')
          .snapshots(),
      builder: (context, snap) {
        final d = snap.data?.data();
        final status = (d?['status'] ?? 'draft').toString();
        final submitted = status == 'submitted_for_verification';
        final hash = (d?['packageHash'] ?? '').toString();
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _kCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: submitted ? Colors.greenAccent.withAlpha(110) : Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(submitted ? Icons.verified_outlined : Icons.edit_note,
                    color: submitted ? Colors.greenAccent : Colors.white54),
                const SizedBox(width: 10),
                Text(submitted ? 'Enviado para verificação' : 'Rascunho',
                    style: GoogleFonts.rajdhani(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.bold)),
              ]),
              const SizedBox(height: 6),
              Text(
                submitted
                    ? 'Hash do pacote: ${hash.length > 20 ? '${hash.substring(0, 20)}…' : hash}'
                    : 'Corrija os apontamentos, anexe os documentos e envie o dossiê quando estiver pronto.',
                style: const TextStyle(color: Colors.white60, fontSize: 12.5),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _chip(String label, int n, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
              color: c.withAlpha(25), borderRadius: BorderRadius.circular(10)),
          child: Column(children: [
            Text('$n',
                style: GoogleFonts.rajdhani(
                    color: c, fontSize: 22, fontWeight: FontWeight.bold)),
            Text(label,
                style: const TextStyle(color: Colors.white60, fontSize: 12)),
          ]),
        ),
      );

  Widget _findingTile(AuditFinding f) {
    final color = f.severity == 'error'
        ? Colors.redAccent
        : f.severity == 'warning'
            ? Colors.orangeAccent
            : Colors.lightBlueAccent;
    final icon = f.severity == 'error'
        ? Icons.error_outline
        : f.severity == 'warning'
            ? Icons.warning_amber_rounded
            : Icons.info_outline;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: _kCard, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(f.message,
                style: const TextStyle(
                    color: Colors.white70, fontSize: 13, height: 1.35)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = _running || _generating || _submitting;
    final findings = _findings;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _statusCard(),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withAlpha(10),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white12),
          ),
          child: const Text(
            'A pré-validação é automática: confere completude, coerência do cálculo, documentos e variação frente ao ano anterior. Ela não substitui a verificação independente. A B2Y Carbon não audita nem certifica.',
            style: TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.4),
          ),
        ),
        const SizedBox(height: 14),
        if (!widget.company.canValidate)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white12),
            ),
            child: Row(children: [
              const Icon(Icons.visibility_outlined,
                  color: Colors.white54, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Perfil ${widget.company.roleLabel}: você consulta o dossiê e a trilha, mas não roda a pré-validação.',
                  style: const TextStyle(
                      color: Colors.white60, fontSize: 12.5, height: 1.4),
                ),
              ),
            ]),
          ),
        if (widget.company.canValidate)
        ElevatedButton.icon(
          onPressed: busy ? null : _run,
          icon: _running
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.rule, color: Colors.black),
          label: const Text('Rodar pré-validação',
              style: TextStyle(fontWeight: FontWeight.bold, color: Colors.black)),
          style: ElevatedButton.styleFrom(
              backgroundColor: _kPrimary,
              padding: const EdgeInsets.symmetric(vertical: 14)),
        ),
        if (findings != null) ...[
          const SizedBox(height: 14),
          Row(children: [
            _chip('Erros', _errors, Colors.redAccent),
            const SizedBox(width: 8),
            _chip('Avisos', _warnings, Colors.orangeAccent),
            const SizedBox(width: 8),
            _chip('Infos', _infos, Colors.lightBlueAccent),
          ]),
          if (findings.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 14),
              child: Text('Nenhum apontamento. O dossiê está pronto para envio.',
                  style: TextStyle(color: Colors.greenAccent)),
            ),
          ...findings.map(_findingTile),
        ],
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: busy ? null : _dossier,
          icon: _generating
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.picture_as_pdf_outlined, color: _kPrimary),
          label: const Text('Gerar dossiê em PDF',
              style: TextStyle(color: _kPrimary)),
          style: OutlinedButton.styleFrom(
              side: const BorderSide(color: _kPrimary),
              padding: const EdgeInsets.symmetric(vertical: 14)),
        ),
        const SizedBox(height: 10),
        if (widget.company.canSubmit)
        OutlinedButton.icon(
          onPressed: busy ? null : _submit,
          icon: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.send_outlined, color: Colors.greenAccent),
          label: const Text('Enviar para verificação independente',
              style: TextStyle(color: Colors.greenAccent)),
          style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Colors.greenAccent),
              padding: const EdgeInsets.symmetric(vertical: 14)),
        ),
        const SizedBox(height: 6),
        Text(
          widget.company.canSubmit
              ? 'O envio só é liberado quando não há erros na pré-validação.'
              : 'O envio para verificação é feito por quem tem a permissão de aprovar e enviar.',
          style: const TextStyle(color: Colors.white38, fontSize: 12),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Aba 2: documentos
// ---------------------------------------------------------------------------

class _DocumentsTab extends StatefulWidget {
  final String uid;
  final int year;
  final ActiveCompany company;
  const _DocumentsTab(
      {required this.uid, required this.year, required this.company});

  @override
  State<_DocumentsTab> createState() => _DocumentsTabState();
}

class _DocumentsTabState extends State<_DocumentsTab> {
  bool _uploading = false;

  Future<List<EmissionDeclaration>> _declarations() async {
    final snap = await FirebaseFirestore.instance
        .collection('emission_declarations')
        .where('companyId', isEqualTo: widget.uid)
        .get();
    return snap.docs
        .map(EmissionDeclaration.fromDoc)
        .where((d) => d.year == widget.year)
        .toList();
  }

  Future<void> _upload() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: AuditService.allowedExtensions,
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    if (f.bytes == null) return;
    if (f.size > AuditService.maxBytes) {
      if (mounted) _toast(context, 'Arquivo muito grande. O limite é 20 MB.');
      return;
    }
    final decls = await _declarations();
    if (!mounted) return;

    var docType = 'nota_fiscal';
    String declarationId = '';
    final descController = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: Colors.grey[900],
          title: Text(f.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: docType,
                  isExpanded: true,
                  dropdownColor: Colors.grey[850],
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'Tipo do documento',
                      labelStyle: TextStyle(color: Colors.white54)),
                  items: kDocTypeLabels.entries
                      .map((e) =>
                          DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) => setLocal(() => docType = v ?? docType),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: declarationId,
                  isExpanded: true,
                  dropdownColor: Colors.grey[850],
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'Vincular a um lançamento',
                      labelStyle: TextStyle(color: Colors.white54)),
                  items: [
                    const DropdownMenuItem(
                        value: '', child: Text('Material de apoio (sem vínculo)')),
                    ...decls.map((d) => DropdownMenuItem(
                        value: d.id,
                        child: Text(InventoryCatalog.labelOf(d.category),
                            overflow: TextOverflow.ellipsis))),
                  ],
                  onChanged: (v) => setLocal(() => declarationId = v ?? ''),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: descController,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'Descrição (opcional)',
                      labelStyle: TextStyle(color: Colors.white54)),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancelar')),
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Enviar')),
          ],
        ),
      ),
    );
    final description = descController.text.trim();
    if (ok != true || !mounted) return;

    setState(() => _uploading = true);
    try {
      final r = await AuditService.uploadAndRegister(
        uid: widget.uid,
        fileName: f.name,
        bytes: f.bytes!,
        year: widget.year,
        docType: docType,
        declarationId: declarationId,
        description: description,
      );
      if (!mounted) return;
      if ((r['duplicateOf'] ?? '').toString().isNotEmpty) {
        _toast(context,
            'Enviado. Este arquivo tem o mesmo conteúdo de um documento anterior.');
      } else {
        _toast(context, 'Documento registrado na trilha.',
            color: Colors.green);
      }
    } catch (e) {
      _toast(context, 'Erro ao enviar: ${AuditService.errorText(e)}',
          color: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _open(AuditDocument d) async {
    try {
      final url =
          await FirebaseStorage.instance.ref(d.storagePath).getDownloadURL();
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) _toast(context, 'Não foi possível abrir: $e');
    }
  }

  Future<void> _remove(AuditDocument d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: const Text('Remover documento?',
            style: TextStyle(color: Colors.white)),
        content: Text(
            '${d.fileName}\n\nO arquivo é apagado, mas a remoção fica registrada na trilha de auditoria.',
            style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Remover',
                  style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await AuditService.call('removeAuditDocument', {'documentId': d.id});
    } catch (e) {
      if (mounted) _toast(context, AuditService.errorText(e), color: Colors.redAccent);
    }
  }

  Widget _tile(AuditDocument d) {
    final date = d.uploadedAt == null
        ? ''
        : DateFormat('dd/MM/yyyy HH:mm').format(d.uploadedAt!.toLocal());
    final shortHash =
        d.sha256.length > 16 ? '${d.sha256.substring(0, 16)}…' : d.sha256;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      decoration:
          BoxDecoration(color: _kCard, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2, right: 12),
            child: Icon(Icons.description_outlined, color: _kPrimary),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d.fileName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                    '${kDocTypeLabels[d.docType] ?? d.docType} · ${formatBytes(d.size)}${d.declarationId.isEmpty ? ' · apoio' : ' · vinculado'}',
                    style: const TextStyle(color: Colors.white54, fontSize: 12)),
                Text('SHA-256 $shortHash',
                    style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 11.5,
                        fontFamily: 'monospace')),
                if (date.isNotEmpty)
                  Text(date,
                      style:
                          const TextStyle(color: Colors.white38, fontSize: 11.5)),
              ],
            ),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white54, size: 20),
            color: Colors.grey[850],
            onSelected: (v) {
              if (v == 'open') _open(d);
              if (v == 'copy') {
                Clipboard.setData(ClipboardData(text: d.sha256));
                _toast(context, 'Hash copiado.', color: Colors.green);
              }
              if (v == 'remove') _remove(d);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'open', child: Text('Abrir')),
              const PopupMenuItem(value: 'copy', child: Text('Copiar hash')),
              if (widget.company.canDocuments)
                const PopupMenuItem(value: 'remove', child: Text('Remover')),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: !widget.company.canDocuments
          ? null
          : FloatingActionButton.extended(
        onPressed: _uploading ? null : _upload,
        backgroundColor: _kPrimary,
        foregroundColor: Colors.black,
        icon: _uploading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.upload_file),
        label: const Text('Enviar documento',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('audit_documents')
            .where('companyId', isEqualTo: widget.uid)
            .snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(
                child: Text('Não foi possível carregar os documentos.',
                    style: TextStyle(color: Colors.white70)));
          }
          if (!snap.hasData) {
            return const Center(
                child: CircularProgressIndicator(color: _kPrimary));
          }
          final docs = snap.data!.docs
              .map(AuditDocument.fromDoc)
              .where((d) => d.year == widget.year)
              .toList()
            ..sort((a, b) => (b.uploadedAt ?? DateTime(2000))
                .compareTo(a.uploadedAt ?? DateTime(2000)));
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white12),
                ),
                child: const Text(
                  'Suba notas fiscais, faturas de energia, controles de abastecimento, MTR, laudos e planilhas (PDF, imagem, CSV, XML ou XLSX, até 20 MB). O servidor calcula o hash SHA-256 de cada arquivo e registra o envio na trilha.',
                  style: TextStyle(
                      color: Colors.white60, fontSize: 12.5, height: 1.4),
                ),
              ),
              if (docs.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Center(
                    child: Text('Nenhum documento neste ano.',
                        style: TextStyle(color: Colors.white54)),
                  ),
                ),
              ...docs.map(_tile),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Aba 3: trilha de auditoria
// ---------------------------------------------------------------------------

class _TrailTab extends StatefulWidget {
  final String uid;
  const _TrailTab({required this.uid});

  @override
  State<_TrailTab> createState() => _TrailTabState();
}

class _TrailTabState extends State<_TrailTab> {
  bool _loading = true;
  String? _error;
  List<AuditEventView> _events = [];
  Map<String, dynamic>? _integrity;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await AuditService.call('getAuditTrail', {'limit': 150});
      final list = (res['events'] is List) ? res['events'] as List : [];
      if (!mounted) return;
      setState(() {
        _events = list
            .whereType<Map>()
            .map((m) => AuditEventView.fromMap(m))
            .toList();
        _integrity = res['integrity'] is Map
            ? Map<String, dynamic>.from(res['integrity'] as Map)
            : null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = AuditService.errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _integrityBanner() {
    final i = _integrity;
    if (i == null) return const SizedBox.shrink();
    final ok = i['ok'] == true;
    final count = (i['count'] as num?)?.toInt() ?? 0;
    final headHash = (i['headHash'] ?? '').toString();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (ok ? Colors.greenAccent : Colors.redAccent).withAlpha(20),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: (ok ? Colors.greenAccent : Colors.redAccent).withAlpha(110)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(ok ? Icons.lock_outline : Icons.gpp_bad_outlined,
              color: ok ? Colors.greenAccent : Colors.redAccent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              ok
                  ? 'Cadeia íntegra: $count eventos conferidos. Último hash ${headHash.length > 14 ? '${headHash.substring(0, 14)}…' : headHash}'
                  : 'A cadeia apresenta inconsistência no evento ${i['brokenAt']} (${i['reason']}).',
              style: const TextStyle(
                  color: Colors.white70, fontSize: 12.5, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(AuditEventView e) {
    final date = e.at == null ? '' : DateFormat('dd/MM/yyyy HH:mm').format(e.at!);
    final shortHash = e.hash.length > 12 ? '${e.hash.substring(0, 12)}…' : e.hash;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration:
          BoxDecoration(color: _kCard, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            padding: const EdgeInsets.symmetric(vertical: 4),
            margin: const EdgeInsets.only(right: 10),
            decoration: BoxDecoration(
                color: _kPrimary.withAlpha(30),
                borderRadius: BorderRadius.circular(8)),
            child: Text('#${e.seq}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: _kPrimary, fontSize: 12, fontWeight: FontWeight.bold)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(kEventLabels[e.type] ?? e.type,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600)),
                if (e.summary.isNotEmpty)
                  Text(e.summary,
                      style: const TextStyle(color: Colors.white60, fontSize: 12.5)),
                if (e.actorName.isNotEmpty)
                  Text(
                      'Por ${e.actorName}${e.actorTitle.isEmpty ? '' : ' · ${e.actorTitle}'} · ${e.actorRoleLabel.isNotEmpty ? e.actorRoleLabel : ActiveCompany.roleLabelOf(e.actorRole)}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 2),
                Text('$date · hash $shortHash',
                    style: const TextStyle(color: Colors.white38, fontSize: 11.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: _kPrimary));
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('Tentar de novo')),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _integrityBanner(),
          const SizedBox(height: 6),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text(
              'Cada ação (lançamento, documento, validação, envio) vira um evento com data, hora e o hash do evento anterior. Os eventos são gravados pelo servidor e não podem ser alterados pelo app.',
              style: TextStyle(color: Colors.white54, fontSize: 12.5, height: 1.4),
            ),
          ),
          if (_events.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Center(
                  child: Text('Ainda não há eventos.',
                      style: TextStyle(color: Colors.white54))),
            ),
          ..._events.map(_tile),
        ],
      ),
    );
  }
}
