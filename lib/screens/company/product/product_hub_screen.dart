// lib/screens/company/product/product_hub_screen.dart
//
// Pegada do Produto: ficha do produto (uma vez) + notas fiscais em XML
// (nada digitado) + declaração verificável para o comprador. Mostra também
// duas conferências de coerência: balanço de massa do alumínio e ficha dos
// produtos x inventário da fábrica.

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../incentives/incentives_common.dart';
import '../incentives/incentives_hub_screen.dart';
import 'product_declaration_pdf.dart';
import 'product_form_screen.dart';

class _Followup {
  final String sku;
  final String name;
  final String unit;
  final String xml;
  const _Followup(this.sku, this.name, this.unit, this.xml);
}

String _reasonText(String r) {
  switch (r) {
    case 'sem_ficha':
      return 'Sem ficha de produto';
    case 'arquivado':
      return 'Produto arquivado';
    case 'unidade_diferente':
      return 'Unidade da nota diferente da ficha';
    case 'quantidade_invalida':
      return 'Quantidade inválida';
    case 'servico':
      return 'Serviço ou item sem NCM de mercadoria';
    case 'unidade_nao_suportada':
      return 'Unidade não suportada (use KG ou T)';
    default:
      return r;
  }
}

class ProductHubScreen extends StatefulWidget {
  const ProductHubScreen({super.key});

  @override
  State<ProductHubScreen> createState() => _ProductHubScreenState();
}

