// lib/screens/admin_recycling_screen.dart
//
// Fila de análise dos registros de reciclagem. O admin confere o comprovante
// de destinação (MTR, CDF ou nota fiscal) e aprova ou recusa com motivo.
// Aprovar não gera crédito nem B2Y Coin.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AdminRecyclingScreen extends StatefulWidget {
  const AdminRecyclingScreen({super.key});

  @override
  State<AdminRecyclingScreen> createState() => _AdminRecyclingScreenState();
}

class _AdminRecyclingScreenState extends State<AdminRecyclingScreen> {
  static const Color _amber = Color(0xFFFFC107);
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _stream;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _stream = FirebaseFirestore.instance
        .collection('recycling_registrations')
        .where('status', isEqualTo: 'pending_review')
        .snapshots();
  }

  Future<void> _review(String id, String decision) async {
    String note = '';
    if (decision == 'rejected') {
      final controller = TextEditingController();
      final reason = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.grey[900],
          title: const Text('Motivo da recusa', style: TextStyle(color: Colors.white)),
          content: TextField(
            controller: controller,
            maxLines: 3,
            maxLength: 500,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
                hintText: 'Ex.: documento ilegível ou sem data',
                hintStyle: TextStyle(color: Colors.white38)),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Voltar')),
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
                child: const Text('Recusar')),
          ],
        ),
      );
      controller.dispose();
      if (reason == null) return;
      if (reason.length < 3) {
        _snack('Informe o motivo da recusa.', error: true);
        return;
      }
      note = reason;
    }
    setState(() => _busy.add(id));
    try {
      await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('reviewRecyclingRegistration')
          .call<dynamic>({'registrationId': id, 'decision': decision, 'note': note});
      _snack(decision == 'approved' ? 'Registro aprovado.' : 'Registro recusado.');
    } on FirebaseFunctionsException catch (e) {
      _snack(e.message ?? 'Não foi possível salvar a análise.', error: true);
    } catch (_) {
      _snack('Não foi possível salvar a análise. Tente de novo.', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg), backgroundColor: error ? Colors.redAccent : Colors.green));
  }

  void _openDocument(String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: InteractiveViewer(
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Não foi possível abrir o documento.',
                  style: TextStyle(color: Colors.white70)),
            ),
          ),
        ),
      ),
    );
  }

  String _date(dynamic ts) {
    if (ts is! Timestamp) return '';
    final d = ts.toDate();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      appBar: AppBar(
        title: Text('Reciclagem — análise', style: GoogleFonts.orbitron(color: _amber, fontSize: 15)),
        backgroundColor: Colors.black,
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
                child: Text('Erro ao carregar: ${snap.error}',
                    style: const TextStyle(color: Colors.redAccent)));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator(color: _amber));
          }
          final docs = snap.data!.docs.toList()
            ..sort((a, b) {
              final ta = a.data()['createdAt'];
              final tb = b.data()['createdAt'];
              final ma = ta is Timestamp ? ta.millisecondsSinceEpoch : 0;
              final mb = tb is Timestamp ? tb.millisecondsSinceEpoch : 0;
              return ma.compareTo(mb); // mais antigos primeiro
            });
          if (docs.isEmpty) {
            return const Center(
                child: Text('Nenhum registro aguardando análise.',
                    style: TextStyle(color: Colors.white70)));
          }
          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: docs.length,
            itemBuilder: (context, i) {
              final id = docs[i].id;
              final e = docs[i].data();
              final url = (e['documentUrl'] ?? '').toString();
              final busy = _busy.contains(id);
              return Card(
                color: const Color(0xFF1E1C27),
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '${e['materialType'] ?? '-'}'
                          '${(e['quantityApprox'] ?? '').toString().isEmpty ? '' : ' · ${e['quantityApprox']} kg'}',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                      if ((e['materialDescription'] ?? '').toString().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(e['materialDescription'].toString(),
                              style: const TextStyle(color: Colors.white70)),
                        ),
                      const SizedBox(height: 4),
                      Text('Usuário: ${e['userId'] ?? '-'}\nEnviado em ${_date(e['createdAt'])}',
                          style: const TextStyle(color: Colors.white38, fontSize: 12)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          if (url.isNotEmpty)
                            TextButton.icon(
                              icon: const Icon(Icons.description_outlined, size: 18),
                              label: const Text('Ver documento'),
                              onPressed: () => _openDocument(url),
                            ),
                          const Spacer(),
                          if (busy)
                            const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2, color: _amber))
                          else ...[
                            TextButton(
                              style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                              onPressed: () => _review(id, 'rejected'),
                              child: const Text('Recusar'),
                            ),
                            const SizedBox(width: 6),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.greenAccent,
                                  foregroundColor: Colors.black),
                              onPressed: () => _review(id, 'approved'),
                              child: const Text('Aprovar'),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
