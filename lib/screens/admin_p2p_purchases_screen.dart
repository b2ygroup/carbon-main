// lib/screens/admin_p2p_purchases_screen.dart
//
// Fila de aprovação manual das compras P2P do Trade. Enquanto não existe
// gateway de pagamento real integrado, é aqui que o admin confirma — por
// fora do app — que o comprador realmente pagou o vendedor, antes de
// liberar a transferência de coin de verdade.

import 'package:carbon/services/wallet_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class AdminP2PPurchasesScreen extends StatefulWidget {
  const AdminP2PPurchasesScreen({super.key});

  @override
  State<AdminP2PPurchasesScreen> createState() =>
      _AdminP2PPurchasesScreenState();
}

class _AdminP2PPurchasesScreenState extends State<AdminP2PPurchasesScreen> {
  final _coinFormatter = NumberFormat("#,##0", "pt_BR");
  final _currencyFormatter =
      NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  final Set<String> _processingIds = {};

  Future<void> _approve(String pendingId) async {
    setState(() => _processingIds.add(pendingId));
    try {
      await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('adminConfirmP2PPurchase')
          .call<Map<String, dynamic>>({'pendingId': pendingId});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text("Compra confirmada — coins transferidas."),
            backgroundColor: Colors.green));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text("Erro ao confirmar: ${p2pErrorMessage(e)}"),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _processingIds.remove(pendingId));
    }
  }

  Future<void> _reject(String pendingId) async {
    final reasonController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: const Text("Rejeitar pedido",
            style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: reasonController,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: "Motivo (opcional)",
            hintStyle: TextStyle(color: Colors.white38),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text("Cancelar")),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text("Rejeitar",
                  style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _processingIds.add(pendingId));
    try {
      await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('adminRejectP2PPurchase')
          .call<Map<String, dynamic>>({
        'pendingId': pendingId,
        'reason': reasonController.text.trim(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text("Pedido rejeitado — ordem voltou ao mercado."),
            backgroundColor: Colors.orange));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text("Erro ao rejeitar: ${p2pErrorMessage(e)}"),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _processingIds.remove(pendingId));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text("Compras P2P Pendentes",
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.grey[900],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('pending_p2p_purchases')
            .where('status', isEqualTo: 'pending_admin_approval')
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
                child: Text('Erro ao carregar: ${snapshot.error}',
                    style: const TextStyle(color: Colors.redAccent)));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          // Ordena aqui (mais antigo primeiro): assim a fila não depende de índice composto.
          final docs = [...snapshot.data!.docs]..sort((a, b) {
              final ta = (a.data() as Map)['createdAt'];
              final tb = (b.data() as Map)['createdAt'];
              final ma = ta is Timestamp ? ta.millisecondsSinceEpoch : 0;
              final mb = tb is Timestamp ? tb.millisecondsSinceEpoch : 0;
              return ma.compareTo(mb);
            });
          if (docs.isEmpty) {
            return const Center(
              child: Text("Nenhum pedido pendente no momento.",
                  style: TextStyle(color: Colors.white54)),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: docs.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final doc = docs[index];
              final data = doc.data() as Map<String, dynamic>;
              final pendingId = doc.id;
              final coins = (data['coinsAmount'] as num?)?.toInt() ?? 0;
              final price = (data['pricePerCoin'] as num?)?.toDouble() ?? 0;
              final total = coins * price;
              final isProcessing = _processingIds.contains(pendingId);
              final createdAt = (data['createdAt'] as Timestamp?)?.toDate();

              return Card(
                color: const Color(0xFF1A1A1A),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text("${_coinFormatter.format(coins)} B2Y Coins",
                              style: GoogleFonts.orbitron(
                                  color: Colors.cyanAccent,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold)),
                          Text(_currencyFormatter.format(total),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text("Vendedor: ${data['sellerName'] ?? '-'}  (${data['sellerId']})",
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12)),
                      Text("Comprador: ${data['buyerName'] ?? '-'}  (${data['buyerId']})",
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12)),
                      if (createdAt != null)
                        Text(
                            "Criado em: ${DateFormat('dd/MM/yyyy HH:mm').format(createdAt)}",
                            style: const TextStyle(
                                color: Colors.white38, fontSize: 11)),
                      const SizedBox(height: 12),
                      if (isProcessing)
                        const Center(
                            child: SizedBox(
                                height: 24,
                                width: 24,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2)))
                      else
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => _reject(pendingId),
                                style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.redAccent,
                                    side: const BorderSide(
                                        color: Colors.redAccent)),
                                child: const Text("Rejeitar"),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () => _approve(pendingId),
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.green),
                                child: const Text("Confirmar Pagamento"),
                              ),
                            ),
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
