// lib/screens/offsets/admin_certified_offsets_screen.dart

import 'package:carbon/screens/offsets/offset_common.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AdminCertifiedOffsetsScreen extends StatefulWidget {
  const AdminCertifiedOffsetsScreen({super.key});

  @override
  State<AdminCertifiedOffsetsScreen> createState() =>
      _AdminCertifiedOffsetsScreenState();
}

class _AdminCertifiedOffsetsScreenState
    extends State<AdminCertifiedOffsetsScreen> {
  bool _busy = false;

  Future<Map<String, dynamic>?> _run(Map<String, dynamic> data) async {
    setState(() => _busy = true);
    try {
      final r = await offCall('adminManageCertifiedOffset', data);
      if (mounted) {
        final code = r['verificationCode'];
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(code != null
                ? 'Aposentadoria registrada. Código do certificado: $code'
                : 'Pedido atualizado.')));
      }
      return r;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(offError(e))));
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController c, String label,
      {bool number = false,
      int lines = 1,
      String? hint,
      ValueChanged<String>? onChanged}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: TextField(
        controller: c,
        maxLines: lines,
        onChanged: onChanged,
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            hintStyle: const TextStyle(color: Colors.white30, fontSize: 12),
            labelStyle: const TextStyle(color: Colors.white60)),
      ),
    );
  }

  Widget _drop(String label, String? value, Map<String, String> options,
      ValueChanged<String?> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        dropdownColor: kOffCard,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
            labelText: label,
            labelStyle: const TextStyle(color: Colors.white60)),
        items: options.entries
            .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
            .toList(),
        onChanged: onChanged,
      ),
    );
  }

  Future<void> _quote(String id, Map<String, dynamic> o) async {
    final price = TextEditingController();
    final project = TextEditingController();
    final standard =
        TextEditingController(text: '${o['preferredStandard'] ?? ''}');
    final supplier = TextEditingController();
    final vintage = TextEditingController();
    final days = TextEditingController(text: '7');
    final notes = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kOffCard,
        title: Text('Cotar ${offTon.format((o['tonnes'] as num?) ?? 0)} tCO2e',
            style: const TextStyle(color: Colors.white)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _field(price, 'Preço por tonelada (R\$)*', number: true),
            _field(project, 'Projeto*'),
            _field(standard, 'Padrão (Verra, Gold Standard)*'),
            _field(supplier, 'Fornecedor (interno)'),
            _field(vintage, 'Safra'),
            _field(days, 'Validade (dias)', number: true),
            _field(notes, 'Observações ao cliente', lines: 2),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Enviar cotação')),
        ],
      ),
    );
    if (ok != true) return;
    await _run({
      'action': 'quote',
      'orderId': id,
      'pricePerTonneBRL': double.tryParse(price.text.replaceAll(',', '.')) ?? 0,
      'project': project.text,
      'standard': standard.text,
      'supplier': supplier.text,
      'vintage': vintage.text,
      'validDays': int.tryParse(days.text) ?? 7,
      'notes': notes.text,
    });
  }

  Future<void> _retire(String id, Map<String, dynamic> o) async {
    final contact = o['contact'] is Map ? o['contact'] as Map : const {};
    final quote = o['quote'] is Map ? o['quote'] as Map : const {};
    final registry = TextEditingController(
        text: '${quote['standard']}' == 'Gold Standard'
            ? 'Gold Standard Registry'
            : 'Verra Registry');
    final serials = TextEditingController();
    final projectId = TextEditingController();
    final country = TextEditingController(text: 'Brasil');
    final benef = TextEditingController(text: '${contact['name'] ?? ''}');
    final rUrl = TextEditingController();
    final rRef = TextEditingController();
    final cUrl = TextEditingController();
    String? creditType;
    String creditKind = 'other';
    String adjustment = 'unknown';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
        final ready = registry.text.trim().isNotEmpty &&
            serials.text.trim().isNotEmpty &&
            benef.text.trim().isNotEmpty &&
            creditType != null &&
            (rUrl.text.trim().isNotEmpty || rRef.text.trim().isNotEmpty);
        void refresh([String? _]) => setLocal(() {});
        return AlertDialog(
          backgroundColor: kOffCard,
          title: Text(
              'Registrar aposentadoria de ${offTon.format((o['tonnes'] as num?) ?? 0)} tCO2e',
              style: const TextStyle(color: Colors.white)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _field(registry, 'Registro*', onChanged: refresh),
              _field(serials, 'Números de série (uma faixa por linha)*',
                  lines: 3,
                  hint:
                      'Ex.: 10883-410427329-410428328-VCS-VCU-…  ou  A: 100-250',
                  onChanged: refresh),
              _field(benef, 'Beneficiário (razão social na aposentadoria)*',
                  onChanged: refresh),
              _drop(
                  'Tipo do crédito*',
                  creditType,
                  const {
                    'removal': 'Remoção de carbono',
                    'reduction': 'Redução de emissões',
                  },
                  (v) => setLocal(() => creditType = v)),
              _drop(
                  'Natureza do crédito',
                  creditKind,
                  const {
                    'nature': 'Baseado na natureza',
                    'technology': 'Tecnológico',
                    'other': 'Outro',
                  },
                  (v) => setLocal(() => creditKind = v ?? 'other')),
              _drop(
                  'Ajuste correspondente',
                  adjustment,
                  const {
                    'none': 'Sem ajuste correspondente',
                    'authorized': 'Com ajuste correspondente autorizado',
                    'unknown': 'Não informado',
                  },
                  (v) => setLocal(() => adjustment = v ?? 'unknown')),
              _field(projectId, 'ID do projeto no registro'),
              _field(country, 'País do projeto'),
              _field(rUrl, 'Link público da aposentadoria (https)*',
                  onChanged: refresh),
              _field(rRef, 'ou referência (conta e ID da transação)*',
                  onChanged: refresh),
              _field(cUrl, 'Link do certificado do registro (https)'),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar')),
            ElevatedButton(
                onPressed: ready ? () => Navigator.pop(ctx, true) : null,
                child: const Text('Registrar')),
          ],
        );
      }),
    );
    if (ok != true) return;
    await _run({
      'action': 'retire',
      'orderId': id,
      'registry': registry.text.trim(),
      'serials': serials.text,
      'beneficiary': benef.text.trim(),
      'creditType': creditType,
      'creditKind': creditKind,
      'correspondingAdjustment': adjustment,
      'projectId': projectId.text.trim(),
      'country': country.text.trim(),
      'retirementUrl': rUrl.text.trim(),
      'retirementReference': rRef.text.trim(),
      'certificateUrl': cUrl.text.trim(),
    });
  }

  Future<void> _markPaid(String id) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kOffCard,
        title: const Text('Confirmar pagamento',
            style: TextStyle(color: Colors.white)),
        content: _field(note, 'Referência do pagamento (PIX, NF)'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirmar')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(
        {'action': 'mark_paid', 'orderId': id, 'paymentNote': note.text});
  }

  Future<void> _cancel(String id) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kOffCard,
        title: const Text('Cancelar pedido',
            style: TextStyle(color: Colors.white)),
        content: _field(reason, 'Motivo'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Voltar')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cancelar pedido')),
        ],
      ),
    );
    if (ok != true) return;
    await _run({'action': 'cancel', 'orderId': id, 'reason': reason.text});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text('Pedidos de compensação',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('certified_offset_orders')
            .snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(
                child: Text('Sem permissão ou erro ao carregar.',
                    style: TextStyle(color: Colors.white70)));
          }
          final docs = [...(snap.data?.docs ?? [])];
          const order = [
            'requested',
            'accepted',
            'paid',
            'quoted',
            'retired',
            'declined',
            'cancelled'
          ];
          docs.sort((a, b) {
            final ia = order.indexOf((a.data()['status'] ?? '') as String);
            final ib = order.indexOf((b.data()['status'] ?? '') as String);
            if (ia != ib) return ia.compareTo(ib);
            final ta = a.data()['createdAt'];
            final tb = b.data()['createdAt'];
            if (ta is Timestamp && tb is Timestamp) return tb.compareTo(ta);
            return 0;
          });
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              if (_busy) const LinearProgressIndicator(),
              if (snap.connectionState == ConnectionState.waiting)
                const Padding(
                    padding: EdgeInsets.all(30),
                    child: Center(child: CircularProgressIndicator())),
              if (snap.connectionState != ConnectionState.waiting &&
                  docs.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(30),
                    child: Center(
                        child: Text('Nenhum pedido ainda.',
                            style: TextStyle(color: Colors.white54)))),
              for (final d in docs) _card(d.id, d.data()),
            ],
          );
        },
      ),
    );
  }

  Widget _card(String id, Map<String, dynamic> o) {
    final status = (o['status'] ?? '') as String;
    final c = o['contact'] is Map
        ? Map<String, dynamic>.from(o['contact'])
        : <String, dynamic>{};
    final quote =
        o['quote'] is Map ? Map<String, dynamic>.from(o['quote']) : null;
    final closed =
        status == 'retired' || status == 'cancelled' || status == 'declined';
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: kOffCard, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
                child: Text(
                    '${offTon.format((o['tonnes'] as num?) ?? 0)} tCO2e',
                    style: GoogleFonts.rajdhani(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold))),
            offStatusChip(status),
          ]),
          const SizedBox(height: 4),
          offRow('Empresa', '${c['name'] ?? '-'}'),
          offRow('Documento', '${c['document'] ?? '-'}'),
          offRow('Responsável',
              '${c['contactName'] ?? '-'} (${c['contactRole'] ?? '-'})'),
          offRow('E-mail', '${c['email'] ?? '-'}'),
          offRow('Telefone', '${c['phone'] ?? '-'}'),
          offRow('Cidade', '${c['city'] ?? '-'}/${c['state'] ?? '-'}'),
          offRow('Pedido em', offFmtTs(o['createdAt'])),
          if ((o['preferredStandard'] ?? '') != '')
            offRow('Preferência', '${o['preferredStandard']}'),
          if ((o['purpose'] ?? '') != '')
            offRow('Finalidade', '${o['purpose']}'),
          if ((o['notes'] ?? '') != '') offRow('Observações', '${o['notes']}'),
          if (quote != null) ...[
            const Divider(color: Colors.white12),
            offRow('Cotação',
                '${offBrl.format((quote['totalBRL'] as num?) ?? 0)} (${offBrl.format((quote['pricePerTonneBRL'] as num?) ?? 0)}/t)'),
            offRow('Projeto',
                '${quote['project'] ?? '-'} · ${quote['standard'] ?? '-'}'),
            offRow('Fornecedor', '${quote['supplier'] ?? '-'}'),
            offRow('Válida até', offFmtTs(quote['validUntil'])),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            if (status == 'requested' || status == 'quoted')
              ElevatedButton(
                  onPressed: _busy ? null : () => _quote(id, o),
                  child: Text(status == 'quoted' ? 'Recotar' : 'Cotar')),
            if (status == 'accepted')
              ElevatedButton(
                  onPressed: _busy ? null : () => _markPaid(id),
                  child: const Text('Confirmar pagamento')),
            if (status == 'paid')
              ElevatedButton(
                  onPressed: _busy ? null : () => _retire(id, o),
                  child: const Text('Registrar aposentadoria')),
            if (!closed)
              TextButton(
                  onPressed: _busy ? null : () => _cancel(id),
                  child: const Text('Cancelar',
                      style: TextStyle(color: Colors.redAccent))),
          ]),
        ],
      ),
    );
  }
}