class _ProductHubScreenState extends State<ProductHubScreen> {
  Map<String, dynamic>? _hub;
  bool _loading = true;
  bool _importing = false;
  String? _error;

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
      final h = await incCall('getProductHub');
      if (!mounted) return;
      setState(() {
        _hub = h;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = incError(e);
        _loading = false;
      });
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg), backgroundColor: error ? Colors.redAccent : null));
  }

  Future<void> _openForm(
      {Map<String, dynamic>? product,
      String? sku,
      String? name,
      String? unit}) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => ProductFormScreen(
            product: product,
            prefillSku: sku,
            prefillName: name,
            prefillUnit: unit)));
    if (ok == true) await _load();
  }

  Future<void> _importXml() async {
    if (_importing) return;
    FilePickerResult? res;
    try {
      res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xml'],
        allowMultiple: true,
        withData: true,
      );
    } catch (_) {
      _snack('Não consegui abrir o seletor de arquivos.', error: true);
      return;
    }
    if (res == null || res.files.isEmpty) return;
    if (res.files.length > 20) {
      _snack('Envie até 20 notas por vez.', error: true);
      return;
    }
    setState(() => _importing = true);
    final results = <Map<String, dynamic>>[];
    final xmls = <String, String>{};
    for (final f in res.files) {
      final bytes = f.bytes;
      if (bytes == null) {
        results.add({'file': f.name, 'error': 'Não consegui ler o arquivo.'});
        continue;
      }
      final xml = utf8.decode(bytes, allowMalformed: true);
      try {
        final r = await incCall('importNfeXml', {'xml': xml});
        results.add({'file': f.name, ...r});
        xmls[f.name] = xml;
      } catch (e) {
        results.add({'file': f.name, 'error': incError(e)});
      }
    }
    if (!mounted) return;
    setState(() => _importing = false);
    await _load();
    if (!mounted) return;
    final follow = await showModalBottomSheet<_Followup>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kIncCard,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _ImportResultSheet(results: results, xmls: xmls),
    );
    if (follow == null || !mounted) return;
    final before = (_hub?['products'] as List?)?.length ?? 0;
    await _openForm(sku: follow.sku, name: follow.name, unit: follow.unit);
    if (!mounted) return;
    final after = (_hub?['products'] as List?)?.length ?? 0;
    if (after > before) {
      try {
        final r = await incCall('importNfeXml', {'xml': follow.xml});
        final n = (r['imported'] as List?)?.length ?? 0;
        _snack(n > 0
            ? 'Nota reenviada: $n lote(s) calculado(s).'
            : 'Nota reenviada.');
        await _load();
      } catch (e) {
        _snack(incError(e), error: true);
      }
    }
  }

  Future<void> _declare(Map<String, dynamic> inv) async {
    try {
      final r = await incCall('createDeclaration', {'chave': inv['chave']});
      if (!mounted) return;
      final code = (r['code'] ?? '').toString();
      await shareProductDeclaration(
          code: code, declaration: incMap(r['declaration']));
      if (r['replaced'] == true) {
        _snack('A nota mudou: gerei um novo código e o anterior foi revogado.');
      }
      await _load();
    } catch (e) {
      _snack(incError(e), error: true);
    }
  }

  Future<void> _revoke(String code) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kIncCard,
        title: const Text('Revogar este código?',
            style: TextStyle(color: Colors.white)),
        content: const Text(
            'O comprador deixa de conseguir validar essa declaração. Você pode gerar outra depois.',
            style: TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Revogar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await incCall('revokeDeclaration', {'code': code});
      _snack('Código revogado.');
      await _load();
    } catch (e) {
      _snack(incError(e), error: true);
    }
  }

  // Exporta a declaração no formato do modelo de dados PACT (rascunho, ainda não validado contra o esquema oficial).
  Future<void> _exportPact(String code) async {
    try {
      final r = await incCall('exportPactFootprint', {'code': code});
      final conf = incMap(r['conformance']);
      final text = const JsonEncoder.withIndent('  ')
          .convert({'footprints': r['footprints'], 'conformance': conf});
      await Clipboard.setData(ClipboardData(text: text));
      _snack(
          'PACT copiado (${incList(r['footprints']).length} item(ns)). Rascunho: conformidade parcial, falta validar com o esquema oficial.');
    } catch (e) {
      _snack(incError(e), error: true);
    }
  }

  Future<void> _voidInvoice(Map<String, dynamic> inv) async {
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kIncCard,
        title: const Text('Anular nota', style: TextStyle(color: Colors.white)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
              'Use quando a nota foi cancelada ou importada por engano. O histórico fica registrado e a declaração desta nota é revogada.',
              style: TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(labelText: 'Motivo'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
              child: const Text('Anular')),
        ],
      ),
    );
    ctrl.dispose();
    if (reason == null || reason.length < 3) return;
    try {
      await incCall('voidInvoice', {'chave': inv['chave'], 'reason': reason});
      _snack('Nota anulada.');
      await _load();
    } catch (e) {
      _snack(incError(e), error: true);
    }
  }

  void _openInvoice(Map<String, dynamic> inv) {
    final items = incList(inv['items']);
    final code = inv['declarationCode']?.toString();
    final active = ((inv['active'] as num?) ?? 0) > 0;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kIncCard,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: SingleChildScrollView(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Nota ${inv['invoiceNumber']} • ${inv['buyerName']}',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                      '${incInt(inv['units'] as num?)} unidades • ${incKg(inv['totalKg'] as num?)}',
                      style: const TextStyle(
                          color: kIncPrimary, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 12),
                  ...items.map((i) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(children: [
                          Expanded(
                              child: Text(
                                  '${i['productName']}  ×  ${incInt(i['quantity'] as num?)}',
                                  style: TextStyle(
                                      color: i['status'] == 'active'
                                          ? Colors.white70
                                          : Colors.white30,
                                      decoration: i['status'] == 'active'
                                          ? null
                                          : TextDecoration.lineThrough))),
                          Text(incKg(i['totalKg'] as num?),
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 12.5)),
                        ]),
                      )),
                  const SizedBox(height: 14),
                  if (code != null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration:
                          incCardDeco(border: kIncPrimary.withAlpha(100)),
                      child: Row(children: [
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              const Text('Código de verificação',
                                  style: TextStyle(
                                      color: Colors.white54, fontSize: 12)),
                              Text(code,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold)),
                            ])),
                        IconButton(
                          tooltip: 'Copiar link de verificação',
                          icon: const Icon(Icons.copy, color: kIncPrimary),
                          onPressed: () async {
                            await Clipboard.setData(
                                ClipboardData(text: productVerifyUrl(code)));
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                  const SnackBar(
                                      content: Text('Link copiado.')));
                            }
                          },
                        ),
                      ]),
                    ),
                  const SizedBox(height: 12),
                  if (active)
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: kIncPrimary,
                            foregroundColor: Colors.black),
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        label: Text(
                            code == null
                                ? 'Gerar declaração para o comprador'
                                : 'Compartilhar declaração (PDF)',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _declare(inv);
                        },
                      ),
                    ),
                  if (code != null && active)
                    TextButton.icon(
                      icon: const Icon(Icons.data_object, size: 18),
                      label: const Text('Exportar PACT (rascunho, JSON)'),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _exportPact(code);
                      },
                    ),
                  const SizedBox(height: 8),
                  Row(children: [
                    if (code != null)
                      TextButton(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _revoke(code);
                          },
                          child: const Text('Revogar código')),
                    const Spacer(),
                    if (active)
                      TextButton(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _voidInvoice(inv);
                          },
                          child: const Text('Anular nota',
                              style: TextStyle(color: Colors.redAccent))),
                  ]),
                ]),
          ),
        ),
      ),
    );
  }

  void _openMethod() {
    final hub = _hub ?? {};
    final f = incMap(hub['factors']);
    final al = incMap(f['aluminio_primario']);
    final rec = incMap(f['aluminio_reciclado']);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kIncCard,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: SingleChildScrollView(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Como o número é calculado',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              const Text(
                  'Por unidade: massa de cada material (com a perda de processo) × fator de emissão + energia da fábrica + outras emissões. '
                  'Por lote: unidades da nota fiscal × valor da unidade, congelado no dia da importação e preso a uma cadeia de hash.',
                  style: TextStyle(color: Colors.white70, height: 1.5)),
              const SizedBox(height: 12),
              Text('Fatores padrão (${f['status']}):',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(
                  '• ${al['label']}: ${al['kgPerKg']} kg CO₂e/kg — ${al['source']}',
                  style: const TextStyle(color: Colors.white60, fontSize: 13)),
              TextButton(
                  onPressed: () =>
                      incOpenUrl(ctx, (al['url'] ?? '').toString()),
                  child: const Text('Abrir fonte')),
              Text(
                  '• ${rec['label']}: ${rec['kgPerKg']} kg CO₂e/kg — ${rec['source']}',
                  style: const TextStyle(color: Colors.white60, fontSize: 13)),
              const SizedBox(height: 10),
              Text((f['note'] ?? '').toString(),
                  style: const TextStyle(color: kIncPrimary, fontSize: 13)),
              const SizedBox(height: 10),
              const Text(
                  'Compras de outros materiais: a nota é classificada pela NCM. Só o alumínio tem fator padrão com fonte pública; para os demais, a B2Y não inventa número: você informa o fator do seu fornecedor (ou de uma base que adote), sempre com a fonte.',
                  style: TextStyle(
                      color: Colors.white60, fontSize: 13, height: 1.4)),
              const SizedBox(height: 12),
              Text((hub['boundary'] ?? '').toString(),
                  style:
                      const TextStyle(color: Colors.white54, fontSize: 12.5)),
              const SizedBox(height: 8),
              Text((hub['disclaimer'] ?? '').toString(),
                  style: const TextStyle(color: Colors.white38, fontSize: 12)),
            ]),
          ),
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- widgets

  Widget _kpi(String label, String value) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.all(12),
          decoration: incCardDeco(),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value,
                style: const TextStyle(
                    color: kIncPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 2),
            Text(label,
                style: const TextStyle(color: Colors.white54, fontSize: 11.5)),
          ]),
        ),
      );

  Widget _title(String t, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Row(children: [
          Expanded(
              child: Text(t,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold))),
          if (trailing != null) trailing,
        ]),
      );

  Widget _steps(bool hasProducts, bool hasInvoices) {
    Widget step(int n, String title, String sub, bool done) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(
              radius: 13,
              backgroundColor: done ? kIncPrimary : Colors.white12,
              child: done
                  ? const Icon(Icons.check, size: 16, color: Colors.black)
                  : Text('$n',
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 12)),
            ),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(title,
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w600)),
                  Text(sub,
                      style: const TextStyle(
                          color: Colors.white54, fontSize: 12.5, height: 1.35)),
                ])),
          ]),
        );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: incCardDeco(border: kIncPrimary.withAlpha(90)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Como funciona',
            style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        step(
            1,
            'Cadastre a ficha do produto (uma vez)',
            'Materiais, massa, perdas e energia. Dá para começar pelo exemplo.',
            hasProducts),
        step(
            2,
            'Envie as notas fiscais (XML)',
            'Venda: calcula a emissão do lote. Compra de qualquer material: entra pela NCM e mostra o que dá para reduzir e compensar. Nada é digitado.',
            hasInvoices),
        step(
            3,
            'Entregue a declaração ao comprador',
            'PDF com código verificável: ele confere sem login e usa como dado do fornecedor no Escopo 3.',
            false),
      ]),
    );
  }

  Widget _productTile(Map<String, dynamic> p) {
    final declared = p['quality'] == 'declarado';
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _openForm(product: p),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: incCardDeco(),
        child: Row(children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text((p['name'] ?? '').toString(),
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text('Código ${p['sku']} • versão ${p['version']}',
                    style:
                        const TextStyle(color: Colors.white38, fontSize: 12)),
                const SizedBox(height: 6),
                incChip(
                    declared ? 'Dado declarado' : 'Estimativa (fator médio)',
                    declared ? kIncPrimary : Colors.amber),
              ])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(
                ((p['unitKg'] as num?) ?? 0)
                    .toStringAsFixed(3)
                    .replaceAll('.', ','),
                style: const TextStyle(
                    color: kIncPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.bold)),
            const Text('kg CO₂e / un',
                style: TextStyle(color: Colors.white38, fontSize: 11)),
          ]),
        ]),
      ),
    );
  }

  Widget _invoiceTile(Map<String, dynamic> inv) {
    final code = inv['declarationCode'];
    final active = ((inv['active'] as num?) ?? 0) > 0;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _openInvoice(inv),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: incCardDeco(),
        child: Row(children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('Nota ${inv['invoiceNumber']} • ${inv['buyerName']}',
                    style: TextStyle(
                        color: active ? Colors.white : Colors.white38,
                        fontWeight: FontWeight.w600,
                        decoration:
                            active ? null : TextDecoration.lineThrough)),
                const SizedBox(height: 2),
                Text('${inv['issuedDay']} • ${incInt(inv['units'] as num?)} un',
                    style:
                        const TextStyle(color: Colors.white38, fontSize: 12)),
                const SizedBox(height: 6),
                if (!active)
                  incChip('Anulada', Colors.white38)
                else
                  incChip(
                      code != null
                          ? 'Declaração emitida'
                          : 'Falta emitir declaração',
                      code != null ? kIncPrimary : Colors.amber),
              ])),
          Text(incKg(inv['totalKg'] as num?),
              style: const TextStyle(
                  color: kIncPrimary, fontWeight: FontWeight.bold)),
        ]),
      ),
    );
  }

  Widget _checkCard(String title, String statusText, Color color, String detail,
          String note) =>
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: incCardDeco(border: color.withAlpha(110)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(title,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600))),
            incChip(statusText, color),
          ]),
          const SizedBox(height: 6),
          Text(detail,
              style: const TextStyle(
                  color: Colors.white70, fontSize: 13, height: 1.4)),
          const SizedBox(height: 4),
          Text(note,
              style: const TextStyle(color: Colors.white30, fontSize: 11.5)),
        ]),
      );

  Widget _coherence(Map<String, dynamic> hub) {
    final mb = incMap(hub['massBalance']);
    final rc = incMap(hub['reconciliation']);
    final mbStatus = (mb['status'] ?? '').toString();
    final rcStatus = (rc['status'] ?? '').toString();
    final mbText = {
          'coerente':
              'Compras e vendas de alumínio batem (diferença de até 15%).',
          'sobra':
              'Você comprou mais alumínio do que saiu nos produtos vendidos. Pode ser estoque ou sucata: vale conferir.',
          'excede':
              'Saiu mais alumínio nos produtos do que o comprado por nota. Confira massa na ficha, perdas ou notas de compra que faltam.',
          'incompleto':
              'Falta importar notas de compra ou de venda para comparar.',
          'sem_dados':
              'Importe notas de compra de alumínio e de venda dos produtos para ver o balanço.',
        }[mbStatus] ??
        '';
    final mbColor = mbStatus == 'coerente'
        ? kIncPrimary
        : (mbStatus == 'sem_dados' || mbStatus == 'incompleto'
            ? Colors.white54
            : Colors.amber);
    final rcText = {
          'plausivel':
              'A parte "fábrica" dos produtos vendidos explica uma fatia coerente do inventário de Escopo 1 e 2.',
          'parcial':
              'Os produtos explicam pouco do inventário da fábrica. É normal se faltam fontes na ficha (ex.: gás, caldeira): revise.',
          'excede':
              'Os produtos explicam mais do que o inventário declara. Confira os valores de energia e outras emissões na ficha.',
          'sem_inventario':
              'Cadastre o inventário de emissões (Escopo 1 e 2) para conferir a ficha com a fábrica.',
        }[rcStatus] ??
        '';
    final rcColor = rcStatus == 'plausivel'
        ? kIncPrimary
        : (rcStatus == 'sem_inventario' ? Colors.white54 : Colors.amber);
    final mbLabel = {
          'coerente': 'Coerente',
          'sobra': 'Sobra',
          'excede': 'Excede',
          'incompleto': 'Incompleto',
          'sem_dados': 'Sem dados'
        }[mbStatus] ??
        mbStatus;
    final rcLabel = {
          'plausivel': 'Plausível',
          'parcial': 'Parcial',
          'excede': 'Excede',
          'sem_inventario': 'Sem inventário'
        }[rcStatus] ??
        rcStatus;
    return Column(children: [
      _checkCard(
        'Balanço de massa do alumínio ${mb['year']}',
        mbLabel,
        mbColor,
        '$mbText\nComprado: ${incInt(mb['purchasedKg'] as num?)} kg • Nos produtos vendidos: ${incInt(mb['soldKg'] as num?)} kg',
        (mb['note'] ?? '').toString(),
      ),
      _checkCard(
        'Ficha dos produtos × inventário da fábrica ${rc['year']}',
        rcLabel,
        rcColor,
        '$rcText\nProdutos (parte fábrica): ${((rc['productsFactoryT'] as num?) ?? 0).toStringAsFixed(2).replaceAll('.', ',')} t • Inventário Escopo 1+2: ${((rc['declaredScope12T'] as num?) ?? 0).toStringAsFixed(2).replaceAll('.', ',')} t',
        (rc['note'] ?? '').toString(),
      ),
    ]);
  }

  // --------------------------------------------- compras, a montante e triagem

  Color _actionColor(String kind) {
    switch (kind) {
      case 'reduzir':
        return kIncPrimary;
      case 'dados':
        return Colors.amber;
      case 'compensar':
        return Colors.lightBlueAccent;
      case 'remocao':
        return Colors.deepOrangeAccent;
      default:
        return Colors.white54;
    }
  }

  String _kindLabel(String kind) {
    switch (kind) {
      case 'reduzir':
        return 'Reduzir';
      case 'dados':
        return 'Dado que falta';
      case 'compensar':
        return 'Compensar';
      case 'remocao':
        return 'Remoção';
      case 'regulatorio':
        return 'Regulação';
      case 'comercial':
        return 'Comercial';
      default:
        return kind;
    }
  }

  String _t(num? v) =>
      (v ?? 0).toDouble().toStringAsFixed(2).replaceAll('.', ',');

  Widget _upstreamCard(Map<String, dynamic> hub) {
    final up = incMap(hub['upstream']);
    final cats = incList(up['categories']);
    final tr = incMap(hub['triage']);
    final cov = up['coveragePct'] as num?;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _kpi('Compras (estimativa)', incKg(up['emissionKg'] as num?)),
        _kpi('Residual estimado', '${_t(tr['residualT'] as num?)} t'),
        _kpi('Com fator', cov == null ? '-' : '${cov.toStringAsFixed(0)}%'),
      ]),
      const SizedBox(height: 10),
      ...cats.map((c) {
        final st = (c['status'] ?? '').toString();
        final color = st == 'calculado'
            ? kIncPrimary
            : (st == 'inventario' ? Colors.white54 : Colors.amber);
        final label = st == 'calculado'
            ? 'Calculado'
            : (st == 'inventario' ? 'Vai p/ inventário' : 'Falta fator');
        final f = c['factor'] is Map ? incMap(c['factor']) : null;
        final canEdit = st != 'inventario';
        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: canEdit ? () => _editFactor(c) : null,
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: incCardDeco(),
            child: Row(children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text((c['label'] ?? '').toString(),
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                        '${incInt(c['kg'] as num?)} kg • ${incInt(c['items'] as num?)} item(ns)'
                        '${f != null ? ' • ${f['kgPerKg']} kg CO₂e/kg (${_originLabel(f)})' : ''}',
                        style: const TextStyle(
                            color: Colors.white38, fontSize: 12)),
                    const SizedBox(height: 6),
                    incChip(label, color),
                  ])),
              if (c['emissionKg'] != null)
                Text(incKg(c['emissionKg'] as num?),
                    style: const TextStyle(
                        color: kIncPrimary, fontWeight: FontWeight.bold))
              else if (canEdit)
                const Icon(Icons.edit_outlined, color: Colors.amber, size: 20),
            ]),
          ),
        );
      }),
      Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 4),
        child: Text((up['method'] ?? '').toString(),
            style: const TextStyle(
                color: Colors.white30, fontSize: 11.5, height: 1.4)),
      ),
      ...incList(_hub?['libraries']).map((l) => Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
                '${l['attribution'] ?? ''} Referência do Reino Unido (${l['name']}), ${l['gwp']}, ${l['boundary']}',
                style: const TextStyle(
                    color: Colors.white30, fontSize: 11, height: 1.4)),
          )),
    ]);
  }

  String _originLabel(Map<String, dynamic> f) {
    switch ((f['origin'] ?? '').toString()) {
      case 'empresa':
        return 'sua fonte';
      case 'biblioteca':
        return f['chosen'] == true
            ? 'biblioteca escolhida'
            : 'referência internacional';
      default:
        return 'padrão';
    }
  }

  List<Map<String, dynamic>> _libraryFor(String categoryId) {
    for (final c in incList(_hub?['catalog'])) {
      if ((c['id'] ?? '').toString() == categoryId) {
        return incList(c['library']);
      }
    }
    return <Map<String, dynamic>>[];
  }

  Widget _triageCards(Map<String, dynamic> hub) {
    final tr = incMap(hub['triage']);
    final actions = incList(tr['actions']);
    return Column(children: [
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: incCardDeco(border: kIncPrimary.withAlpha(90)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Bruto estimado: ${_t(tr['grossT'] as num?)} tCO₂e',
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
              'Compras ${_t(tr['upstreamT'] as num?)} t + fábrica (Escopo 1 e 2) ${_t(tr['factoryT'] as num?)} t − compensado ${_t(tr['offsetsT'] as num?)} t = residual ${_t(tr['residualT'] as num?)} t',
              style: const TextStyle(
                  color: Colors.white70, fontSize: 13, height: 1.4)),
          const SizedBox(height: 4),
          Text((tr['note'] ?? '').toString(),
              style: const TextStyle(color: Colors.white30, fontSize: 11.5)),
        ]),
      ),
      ...actions.map((a) {
        final kind = (a['kind'] ?? '').toString();
        final color = _actionColor(kind);
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(14),
          decoration: incCardDeco(border: color.withAlpha(100)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text((a['title'] ?? '').toString(),
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w600))),
              incChip(_kindLabel(kind), color),
            ]),
            const SizedBox(height: 6),
            Text((a['text'] ?? '').toString(),
                style: const TextStyle(
                    color: Colors.white70, fontSize: 13, height: 1.45)),
          ]),
        );
      }),
    ]);
  }

  Future<void> _editFactor(Map<String, dynamic> cat) async {
    final id = (cat['id'] ?? '').toString();
    final own = incMap(incMap(_hub?['companyFactors'])[id]);
    final f =
        cat['factor'] is Map ? incMap(cat['factor']) : <String, dynamic>{};
    final library = _libraryFor(id);
    final factorCtrl =
        TextEditingController(text: own.isNotEmpty ? '${own['kgPerKg']}' : '');
    final sourceCtrl =
        TextEditingController(text: (own['source'] ?? '').toString());
    final formKey = GlobalKey<FormState>();
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kIncCard,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Form(
              key: formKey,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Fator de emissão: ${cat['label']}',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text(
                        f.isNotEmpty && f['origin'] != 'empresa'
                            ? 'Hoje a B2Y usa ${f['kgPerKg']} kg CO₂e/kg (${f['source']}). Informe o do seu fornecedor para substituir.'
                            : (f.isNotEmpty
                                ? 'Hoje vale o fator que você informou: ${f['kgPerKg']} kg CO₂e/kg.'
                                : 'A B2Y não tem fator padrão com fonte pública para este material. Informe o do seu fornecedor ou de uma base que você adote.'),
                        style: const TextStyle(
                            color: Colors.white60, fontSize: 13, height: 1.4)),
                    if (library.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                          'Usar uma referência com licença aberta (Reino Unido, DESNZ 2026)',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      const Text(
                          'Não é dado brasileiro. Serve como ponto de partida até você ter o fator do seu fornecedor.',
                          style: TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                              height: 1.35)),
                      const SizedBox(height: 6),
                      ...library.map((e) => Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            decoration: incCardDeco(),
                            child: ListTile(
                              dense: true,
                              title: Text((e['label'] ?? '').toString(),
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 13.5)),
                              subtitle: (e['note'] ?? '').toString().isEmpty
                                  ? null
                                  : Text((e['note'] ?? '').toString(),
                                      style: const TextStyle(
                                          color: Colors.white38,
                                          fontSize: 11.5)),
                              trailing: Text('${e['kgPerKg']} kg/kg',
                                  style: const TextStyle(
                                      color: kIncPrimary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13)),
                              onTap: () =>
                                  Navigator.of(ctx).pop('lib:${e['id']}'),
                            ),
                          )),
                      const SizedBox(height: 4),
                      const Text('Ou informe o fator do seu fornecedor:',
                          style:
                              TextStyle(color: Colors.white60, fontSize: 12.5)),
                    ],
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: factorCtrl,
                      style: const TextStyle(color: Colors.white),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'kg CO₂e por kg de material',
                          hintText: 'ex.: 2,1'),
                      validator: (v) {
                        final n = double.tryParse(
                            (v ?? '').trim().replaceAll(',', '.'));
                        if (n == null || n < 0 || n > 1000) {
                          return 'Informe um número entre 0 e 1000';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: sourceCtrl,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                          labelText: 'Fonte (obrigatória)',
                          hintText:
                              'ex.: declaração ambiental do fornecedor, nº, ano'),
                      validator: (v) => (v ?? '').trim().length < 3
                          ? 'Informe de onde vem o número'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: kIncPrimary,
                            foregroundColor: Colors.black),
                        onPressed: () {
                          if (formKey.currentState!.validate()) {
                            Navigator.of(ctx).pop('save');
                          }
                        },
                        child: const Text('Salvar fator',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                    if (own.isNotEmpty)
                      TextButton(
                          onPressed: () => Navigator.of(ctx).pop('remove'),
                          child: const Text('Remover o meu fator',
                              style: TextStyle(color: Colors.redAccent))),
                  ]),
            ),
          ),
        ),
      ),
    );
    final factorText = factorCtrl.text.trim().replaceAll(',', '.');
    final sourceText = sourceCtrl.text.trim();
    factorCtrl.dispose();
    sourceCtrl.dispose();
    if (result == null) return;
    try {
      await incCall(
          'saveMaterialFactor',
          result == 'remove'
              ? {'category': id, 'kgPerKg': null}
              : (result.startsWith('lib:')
                  ? {'category': id, 'libraryId': result.substring(4)}
                  : {
                      'category': id,
                      'kgPerKg': double.parse(factorText),
                      'source': sourceText
                    }));
      _snack(result == 'remove'
          ? 'Fator removido.'
          : 'Fator salvo. Recalculei as compras.');
      await _load();
    } catch (e) {
      _snack(incError(e), error: true);
    }
  }

  Widget _body() {
    final hub = _hub!;
    final products = incList(hub['products']);
    final invoices = incList(hub['invoices']);
    final summary = incMap(hub['summary']);
    final buyers = incList(summary['byBuyer']);
    final hasProducts = products.isNotEmpty;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
        children: [
          if (hub['companyCnpjOk'] != true)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: incCardDeco(border: Colors.amber.withAlpha(140)),
              child: const Text(
                  'O CNPJ da sua empresa não está cadastrado ou é inválido. Sem ele não dá para importar notas: a plataforma só aceita notas em que sua empresa é emitente (venda) ou destinatária (compra).',
                  style: TextStyle(
                      color: Colors.amber, fontSize: 13, height: 1.4)),
            ),
          if (!hasProducts || invoices.isEmpty)
            _steps(hasProducts, invoices.isNotEmpty),
          if (hasProducts && invoices.isNotEmpty) ...[
            Row(children: [
              _kpi('Emissão nos produtos vendidos',
                  incKg(summary['totalKg'] as num?)),
              _kpi('Unidades vendidas', incInt(summary['units'] as num?)),
              _kpi('Notas', incInt(invoices.length)),
            ]),
          ],
          _title('Produtos',
              trailing: TextButton.icon(
                  onPressed: () => _openForm(),
                  icon: const Icon(Icons.add),
                  label: const Text('Novo'))),
          if (!hasProducts)
            const Text(
                'Nenhum produto ainda. Toque em "Novo" e use o botão "Exemplo" para ver como funciona.',
                style: TextStyle(color: Colors.white54, fontSize: 13)),
          ...products.map(_productTile),
          if (invoices.isNotEmpty) ...[
            _title('Notas fiscais'),
            ...invoices.map(_invoiceTile),
          ],
          if (buyers.isNotEmpty) ...[
            _title('Por comprador'),
            ...buyers.map((b) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: incCardDeco(),
                  child: Row(children: [
                    Expanded(
                        child: Text((b['buyerName'] ?? '').toString(),
                            style: const TextStyle(color: Colors.white))),
                    Text(
                        '${incInt(b['units'] as num?)} un • ${incKg(b['totalKg'] as num?)}',
                        style: const TextStyle(
                            color: kIncPrimary, fontSize: 12.5)),
                  ]),
                )),
          ],
          if (incList(incMap(hub['upstream'])['categories']).isNotEmpty) ...[
            _title('Compras e emissão a montante'),
            _upstreamCard(hub),
          ],
          if (hasProducts ||
              incList(incMap(hub['upstream'])['categories']).isNotEmpty) ...[
            _title('O que fazer agora'),
            _triageCards(hub),
          ],
          if (hasProducts) ...[
            _title('Conferências de coerência'),
            _coherence(hub),
          ],
          _title('Próximo passo'),
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const IncentivesHubScreen())),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: incCardDeco(),
              child: const Row(children: [
                Icon(Icons.account_balance_outlined, color: kIncPrimary),
                SizedBox(width: 12),
                Expanded(
                    child: Text(
                        'Com a medição organizada, avalie os caminhos de incentivo e benefícios que podem fazer sentido para a sua empresa.',
                        style: TextStyle(
                            color: Colors.white70, fontSize: 13, height: 1.4))),
                Icon(Icons.chevron_right, color: Colors.white38),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          Text((hub['disclaimer'] ?? '').toString(),
              style: const TextStyle(
                  color: Colors.white30, fontSize: 11.5, height: 1.4)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kIncBg,
      appBar: AppBar(
        backgroundColor: kIncBg,
        title: Text('Pegada do produto',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
              tooltip: 'Como é calculado',
              icon: const Icon(Icons.info_outline),
              onPressed: _hub == null ? null : _openMethod),
          IconButton(
              tooltip: 'Atualizar',
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : _load),
        ],
      ),
      floatingActionButton: _hub == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _importing ? null : _importXml,
              backgroundColor: kIncPrimary,
              foregroundColor: Colors.black,
              icon: _importing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.black))
                  : const Icon(Icons.upload_file),
              label: Text(_importing ? 'Importando...' : 'Importar notas (XML)',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70)),
                      const SizedBox(height: 12),
                      FilledButton(
                          onPressed: _load,
                          child: const Text('Tentar de novo')),
                    ]),
                  ),
                )
              : _body(),
    );
  }
}

