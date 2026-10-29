// lib/screens/admin_incentive_requests_screen.dart
//
// Pedidos de apoio sobre incentivos enviados pelas empresas (admin).
// Lê direto do Firestore (regra: admin lê tudo) e atualiza o status pelo servidor.

import 'package:carbon/screens/company/incentives/incentives_common.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class AdminIncentiveRequestsScreen extends StatefulWidget {
  const AdminIncentiveRequestsScreen({super.key});

  @override
  State<AdminIncentiveRequestsScreen> createState() =>
      _AdminIncentiveRequestsScreenState();
}

class _AdminIncentiveRequestsScreenState extends State<AdminIncentiveRequestsScreen> {
  static const Map<String, String> _statusLabels = {
    'new': 'Novo',
    'contacted': 'Contatado',
    'in_progress': 'Em andamento',
    'closed': 'Encerrado',
  };
  static const Map<String, String> _themeLabels = {
    'lei_do_bem': 'Lei do Bem',
    'lir': 'Reciclagem (LIR)',
    'psa': 'PSA',
    'carbono': 'Carbono',
    'fomento': 'Fomento (PIPE/Finep)',
    'ipva_eletricos': 'IPVA elétricos',
  };
  final DateFormat _df = DateFormat('dd/MM/yyyy HH:mm');
  bool _busy = false;

  Color _color(String s) {
    switch (s) {
      case 'new':
        return Colors.lightBlueAccent;
      case 'closed':
        return Colors.white38;
      default:
        return Colors.amber;
    }
  }

  Future<void> _setStatus(String id, String status, {String? note}) async {
    setState(() => _busy = true);
    try {
      await incCall('adminUpdateIncentiveRequest', {
        'requestId': id,
        'status': status,
        if (note != null) 'note': note,
      });
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Pedido atualizado.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(incError(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addNote(String id, String status, String current) async {
    final ctrl = TextEditingController(text: current);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kIncCard,
        title: const Text('Anotação interna', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          maxLength: 500,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(hintText: 'Ex.: liguei, agendei reunião para…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Salvar')),
        ],
      ),
    );
    final text = ctrl.text;
    ctrl.dispose();
    if (ok == true) await _setStatus(id, status, note: text);
  }

  Widget _card(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    final status = (d['status'] ?? 'new').toString();
    final created = d['createdAt'];
    final themes = ((d['incentiveIds'] as List?) ?? const [])
        .map((e) => _themeLabels[e] ?? e.toString())
        .join(' · ');
    final assess = ((d['assessment'] as List?) ?? const [])
        .whereType<Map>()
        .where((a) => a['status'] == 'avaliar')
        .map((a) => _themeLabels[a['id']] ?? a['id'].toString())
        .join(', ');
    final phone = (d['phone'] ?? '').toString();
    final note = (d['note'] ?? '').toString();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: incCardDeco(border: _color(status).withAlpha(90)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('${d['companyName'] ?? 'Empresa'}',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
              ),
              incChip(_statusLabels[status] ?? status, _color(status)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              if ((d['cnpj'] ?? '').toString().isNotEmpty) 'CNPJ ${d['cnpj']}',
              if (created is Timestamp) _df.format(created.toDate()),
            ].join(' · '),
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Text('Contato: ${d['contactName'] ?? ''}  ·  $phone  ·  ${d['email'] ?? ''}',
              style: const TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 4),
          Text('Temas: $themes', style: const TextStyle(color: Colors.white70, fontSize: 13)),
          if (assess.isNotEmpty)
            Text('Diagnóstico "vale avaliar": $assess',
                style: const TextStyle(color: kIncPrimary, fontSize: 12.5)),
          if ((d['message'] ?? '').toString().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('“${d['message']}”',
                style: const TextStyle(color: Colors.white60, fontSize: 12.5, fontStyle: FontStyle.italic)),
          ],
          if (note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Anotação: $note', style: const TextStyle(color: Colors.amber, fontSize: 12.5)),
          ],
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (phone.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () {
                  final digits = phone.replaceAll(RegExp(r'\D'), '');
                  final full = digits.length <= 11 ? '55$digits' : digits;
                  incOpenUrl(context, 'https://wa.me/$full');
                },
                icon: const Icon(Icons.chat_outlined, size: 17),
                label: const Text('WhatsApp'),
              ),
            for (final s in _statusLabels.entries)
              if (s.key != status)
                OutlinedButton(
                  onPressed: _busy ? null : () => _setStatus(doc.id, s.key),
                  child: Text('→ ${s.value}'),
                ),
            TextButton(
              onPressed: _busy ? null : () => _addNote(doc.id, status, note),
              child: const Text('Anotar'),
            ),
          ]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      appBar: AppBar(
        title: Text('Pedidos de incentivos', style: GoogleFonts.orbitron(color: const Color(0xFFFFC107))),
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Color(0xFFFFC107)),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('incentive_requests')
            .orderBy('createdAt', descending: true)
            .limit(100)
            .snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Não foi possível carregar os pedidos.',
                    style: TextStyle(color: Colors.redAccent)),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator(color: kIncPrimary));
          }
          final docs = snap.data!.docs;
          if (docs.isEmpty) {
            return const Center(
              child: Text('Nenhum pedido ainda.', style: TextStyle(color: Colors.white54)),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [for (final d in docs) _card(d)],
          );
        },
      ),
    );
  }
}
