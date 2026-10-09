// lib/screens/construction/construction_site_dashboard_screen.dart
import 'dart:convert';

import 'package:carbon/screens/construction/construction_claim_screen.dart';
import 'package:carbon/services/construction_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class ConstructionSiteDashboardScreen extends StatefulWidget {
  final String siteId;
  final String siteName;
  const ConstructionSiteDashboardScreen(
      {super.key, required this.siteId, required this.siteName});

  @override
  State<ConstructionSiteDashboardScreen> createState() =>
      _ConstructionSiteDashboardScreenState();
}

class _ConstructionSiteDashboardScreenState
    extends State<ConstructionSiteDashboardScreen> {
  late Future<Map<String, dynamic>> _future;
  final NumberFormat _fmt = NumberFormat('#,##0.00', 'pt_BR');
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _future = ConstructionService.summary(widget.siteId);
  }

  void _reload() {
    setState(() {
      _future = ConstructionService.summary(widget.siteId);
    });
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _importNfe() async {
    final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: ['xml'], withData: true);
    if (picked == null || picked.files.isEmpty) return;
    final bytes = picked.files.first.bytes;
    if (bytes == null) {
      _snack('Não consegui ler o arquivo.');
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await ConstructionService.importInvoice(
          widget.siteId, utf8.decode(bytes, allowMalformed: true));
      final calc = r['itemsCalculados'] ?? 0;
      final pend = r['itemsPendentes'] ?? 0;
      final sem = r['itemsSemFator'] ?? 0;
      final destOk = r['recipientMatches'] == true;
      _snack(
          'Nota importada: $calc item(ns) calculado(s), $pend aguardando peso, $sem sem fator.${destOk ? '' : ' Atenção: o destinatário da nota não bate com o seu CNPJ.'}');
      _reload();
    } on ConstructionException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _askWeight(Map<String, dynamic> item) async {
    final controller = TextEditingController();
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Peso de 1 ${item['unidade']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                '${item['descricao']}\nQuantidade na nota: ${item['qtd']} ${item['unidade']}'),
            const SizedBox(height: 8),
            const Text(
                'Use o peso da embalagem informado pelo fornecedor. Este valor fica marcado como declarado e pode ser auditado.',
                style: TextStyle(fontSize: 12, color: Colors.white54)),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Quantos kg tem 1 unidade?', suffixText: 'kg'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.of(ctx)
                .pop(double.tryParse(controller.text.replaceAll(',', '.'))),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (value == null || value <= 0) return;
    try {
      await ConstructionService.setItemWeight((item['chave'] ?? '').toString(),
          (item['nItem'] as num).toInt(), value);
      _reload();
    } on ConstructionException catch (e) {
      _snack(e.message);
    }
  }

  Future<void> _openClaim() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => ConstructionClaimScreen(siteId: widget.siteId)));
    if (ok == true) {
      _snack('Redução enviada para revisão da equipe.');
      _reload();
    }
  }

  BoxDecoration _card() => BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      );

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.siteName,
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(snapshot.error.toString(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 12),
                    ElevatedButton(
                        onPressed: _reload,
                        child: const Text('Tentar de novo')),
                  ],
                ),
              ),
            );
          }
          final s = snapshot.data ?? <String, dynamic>{};
          final site = ConstructionService.asMap(s['site']);
          final items = ConstructionService.asMap(s['items']);
          final claims = ConstructionService.asMap(s['claims']);
          final benchmark = ConstructionService.asMap(s['benchmark']);
          final byMaterial = ConstructionService.asList(s['byMaterial']);
          final pending = ConstructionService.asList(s['pendingItems']);
          final totalKg =
              ConstructionService.asDouble(s['totalEmissionKgCO2e']);
          final perM2 = s['kgCO2ePerM2'];
          final validated = s['factorsAllValidated'] == true;
          final mismatch = (s['recipientMismatchCount'] ?? 0) as num;

          return RefreshIndicator(
            onRefresh: () async {
              _reload();
              await _future;
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                    '${site['cidade'] ?? ''}/${site['uf'] ?? ''} · ${ConstructionService.asDouble(site['areaConstruidaM2']).toStringAsFixed(0)} m² · área verde preservada ${ConstructionService.asDouble(site['areaVerdePreservadaM2']).toStringAsFixed(0)} m²',
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 12.5)),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: _card(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('EMISSÃO MEDIDA · MATERIAIS',
                          style: GoogleFonts.rajdhani(
                              color: primary,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.2)),
                      const SizedBox(height: 8),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: totalKg / 1000),
                        duration: const Duration(milliseconds: 1200),
                        curve: Curves.easeOutCubic,
                        builder: (context, v, _) => Text(
                            '${_fmt.format(v)} tCO₂e',
                            style: GoogleFonts.orbitron(
                                color: Colors.white,
                                fontSize: 34,
                                fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(height: 6),
                      Text(
                          perM2 == null
                              ? 'Sem área para calcular por m².'
                              : '${_fmt.format(ConstructionService.asDouble(perM2))} kg CO₂e por m² (só materiais medidos)',
                          style: const TextStyle(
                              color: Colors.white60, fontSize: 13)),
                      const SizedBox(height: 10),
                      Text(
                          '${s['invoices'] ?? 0} nota(s) · ${items['calculados'] ?? 0} de ${items['total'] ?? 0} itens calculados · ${items['semFator'] ?? 0} sem fator cadastrado',
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12.5)),
                    ],
                  ),
                ),
                if (!validated || mismatch > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: Colors.amber.withValues(alpha: 0.4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!validated)
                          const Text(
                              'Fatores de emissão em validação técnica: trate como estimativa e não use em relatório externo ainda.',
                              style: TextStyle(
                                  color: Colors.amber, fontSize: 12.5)),
                        if (mismatch > 0)
                          Padding(
                            padding: EdgeInsets.only(top: validated ? 0 : 6),
                            child: Text(
                                '$mismatch nota(s) com destinatário diferente do CNPJ cadastrado. A equipe pode pedir esclarecimento.',
                                style: const TextStyle(
                                    color: Colors.amber, fontSize: 12.5)),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: _busy ? null : _importNfe,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.upload_file),
                  label: const Text('Importar nota fiscal (XML)'),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                ),
                if (pending.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('Itens aguardando peso',
                      style: GoogleFonts.rajdhani(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ...pending.map((it) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: _card(),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text((it['descricao'] ?? '').toString(),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 13.5)),
                                  Text('${it['qtd']} ${it['unidade']}',
                                      style: const TextStyle(
                                          color: Colors.white54, fontSize: 12)),
                                ],
                              ),
                            ),
                            TextButton(
                                onPressed: () => _askWeight(it),
                                child: const Text('Informar peso')),
                          ],
                        ),
                      )),
                ],
                if (byMaterial.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('Por material',
                      style: GoogleFonts.rajdhani(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ...byMaterial.map((m) {
                    final kg =
                        ConstructionService.asDouble(m['emissionKgCO2e']);
                    final share = totalKg > 0 ? kg / totalKg : 0.0;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(14),
                      decoration: _card(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                  child: Text((m['material'] ?? '').toString(),
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold))),
                              Text('${_fmt.format(kg / 1000)} tCO₂e',
                                  style: TextStyle(
                                      color: primary,
                                      fontWeight: FontWeight.bold)),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                                value: share.clamp(0.0, 1.0),
                                minHeight: 6,
                                backgroundColor: Colors.white12,
                                color: primary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                              '${_fmt.format(ConstructionService.asDouble(m['kgMaterial']) / 1000)} t de material',
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 12)),
                        ],
                      ),
                    );
                  }),
                ],
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: _card(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Referência do setor',
                          style: GoogleFonts.rajdhani(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(
                          '${_fmt.format(ConstructionService.asDouble(benchmark['tCO2ePerM2']))} tCO₂e/m² · ${benchmark['label'] ?? ''}',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13)),
                      const SizedBox(height: 4),
                      Text((benchmark['note'] ?? '').toString(),
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: _card(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Reduções e áreas preservadas',
                          style: GoogleFonts.rajdhani(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(
                          '${claims['pending'] ?? 0} em revisão · ${claims['approved'] ?? 0} aprovada(s) · ${claims['rejected'] ?? 0} recusada(s)',
                          style: const TextStyle(
                              color: Colors.white60, fontSize: 13)),
                      const SizedBox(height: 6),
                      const Text(
                          'Coins e créditos só existem depois da validação técnica, contra uma linha de base. O valor que você declara não vira saldo sozinho.',
                          style:
                              TextStyle(color: Colors.white54, fontSize: 12)),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _openClaim,
                        icon: const Icon(Icons.eco_outlined),
                        label: const Text('Registrar redução ou preservação'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }
}
