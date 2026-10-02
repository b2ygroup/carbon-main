// lib/screens/admin_operations_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class AdminOperationsScreen extends StatefulWidget {
  const AdminOperationsScreen({super.key});

  @override
  State<AdminOperationsScreen> createState() => _AdminOperationsScreenState();
}

class _AdminOperationsScreenState extends State<AdminOperationsScreen> {
  static const Color accentColor = Color(0xFFFFC107);
  final _numberFormatter = NumberFormat("#,##0.00", "pt_BR");

  Future<void> _showAdjustDialog(
      String userId, String userName, double currentBalance) async {
    final amountController = TextEditingController();
    final reasonController = TextEditingController();
    bool isCredit = true;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: Colors.grey[900],
          title: Text('Ajustar Saldo — $userName',
              style: GoogleFonts.orbitron(color: accentColor, fontSize: 15)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                    'Saldo atual: B2Y ${_numberFormatter.format(currentBalance)}',
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 12)),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                        value: true,
                        label: Text('Creditar'),
                        icon: Icon(Icons.add)),
                    ButtonSegment(
                        value: false,
                        label: Text('Debitar'),
                        icon: Icon(Icons.remove)),
                  ],
                  selected: {isCredit},
                  onSelectionChanged: (s) =>
                      setDialogState(() => isCredit = s.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'Quantidade de B2Y Coins',
                      labelStyle: TextStyle(color: Colors.white54)),
                ),
                TextField(
                  controller: reasonController,
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'Motivo (obrigatório)',
                      labelStyle: TextStyle(color: Colors.white54)),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancelar',
                    style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: accentColor, foregroundColor: Colors.black),
              onPressed: () async {
                final amount = double.tryParse(
                    amountController.text.trim().replaceAll(',', '.'));
                final reason = reasonController.text.trim();
                if (amount == null || amount <= 0) {
                  ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                      content: Text('Quantidade inválida.'),
                      backgroundColor: Colors.orangeAccent));
                  return;
                }
                if (reason.length < 5) {
                  ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                      content: Text('Descreva o motivo (mínimo 5 caracteres).'),
                      backgroundColor: Colors.orangeAccent));
                  return;
                }
                try {
                  final callable = FirebaseFunctions.instanceFor(
                          region: 'southamerica-east1')
                      .httpsCallable('adminAdjustWalletBalance');
                  await callable.call<Map<Object?, Object?>>({
                    'targetUserId': userId,
                    'amount': isCredit ? amount : -amount,
                    'reason': reason,
                  });
                  if (!ctx.mounted) return;
                  Navigator.of(ctx).pop();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Saldo ajustado.'),
                      backgroundColor: Colors.green));
                } catch (e) {
                  if (!ctx.mounted) return;
                  ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                      content: Text('Erro: $e'),
                      backgroundColor: Colors.redAccent));
                }
              },
              child: const Text('Confirmar'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _cancelSellOrder(String orderId, String sellerName) async {
    final reasonController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: Text('Cancelar Ordem — $sellerName',
            style: GoogleFonts.orbitron(color: accentColor, fontSize: 15)),
        content: TextField(
          controller: reasonController,
          maxLines: 2,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
              labelText: 'Motivo (obrigatório)',
              labelStyle: TextStyle(color: Colors.white54)),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child:
                  const Text('Voltar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cancelar Ordem'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final reason = reasonController.text.trim();
    if (reason.length < 5) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Descreva o motivo (mínimo 5 caracteres).'),
          backgroundColor: Colors.orangeAccent));
      return;
    }
    try {
      final callable =
          FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('adminCancelSellOrder');
      await callable
          .call<Map<Object?, Object?>>({'orderId': orderId, 'reason': reason});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Ordem cancelada, saldo destravado.'),
          backgroundColor: Colors.green));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Erro: $e'), backgroundColor: Colors.redAccent));
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: const Color(0xFF0D0D0D),
        appBar: AppBar(
          title: Text('Correção de Operações',
              style: GoogleFonts.orbitron(color: accentColor, fontSize: 16)),
          backgroundColor: Colors.black,
          elevation: 0,
          iconTheme: const IconThemeData(color: accentColor),
          bottom: const TabBar(
            indicatorColor: accentColor,
            labelColor: accentColor,
            unselectedLabelColor: Colors.white54,
            tabs: [
              Tab(text: 'Ajustar Saldo'),
              Tab(text: 'Ordens Travadas'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildUsersTab(),
            _buildStuckOrdersTab(),
          ],
        ),
      ),
    );
  }

  Widget _buildUsersTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
              child: CircularProgressIndicator(color: accentColor));
        }
        final docs = snapshot.data?.docs ?? [];
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final data = docs[index].data() as Map<String, dynamic>;
            final userId = docs[index].id;
            final name = data['fullName'] ?? 'Sem nome';
            return StreamBuilder<DocumentSnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('wallets')
                  .doc(userId)
                  .snapshots(),
              builder: (context, walletSnap) {
                final balance = walletSnap.hasData && walletSnap.data!.exists
                    ? ((walletSnap.data!.data() as Map)['balance'] as num?)
                            ?.toDouble() ??
                        0.0
                    : 0.0;
                return Card(
                  color: Colors.grey[900],
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading:
                        const Icon(Icons.person_outline, color: accentColor),
                    title:
                        Text(name, style: const TextStyle(color: Colors.white)),
                    subtitle: Text('B2Y ${_numberFormatter.format(balance)}',
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 12)),
                    trailing: TextButton(
                      onPressed: () => _showAdjustDialog(userId, name, balance),
                      child: const Text('Ajustar',
                          style: TextStyle(color: accentColor)),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildStuckOrdersTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('sell_orders')
          .where('status', isEqualTo: 'active')
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
              child: CircularProgressIndicator(color: accentColor));
        }
        final docs = snapshot.data?.docs ?? [];
        if (docs.isEmpty) {
          return const Center(
              child: Text('Nenhuma ordem ativa.',
                  style: TextStyle(color: Colors.white54)));
        }
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final data = docs[index].data() as Map<String, dynamic>;
            final orderId = docs[index].id;
            final sellerName = data['sellerName'] ?? 'Vendedor';
            final coins = data['coinsToSell'];
            final price = data['pricePerCoin'];
            return Card(
              color: Colors.grey[900],
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading:
                    const Icon(Icons.storefront_outlined, color: accentColor),
                title: Text('$sellerName — $coins B2Y Coins',
                    style: const TextStyle(color: Colors.white)),
                subtitle: Text('Preço: R\$ $price/coin',
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 12)),
                trailing: TextButton(
                  onPressed: () => _cancelSellOrder(orderId, sellerName),
                  child: const Text('Cancelar',
                      style: TextStyle(color: Colors.redAccent)),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
