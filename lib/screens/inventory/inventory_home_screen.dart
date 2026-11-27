// lib/screens/inventory/inventory_home_screen.dart
//
// Inventário de emissões da empresa: valores DECLARADOS pela própria empresa,
// por escopo e categoria, com evidência anexa, totais, PDF e atalho de
// compensação. Mostra também, à parte, o que o app calculou pela frota.

import 'package:carbon/config/store_build.dart';
import 'package:carbon/providers/user_provider.dart';
import 'package:carbon/screens/company/corporate_bulk_purchase_screen.dart';
import 'package:carbon/screens/company/product/product_hub_screen.dart';
import 'package:carbon/screens/inventory/audit_service.dart';
import 'package:carbon/screens/inventory/company_access_screens.dart';
import 'package:carbon/screens/inventory/company_context.dart';
import 'package:carbon/screens/inventory/inventory_audit_screen.dart';
import 'package:carbon/screens/inventory/inventory_entry_screen.dart';
import 'package:carbon/screens/inventory/inventory_import_screen.dart';
import 'package:carbon/screens/inventory/inventory_models.dart';
import 'package:carbon/screens/inventory/sector_guide_screen.dart';
import 'package:carbon/screens/offsets/certified_offsets_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

class _FleetStats {
  final double tons;
  final int trips;
  const _FleetStats(this.tons, this.trips);
}

class InventoryHomeScreen extends StatefulWidget {
  /// true quando aberta por "Empresas que eu acesso" (mostra o botão de voltar).
  final bool standalone;
  const InventoryHomeScreen({super.key, this.standalone = false});

  @override
  State<InventoryHomeScreen> createState() => _InventoryHomeScreenState();
}

class _InventoryHomeScreenState extends State<InventoryHomeScreen> {
  static const Color _primary = Color(0xFF00BFFF);
  static const Color _card = Color(0xFF1E1C27);

  final NumberFormat _fmt = NumberFormat('#,##0.0', 'pt_BR');
  final NumberFormat _fmtInt = NumberFormat('#,##0', 'pt_BR');
  final NumberFormat _fmtQty = NumberFormat('#,##0.###', 'pt_BR');

  int? _year;
  Future<_FleetStats>? _fleetFuture;
  int _fleetYear = 0;
  bool _exporting = false;

  Future<_FleetStats> _loadFleet(String uid, int year) async {
    final snap = await FirebaseFirestore.instance
        .collection('trips')
        .where('companyId', isEqualTo: uid)
        .get();
    var kg = 0.0;
    var trips = 0;
    for (final d in snap.docs) {
      final data = d.data();
      // Só viagem aprovada pelo gestor entra no inventário (Escopo 1).
      final approval = (data['approvalStatus'] as String?) ?? 'approved';
      if (approval != 'approved') continue;
      final ts = data['endTime'] ?? data['createdAt'];
      if (ts is! Timestamp) continue;
      if (ts.toDate().year != year) continue;
      kg += (data['co2EmittedKg'] as num?)?.toDouble() ?? 0;
      trips++;
    }
    return _FleetStats(kg / 1000, trips);
  }

  Future<_FleetStats> _fleetFor(String uid, int year) {
    if (_fleetFuture == null || _fleetYear != year) {
      _fleetYear = year;
      _fleetFuture = _loadFleet(uid, year);
    }
    return _fleetFuture!;
  }

  List<String> _knownFacilities = const [];

