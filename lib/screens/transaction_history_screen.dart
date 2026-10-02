// lib/screens/transaction_history_screen.dart

import 'package:carbon/models/transaction_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';

class TransactionHistoryScreen extends StatefulWidget {
  const TransactionHistoryScreen({super.key});

  @override
  State<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

class _TransactionHistoryScreenState extends State<TransactionHistoryScreen> {
  final String? userId = FirebaseAuth.instance.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    // Inicializa os dados de localização para formatação de data em português
    initializeDateFormatting('pt_BR', null);
  }

  Stream<List<TransactionModel>> _getTransactionsStream() {
    if (userId == null) {
      return Stream.value([]);
    }
    return FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('transactions')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => TransactionModel.fromFirestore(doc))
              .toList(),
        );
  }

  Stream<QuerySnapshot> _getPendingPixStream() {
    if (userId == null) {
      return const Stream.empty();
    }
    return FirebaseFirestore.instance
        .collection('pix_purchase_requests')
        .where('userId', isEqualTo: userId)
        .where('status', isEqualTo: 'pendente')
        .orderBy('createdAt', descending: true)
        .snapshots();
  }

  Widget _buildPendingSection() {
    return StreamBuilder<QuerySnapshot>(
      stream: _getPendingPixStream(),
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return const SizedBox.shrink();
        }
        final docs = snapshot.data!.docs;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.hourglass_top,
                    color: Colors.amberAccent[100],
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Aguardando confirmação',
                    style: GoogleFonts.rajdhani(
                      color: Colors.amberAccent[100],
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
            ...docs.map((doc) {
              final data = doc.data() as Map<String, dynamic>;
              final amount = (data['amountBRL'] as num?)?.toDouble() ?? 0.0;
              final packageName = data['packageName'] as String? ?? 'Pacote';
              final coins = data['coinsRequested'];
              final referenceCode = data['referenceCode'] as String?;
              final createdAt = data['createdAt'] as Timestamp?;
              final formattedDate = createdAt != null
                  ? DateFormat(
                      'dd/MM/yyyy \'às\' HH:mm',
                      'pt_BR',
                    ).format(createdAt.toDate())
                  : '';

              return Card(
                color: Colors.amberAccent.withValues(alpha: 0.08),
                margin: const EdgeInsets.symmetric(vertical: 6.0),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: Colors.amberAccent.withValues(alpha: 0.3),
                  ),
                ),
                child: ListTile(
                  leading: Icon(
                    Icons.pix,
                    color: Colors.amberAccent[100],
                    size: 28,
                  ),
                  title: Text(
                    '$packageName — $coins B2Y Coins',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    referenceCode != null
                        ? '$formattedDate · Ref: $referenceCode'
                        : formattedDate,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 12,
                    ),
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'R\$ ${amount.toStringAsFixed(2)}',
                        style: GoogleFonts.orbitron(
                          color: Colors.amberAccent[100],
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Pendente',
                        style: TextStyle(
                          color: Colors.amberAccent[100],
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
            const SizedBox(height: 8),
            Divider(color: Colors.white.withValues(alpha: 0.15)),
            const SizedBox(height: 4),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Extrato da Carteira',
          style: GoogleFonts.rajdhani(fontWeight: FontWeight.w700),
        ),
        backgroundColor: Colors.grey[900],
      ),
      body: StreamBuilder<List<TransactionModel>>(
        stream: _getTransactionsStream(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: SpinKitFadingCube(color: Colors.cyanAccent, size: 50.0),
            );
          }
          if (snapshot.hasError) {
            return Center(
              child: Text(
                'Erro ao carregar o histórico: ${snapshot.error}',
                style: const TextStyle(color: Colors.red),
              ),
            );
          }

          final transactions = snapshot.data ?? [];

          return ListView(
            padding: const EdgeInsets.all(10.0),
            children: [
              _buildPendingSection(),
              if (transactions.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 60),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(
                          Icons.history_toggle_off,
                          size: 60,
                          color: Colors.grey[700],
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Nenhuma transação encontrada.',
                          style: TextStyle(color: Colors.white70, fontSize: 16),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...transactions.map((transaction) {
                  final isCredit = transaction.amount > 0;
                  final color = isCredit
                      ? Colors.greenAccent[400]
                      : Colors.redAccent[100];
                  final icon = isCredit
                      ? Icons.add_circle_outline
                      : Icons.remove_circle_outline;
                  final formattedDate = DateFormat(
                    'dd/MM/yyyy \'às\' HH:mm',
                    'pt_BR',
                  ).format(transaction.createdAt.toDate());

                  return Card(
                    color: Colors.grey[850]?.withValues(alpha: 0.8),
                    margin: const EdgeInsets.symmetric(vertical: 6.0),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: ListTile(
                      leading: Icon(icon, color: color, size: 30),
                      title: Text(
                        transaction.description,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        formattedDate,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 12,
                        ),
                      ),
                      trailing: Text(
                        '${isCredit ? '+' : ''}${transaction.amount.toStringAsFixed(0)}',
                        style: GoogleFonts.orbitron(
                          color: color,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  );
                }),
            ],
          );
        },
      ),
    );
  }
}
