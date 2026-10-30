// lib/screens/offsets/certified_offsets_screen.dart

import 'package:carbon/screens/offsets/offset_common.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

class CertifiedOffsetsScreen extends StatefulWidget {
  final double? suggestedTonnes;
  const CertifiedOffsetsScreen({super.key, this.suggestedTonnes});

  @override
  State<CertifiedOffsetsScreen> createState() => _CertifiedOffsetsScreenState();
}

class _CertifiedOffsetsScreenState extends State<CertifiedOffsetsScreen> {
  bool _busy = false;

  Future<void> _newRequest() async {
    final tonCtrl = TextEditingController(
        text: widget.suggestedTonnes != null && widget.suggestedTonnes! >= 1
            ? widget.suggestedTonnes!.ceil().toString()
            : '');
    final purposeCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String standard = '';
    final formKey = GlobalKey<FormState>();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          backgroundColor: kOffCard,
          title: const Text('Pedir cotação', style: TextStyle(color: Colors.white)),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: tonCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                        labelText: 'Quantidade (tCO2e)*',
                        labelStyle: TextStyle(color: Colors.white60)),
                    validator: (v) {
                      final n = double.tryParse((v ?? '').replaceAll(',', '.'));
                      if (n == null || n < 1) return 'Mínimo de 1 tCO2e';
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: standard,
                    dropdownColor: kOffCard,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                        labelText: 'Padrão de preferência',
                        labelStyle: TextStyle(color: Colors.white60)),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('Sem preferência')),
                      DropdownMenuItem(value: 'Verra (VCS)', child: Text('Verra (VCS)')),
                      DropdownMenuItem(value: 'Gold Standard', child: Text('Gold Standard')),
                      DropdownMenuItem(value: 'Outro', child: Text('Outro')),
                    ],
                    onChanged: (v) => setSt(() => standard = v ?? ''),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: purposeCtrl,
                    style: const TextStyle(color: Colors.white),
                    maxLength: 300,
                    decoration: const InputDecoration(
                        labelText: 'Finalidade (ex.: meta ESG 2026)',
                        labelStyle: TextStyle(color: Colors.white60)),
                  ),
                  TextFormField(
                    controller: notesCtrl,
                    style: const TextStyle(color: Colors.white),
                    maxLines: 3,
                    maxLength: 1000,
                    decoration: const InputDecoration(
                        labelText: 'Observações (tipo de projeto, prazo)',
                        labelStyle: TextStyle(color: Colors.white60)),
                  ),
                  const SizedBox(height: 6),
                  const Text(kOffsetDisclaimer,
                      style: TextStyle(color: Colors.white54, fontSize: 11.5, height: 1.35)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            ElevatedButton(
                onPressed: () {
                  if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
                },
                child: const Text('Enviar pedido')),
          ],
        ),
      ),
    );
    if (ok != true) return;

    setState(() => _busy = true);
    try {
      await offCall('requestCertifiedOffset', {
        'action': 'create',
        'tonnes': double.parse(tonCtrl.text.replaceAll(',', '.')),
        'preferredStandard': standard,
        'purpose': purposeCtrl.text,
        'notes': notesCtrl.text,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Pedido enviado. A B2Y vai responder com a cotação.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(offError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _act(String orderId, String action, String confirm) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kOffCard,
        content: Text(confirm, style: const TextStyle(color: Colors.white)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Voltar')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmar')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await offCall('requestCertifiedOffset', {'action': action, 'orderId': orderId});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(offError(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text('Compensação certificada',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kOffPrimary,
        foregroundColor: Colors.black,
        onPressed: _busy ? null : _newRequest,
        icon: const Icon(Icons.add),
        label: const Text('Pedir cotação'),
      ),
      body: uid == null
          ? const Center(child: Text('Faça login.', style: TextStyle(color: Colors.white70)))
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('certified_offset_orders')
                  .where('companyId', isEqualTo: uid)
                  .snapshots(),
              builder: (context, snap) {
                final docs = [...(snap.data?.docs ?? [])];
                docs.sort((a, b) {
                  final ta = a.data()['createdAt'];
                  final tb = b.data()['createdAt'];
                  if (ta is Timestamp && tb is Timestamp) return tb.compareTo(ta);
                  return 0;
                });
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                          color: kOffCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: kOffPrimary.withAlpha(70))),
                      child: const Text(kOffsetDisclaimer,
                          style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.4)),
                    ),
                    if (_busy)
                      const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: LinearProgressIndicator()),
                    if (snap.connectionState == ConnectionState.waiting)
                      const Padding(
                          padding: EdgeInsets.all(30),
                          child: Center(child: CircularProgressIndicator())),
                    if (snap.connectionState != ConnectionState.waiting && docs.isEmpty)
                      const Padding(
                          padding: EdgeInsets.all(30),
                          child: Center(
                              child: Text('Você ainda não tem pedidos. Toque em "Pedir cotação".',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.white54)))),
                    for (final d in docs) _orderCard(d.id, d.data()),
                  ],
                );
              },
            ),
    );
  }

  Widget _orderCard(String id, Map<String, dynamic> o) {
    final status = (o['status'] ?? '') as String;
    final quote = o['quote'] is Map ? Map<String, dynamic>.from(o['quote']) : null;
    final ret = o['retirement'] is Map ? Map<String, dynamic>.from(o['retirement']) : null;
    final tonnes = (o['tonnes'] as num?)?.toDouble() ?? 0;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: kOffCard, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                  child: Text('${offTon.format(tonnes)} tCO2e',
                      style: GoogleFonts.rajdhani(
                          color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold))),
              offStatusChip(status),
            ],
          ),
          const SizedBox(height: 4),
          offRow('Pedido em', offFmtTs(o['createdAt'])),
          if ((o['preferredStandard'] ?? '') != '')
            offRow('Preferência', o['preferredStandard']),
          if ((o['purpose'] ?? '') != '') offRow('Finalidade', o['purpose']),
          if (quote != null) ...[
            const Divider(color: Colors.white12),
            offRow('Projeto', '${quote['project'] ?? '-'}'),
            offRow('Padrão', '${quote['standard'] ?? '-'}'),
            if ((quote['vintage'] ?? '') != '') offRow('Safra', '${quote['vintage']}'),
            offRow('Preço por t', offBrl.format((quote['pricePerTonneBRL'] as num?) ?? 0)),
            offRow('Total', offBrl.format((quote['totalBRL'] as num?) ?? 0)),
            offRow('Válida até', offFmtTs(quote['validUntil'])),
            if ((quote['notes'] ?? '') != '') offRow('Observações', '${quote['notes']}'),
          ],
          if (ret != null) ...[
            const Divider(color: Colors.white12),
            offRow('Registro', '${ret['registry'] ?? '-'}'),
            offRow('Quantidade', '${offTon.format((ret['quantity'] as num?) ?? tonnes)} tCO2e'),
            offRow('Beneficiário', '${ret['beneficiary'] ?? '-'}'),
            offRow('Aposentado em', offFmtTs(ret['retiredAt'])),
            offRow('Séries', '${ret['serials'] ?? '-'}'),
            if ((ret['creditType'] ?? '') != '')
              offRow('Tipo',
                  ret['creditType'] == 'removal' ? 'Remoção de carbono' : 'Redução de emissões'),
            if ((ret['verificationCode'] ?? '') != '')
              offRow('Código', '${ret['verificationCode']}'),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              if ((ret['verificationCode'] ?? '') != '')
                OutlinedButton.icon(
                    onPressed: () => offOpenUrl(context,
                        '$kCertificateVerifyUrl?c=${ret['verificationCode']}'),
                    icon: const Icon(Icons.fact_check_outlined, size: 16),
                    label: const Text('Verificar certificado')),
              if ((ret['verificationCode'] ?? '') != '')
                OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                          ClipboardData(text: '${ret['verificationCode']}'));
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Código copiado.')));
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Copiar código')),
              if ((ret['retirementUrl'] ?? '') != '')
                OutlinedButton.icon(
                    onPressed: () => offOpenUrl(context, ret['retirementUrl']),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Ver no registro')),
              if ((ret['certificateUrl'] ?? '') != '')
                OutlinedButton.icon(
                    onPressed: () => offOpenUrl(context, ret['certificateUrl']),
                    icon: const Icon(Icons.verified_outlined, size: 16),
                    label: const Text('Certificado')),
            ]),
          ],
          if (status == 'quoted') ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: ElevatedButton(
                      onPressed: _busy
                          ? null
                          : () => _act(id, 'accept',
                              'Aceitar a cotação de ${offBrl.format((quote?['totalBRL'] as num?) ?? 0)}? A B2Y vai enviar as instruções de pagamento.'),
                      child: const Text('Aceitar'))),
              const SizedBox(width: 8),
              Expanded(
                  child: OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => _act(id, 'decline', 'Recusar esta cotação?'),
                      child: const Text('Recusar'))),
            ]),
          ],
          if (status == 'accepted')
            const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                    'A B2Y vai entrar em contato com as instruções de pagamento. Após a confirmação, os créditos são aposentados e o certificado aparece aqui.',
                    style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.4))),
          if (['requested', 'quoted', 'accepted'].contains(status))
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                  onPressed: _busy ? null : () => _act(id, 'cancel', 'Cancelar este pedido?'),
                  child: const Text('Cancelar pedido',
                      style: TextStyle(color: Colors.redAccent))),
            ),
        ],
      ),
    );
  }
}