  Future<void> _add(int year) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => InventoryEntryScreen(
            defaultYear: year, knownFacilities: _knownFacilities)));
  }

  Future<void> _import(int year) async {
    await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => InventoryImportScreen(year: year)));
  }

  Future<void> _edit(EmissionDeclaration e) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => InventoryEntryScreen(
            existing: e,
            defaultYear: e.year,
            knownFacilities: _knownFacilities)));
  }

  Future<void> _delete(EmissionDeclaration e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: const Text('Apagar esta fonte?',
            style: TextStyle(color: Colors.white)),
        content: Text(
            '${InventoryCatalog.labelOf(e.category)} — ${_fmt.format(e.tons)} tCO2e (${e.year})',
            style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Apagar',
                  style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await AuditService.call('deleteEmissionDeclaration', {'id': e.id});
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Erro ao apagar: ${AuditService.errorText(err)}'),
          backgroundColor: Colors.redAccent));
    }
  }

  Future<void> _exportPdf({
    required String uid,
    required int year,
    required List<EmissionDeclaration> items,
    required Map<int, double> byScope,
    required double total,
  }) async {
    final active = CompanyContext.current;
    final company = CompanyContext.isOwnCompany
        ? (context.read<UserProvider>().userName ?? 'Empresa')
        : (active.name.isNotEmpty ? active.name : 'Empresa');
    setState(() => _exporting = true);
    try {
      _FleetStats? fleet;
      try {
        // Frota é dado da conta da própria empresa; equipe convidada não a vê aqui.
        fleet = CompanyContext.isOwnCompany ? await _fleetFor(uid, year) : null;
      } catch (_) {
        fleet = null;
      }
      final today = DateFormat('dd/MM/yyyy').format(DateTime.now());

      pw.Widget row(String left, String right, {bool bold = false}) {
        return pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                  child: pw.Text(left,
                      style: pw.TextStyle(
                          fontSize: 10,
                          fontWeight:
                              bold ? pw.FontWeight.bold : pw.FontWeight.normal))),
              pw.SizedBox(width: 12),
              pw.Text(right,
                  style: pw.TextStyle(
                      fontSize: 10, fontWeight: pw.FontWeight.bold)),
            ],
          ),
        );
      }

      final children = <pw.Widget>[
        pw.Text('Inventario de emissoes declaradas - $company',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text('Ano $year - gerado em $today pela plataforma B2Y Carbon',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
        pw.SizedBox(height: 18),
      ];

      for (final scope in [1, 2, 3]) {
        final list = items.where((e) => e.scope == scope).toList();
        children.add(pw.Text('Escopo $scope',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)));
        children.add(pw.SizedBox(height: 4));
        if (list.isEmpty) {
          children.add(pw.Text('Nenhuma fonte declarada.',
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600)));
        }
        for (final e in list) {
          final ver = e.verification == 'third_party'
              ? 'verificado por ${e.verifier} (informado pela empresa)'
              : 'sem verificacao externa';
          final method = kMethodLabels[e.method] ?? e.method;
          children.add(row(
              '${InventoryCatalog.labelOf(e.category)}${e.facility.isEmpty ? '' : '\nUnidade: ${e.facility}'}\n$method; $ver${e.notes.isEmpty ? '' : '\nObs.: ${e.notes}'}${e.evidenceName.isEmpty ? '' : '\nEvidencia anexa: ${e.evidenceName}'}',
              '${_fmt.format(e.tons)} tCO2e'));
        }
        children.add(row('Subtotal do escopo $scope',
            '${_fmt.format(byScope[scope] ?? 0)} tCO2e',
            bold: true));
        children.add(pw.SizedBox(height: 12));
      }

      children.add(pw.Divider());
      children.add(row('Total declarado', '${_fmt.format(total)} tCO2e', bold: true));
      if (fleet != null && fleet.trips > 0) {
        children.add(pw.SizedBox(height: 8));
        children.add(pw.Text(
            'Frota (calculado pelo app a partir de ${fleet.trips} viagens, nao somado ao total acima): ${_fmt.format(fleet.tons)} tCO2e',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)));
      }
      children.add(pw.SizedBox(height: 16));
      children.add(pw.Text(
          'Aviso: os valores deste relatorio foram declarados pela propria empresa. A B2Y Carbon nao auditou, nao verificou e nao certifica este inventario, e nao e certificadora. Os fatores de emissao usados pelo app para a frota seguem em validacao tecnica. Nao use este documento como inventario auditado sem verificacao de terceiro.',
          style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600)));

      final doc = pw.Document();
      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (ctx) => children,
      ));

      await Printing.sharePdf(
        bytes: await doc.save(),
        filename:
            'inventario-emissoes-$year-${company.replaceAll(' ', '-').toLowerCase()}.pdf',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao gerar PDF: $e'),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _summary(int year, double total, Map<int, double> byScope) {
    Widget cell(String label, double v, Color c) => Expanded(
          child: Column(
            children: [
              Text(_fmt.format(v),
                  style: GoogleFonts.rajdhani(
                      fontSize: 22, fontWeight: FontWeight.bold, color: c)),
              Text(label,
                  style: const TextStyle(color: Colors.white60, fontSize: 12)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration:
          BoxDecoration(color: _card, borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          Text('Total declarado em $year',
              style: const TextStyle(color: Colors.white60, fontSize: 13)),
          const SizedBox(height: 4),
          Text('${_fmt.format(total)} tCO2e',
              style: GoogleFonts.rajdhani(
                  fontSize: 34, fontWeight: FontWeight.bold, color: _primary)),
          const SizedBox(height: 12),
          Row(children: [
            cell('Escopo 1', byScope[1] ?? 0, Colors.orangeAccent),
            cell('Escopo 2', byScope[2] ?? 0, Colors.amberAccent),
            cell('Escopo 3', byScope[3] ?? 0, Colors.lightGreenAccent),
          ]),
        ],
      ),
    );
  }

  Widget _notice() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white12),
      ),
      child: const Text(
        'Valores declarados pela sua empresa. Cada alteração fica na trilha de auditoria. A B2Y Carbon prepara o dossiê e a pré-validação, mas não audita nem certifica o inventário e não é certificadora: a verificação é feita por organismo independente.',
        style: TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.4),
      ),
    );
  }

  Widget _auditCard(int year) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.greenAccent.withAlpha(90)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.shield_outlined, color: Colors.greenAccent),
            const SizedBox(width: 10),
            Text('Auditoria e verificação',
                style: GoogleFonts.rajdhani(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 6),
          const Text(
            'Suba notas e documentos, rode a pré-validação, acompanhe a trilha de auditoria e gere o dossiê para enviar a um verificador independente.',
            style: TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => InventoryAuditScreen(year: year))),
            style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.greenAccent)),
            child: Text('Abrir auditoria de $year',
                style: const TextStyle(color: Colors.greenAccent)),
          ),
        ],
      ),
    );
  }

  Widget _productCard() {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.tealAccent.withAlpha(90)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.inventory_2_outlined, color: Colors.tealAccent),
            const SizedBox(width: 10),
            Text('Pegada do produto',
                style: GoogleFonts.rajdhani(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 6),
          const Text(
            'Envie as notas fiscais (XML) e a plataforma calcula a emissão de cada lote vendido, sem digitar nada. Gere uma declaração verificável para o seu comprador usar no Escopo 3 dele.',
            style: TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ProductHubScreen())),
            style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.tealAccent)),
            child: const Text('Abrir pegada do produto',
                style: TextStyle(color: Colors.tealAccent)),
          ),
        ],
      ),
    );
  }

  Widget _fleetCard(String uid, int year) {
    return FutureBuilder<_FleetStats>(
      future: _fleetFor(uid, year),
      builder: (context, snap) {
        final f = snap.data;
        if (f == null || f.trips == 0) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: _card, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              const Icon(Icons.local_shipping_outlined, color: Colors.white54),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Frota (calculado pelo app): ${_fmt.format(f.tons)} tCO2e em ${f.trips} viagens. Não está somado ao total declarado.',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _compensateCard(double total) {
    final coins = (total * 1000).round();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _primary.withAlpha(90)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Compensar com B2Y Coin',
              style: GoogleFonts.rajdhani(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            'Compensar 100% do declarado equivale a ${_fmtInt.format(coins)} B2Y Coins (1 coin = 1 kg de CO2). A compensação por coin fica registrada na plataforma. Para compensar com crédito de carbono certificado, peça uma cotação: o crédito é aposentado em registro externo, em nome da sua empresa.',
            style: const TextStyle(
                color: Colors.white60, fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 10),
          if (!kStoreBuild) ...[
            OutlinedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const CorporateBulkPurchaseScreen())),
              style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: _primary)),
              child: const Text('Comprar B2Y Coin em lote',
                  style: TextStyle(color: _primary)),
            ),
            const SizedBox(height: 8),
          ],
          ElevatedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => CertifiedOffsetsScreen(suggestedTonnes: total))),
            style: ElevatedButton.styleFrom(
                backgroundColor: _primary, foregroundColor: Colors.black),
            icon: const Icon(Icons.verified_outlined, size: 18),
            label: const Text('Crédito certificado: pedir cotação'),
          ),
        ],
      ),
    );
  }

  Widget _tile(EmissionDeclaration e, bool canWrite) {
    final method = kMethodLabels[e.method] ?? e.method;
    final ver = e.verification == 'third_party'
        ? 'Verificado por ${e.verifier} (informado pela empresa)'
        : 'Sem verificação externa';
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      decoration:
          BoxDecoration(color: _card, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            margin: const EdgeInsets.only(top: 2, right: 10),
            decoration: BoxDecoration(
              color: _primary.withAlpha(30),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text('E${e.scope}',
                style: const TextStyle(
                    color: _primary, fontSize: 12, fontWeight: FontWeight.bold)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(InventoryCatalog.labelOf(e.category),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                if (e.facility.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text('Unidade: ${e.facility}',
                        style: const TextStyle(
                            color: _primary, fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                Text('$method · $ver',
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 12)),
                if (e.activityQty != null && e.factor != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                        '${_fmtQty.format(e.activityQty!)} ${e.activityUnit} × fator ${_fmtQty.format(e.factor!)}',
                        style: const TextStyle(
                            color: Colors.white38, fontSize: 12)),
                  ),
                if (e.evidenceUrl.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 3),
                    child: Row(children: [
                      Icon(Icons.attach_file, size: 14, color: Colors.white38),
                      SizedBox(width: 2),
                      Text('Evidência anexa',
                          style:
                              TextStyle(color: Colors.white38, fontSize: 12)),
                    ]),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text('${_fmt.format(e.tons)} t',
                style: GoogleFonts.rajdhani(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold)),
          ),
          if (canWrite)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: Colors.white54, size: 20),
              color: Colors.grey[850],
              onSelected: (v) {
                if (v == 'edit') _edit(e);
                if (v == 'delete') _delete(e);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Editar')),
                PopupMenuItem(value: 'delete', child: Text('Apagar')),
              ],
            ),
        ],
      ),
    );
  }

  Widget _guideCard(int year) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _primary.withAlpha(90)),
      ),
      child: ListTile(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => SectorGuideScreen(
                year: year, knownFacilities: _knownFacilities))),
        leading: const Icon(Icons.route_outlined, color: _primary),
        title: Text('Guia do seu setor',
            style: GoogleFonts.rajdhani(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold)),
        subtitle: const Text(
            'O que levantar, quais documentos guardar e de onde vem cada fator',
            style: TextStyle(color: Colors.white60, fontSize: 12.5)),
        trailing: const Icon(Icons.chevron_right, color: Colors.white38),
      ),
    );
  }

  Widget _limitedBanner(ActiveCompany a) {
    final until = a.expiresAtMs == null
        ? ''
        : ' até ${DateFormat('dd/MM/yyyy').format(DateTime.fromMillisecondsSinceEpoch(a.expiresAtMs!))}';
    final doing = <String>[
      if (a.canDocuments) 'anexar documentos',
      if (a.canValidate) 'rodar a pré-validação',
      if (a.canSubmit) 'enviar para verificação',
    ];
    final text = doing.isEmpty
        ? 'Perfil ${a.roleLabel}$until. Você consulta inventário, documentos, dossiê e trilha, sem alterar nada.'
        : 'Perfil ${a.roleLabel}$until. Você não lança fontes, mas pode ${doing.join(', ')}.';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.lightBlueAccent.withAlpha(20),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.lightBlueAccent.withAlpha(90)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.visibility_outlined, color: Colors.lightBlueAccent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: const TextStyle(
                    color: Colors.white70, fontSize: 12.5, height: 1.4)),
          ),
        ],
      ),
    );
  }

  Widget _empty(bool canWrite) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(22),
      decoration:
          BoxDecoration(color: _card, borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          const Icon(Icons.fact_check_outlined, color: _primary, size: 42),
          const SizedBox(height: 12),
          Text('Nenhuma fonte declarada neste ano',
              textAlign: TextAlign.center,
              style: GoogleFonts.rajdhani(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(
            canWrite
                ? 'Toque em "Adicionar fonte" e informe as emissões da empresa por escopo (1, 2 e 3), com quantidade, fator e documentos. Depois rode a pré-validação e gere o dossiê para o verificador.'
                : 'A equipe da empresa ainda não lançou fontes neste ano.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const Scaffold(
          body: Center(child: Text('Faça login para continuar.')));
    }
    final active = CompanyContext.current;
    final uid = active.companyId;
    final own = CompanyContext.isOwnCompany;

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('emission_declarations')
          .where('companyId', isEqualTo: uid)
          .snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Scaffold(
            backgroundColor: Colors.grey[900],
            appBar: AppBar(
                title: const Text('Inventário'),
                backgroundColor: Colors.grey[900],
                automaticallyImplyLeading: false),
            body: const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Não foi possível carregar o inventário. Verifique a conexão e tente de novo.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return Scaffold(
            backgroundColor: Colors.grey[900],
            body: const Center(
                child: CircularProgressIndicator(color: _primary)),
          );
        }

        final all =
            snap.data!.docs.map(EmissionDeclaration.fromDoc).toList();
        final nowYear = DateTime.now().year;
        final dataYears = all.map((e) => e.year).toSet().toList()
          ..sort((a, b) => b.compareTo(a));
        final years = <int>{...dataYears, nowYear, nowYear - 1, nowYear - 2}
            .toList()
          ..sort((a, b) => b.compareTo(a));
        final year =
            _year ?? (dataYears.isNotEmpty ? dataYears.first : nowYear - 1);

        final items = all.where((e) => e.year == year).toList()
          ..sort((a, b) {
            final s = a.scope.compareTo(b.scope);
            return s != 0 ? s : a.category.compareTo(b.category);
          });
        final byScope = <int, double>{1: 0, 2: 0, 3: 0};
        for (final e in items) {
          byScope[e.scope] = (byScope[e.scope] ?? 0) + e.tons;
        }
        final total = byScope.values.fold<double>(0, (a, b) => a + b);
        _knownFacilities = (all
                .map((e) => e.facility)
                .where((f) => f.isNotEmpty)
                .toSet()
                .toList())
          ..sort();

        return Scaffold(
          backgroundColor: Colors.grey[900],
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Inventário de emissões',
                    style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
                if (!own)
                  Text(
                      '${active.name.isEmpty ? 'Empresa' : active.name} · ${active.roleLabel}',
                      style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white60,
                          fontWeight: FontWeight.normal)),
              ],
            ),
            backgroundColor: Colors.grey[900],
            automaticallyImplyLeading: widget.standalone,
            actions: [
              if (active.canWrite)
                IconButton(
                  tooltip: 'Importar planilha',
                  icon: const Icon(Icons.upload_file),
                  onPressed: () => _import(year),
                ),
              _exporting
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2)))
                  : IconButton(
                      tooltip: 'Exportar PDF',
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      onPressed: items.isEmpty
                          ? null
                          : () => _exportPdf(
                              uid: uid,
                              year: year,
                              items: items,
                              byScope: byScope,
                              total: total),
                    ),
              if (!widget.standalone)
                IconButton(
                  tooltip: (active.canTeam || active.canRoles)
                      ? 'Equipe e acessos'
                      : 'Empresas que eu acesso',
                  icon: const Icon(Icons.group_outlined),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => (active.canTeam || active.canRoles)
                          ? const CompanyTeamScreen()
                          : const MyCompaniesScreen())),
                ),
            ],
          ),
          floatingActionButton: !active.canWrite
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _add(year),
                  backgroundColor: _primary,
                  foregroundColor: Colors.black,
                  icon: const Icon(Icons.add),
                  label: const Text('Adicionar fonte',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
            children: [
              Row(
                children: [
                  const Text('Ano',
                      style: TextStyle(color: Colors.white60, fontSize: 14)),
                  const SizedBox(width: 12),
                  DropdownButton<int>(
                    value: year,
                    dropdownColor: Colors.grey[850],
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                    underline: Container(height: 1, color: Colors.white24),
                    items: years
                        .map((y) =>
                            DropdownMenuItem(value: y, child: Text('$y')))
                        .toList(),
                    onChanged: (v) => setState(() => _year = v),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _summary(year, total, byScope),
              const SizedBox(height: 12),
              _notice(),
              if (!active.canWrite) _limitedBanner(active),
              _guideCard(year),
              _auditCard(year),
              if (own) _productCard(),
              if (own) _fleetCard(uid, year),
              if (total > 0 && active.isOwner) _compensateCard(total),
              if (items.isEmpty) _empty(active.canWrite),
              ...items.map((e) => _tile(e, active.canWrite)),
            ],
          ),
        );
      },
    );
  }
}