class _ImportResultSheet extends StatelessWidget {
  final List<Map<String, dynamic>> results;
  final Map<String, String> xmls;
  const _ImportResultSheet({required this.results, required this.xmls});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          children: [
            const Text('Resultado da importação',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            ...results.map((r) => _one(ctx, r)),
            const SizedBox(height: 8),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fechar')),
          ],
        ),
      ),
    );
  }

  Widget _one(BuildContext ctx, Map<String, dynamic> r) {
    final file = (r['file'] ?? '').toString();
    if (r['error'] != null) {
      return _card(file, Colors.redAccent, [
        Text(r['error'].toString(),
            style: const TextStyle(color: Colors.redAccent, fontSize: 13))
      ]);
    }
    final imported = incList(r['imported']);
    final unmatched = incList(r['unmatched']);
    final ignored = incList(r['ignored']);
    final dups = incList(r['duplicates']);
    final isSale = r['kind'] == 'venda';
    final lines = <Widget>[
      Text(
          isSale
              ? 'Venda • nota ${r['numero']} • ${r['buyerName']}'
              : 'Compra de materiais • nota ${r['numero']} • ${r['supplierName'] ?? ''}',
          style: const TextStyle(color: Colors.white70, fontSize: 13)),
      const SizedBox(height: 4),
      if (imported.isNotEmpty)
        Text(
            isSale
                ? '${imported.length} lote(s) calculado(s): ${incKg(r['totalKg'] as num?)}'
                : '${imported.length} item(ns) de compra • ${incInt(r['totalKg'] as num?)} kg com massa informada',
            style: const TextStyle(
                color: kIncPrimary, fontWeight: FontWeight.w600)),
      if (!isSale && imported.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(spacing: 6, runSpacing: 4, children: [
            for (final e in _categoryCounts(imported).entries)
              incChip('${e.key} (${e.value})', Colors.white54),
          ]),
        ),
      if (!isSale && imported.any((i) => i['note'] == 'sem_fator'))
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
              'Alguns materiais ainda não têm fator de emissão: informe o do seu fornecedor, com a fonte, na seção "Compras e emissão".',
              style:
                  TextStyle(color: Colors.amber, fontSize: 12, height: 1.35)),
        ),
      if (dups.isNotEmpty)
        Text('${dups.length} item(ns) já estavam importados.',
            style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
      ...ignored.map((u) => Text(
          'Ignorado: ${u['descricao']} (${_reasonText((u['reason'] ?? '').toString())})',
          style: const TextStyle(color: Colors.white38, fontSize: 12))),
    ];
    for (final u in unmatched) {
      final reason = (u['reason'] ?? '').toString();
      lines.add(Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: Colors.amber.withAlpha(25),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.amber.withAlpha(110))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              '${u['descricao']}  (código ${u['codigo']}, ${u['qtd']} ${u['unidade']})',
              style: const TextStyle(color: Colors.white, fontSize: 13)),
          Text(_reasonText(reason),
              style: const TextStyle(color: Colors.amber, fontSize: 12)),
          if (reason == 'sem_ficha' && xmls.containsKey(file))
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(_Followup(
                  (u['codigo'] ?? '').toString(),
                  (u['descricao'] ?? '').toString(),
                  (u['unidade'] ?? 'UN').toString(),
                  xmls[file]!)),
              child: const Text('Criar ficha e reimportar esta nota'),
            ),
        ]),
      ));
    }
    return _card(
        file, imported.isNotEmpty ? kIncPrimary : Colors.white24, lines);
  }

  Map<String, int> _categoryCounts(List<Map<String, dynamic>> items) {
    final m = <String, int>{};
    for (final i in items) {
      final k = (i['categoryLabel'] ?? 'Outros').toString();
      m[k] = (m[k] ?? 0) + 1;
    }
    return m;
  }

  Widget _card(String title, Color border, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Colors.white.withAlpha(8),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border.withAlpha(110))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: const TextStyle(color: Colors.white38, fontSize: 11.5)),
          const SizedBox(height: 4),
          ...children,
        ]),
      );
}
