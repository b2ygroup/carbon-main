// lib/screens/admin_users_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class AdminUsersScreen extends StatelessWidget {
  const AdminUsersScreen({super.key});

  static const Color accentColor = Color(0xFFFFC107);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      appBar: AppBar(
        title:
            Text('Usuários', style: GoogleFonts.orbitron(color: accentColor)),
        backgroundColor: Colors.black,
        elevation: 0,
        iconTheme: const IconThemeData(color: accentColor),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .orderBy('createdAt', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
                child: CircularProgressIndicator(color: accentColor));
          }
          if (snapshot.hasError) {
            return Center(
                child: Text('Erro: ${snapshot.error}',
                    style: const TextStyle(color: Colors.redAccent)));
          }
          final docs = snapshot.data?.docs ?? [];
          final pfCount = docs
              .where((d) => (d.data() as Map)['accountType'] != 'PJ')
              .length;
          final pjCount = docs
              .where((d) => (d.data() as Map)['accountType'] == 'PJ')
              .length;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    _statChip('Total', docs.length.toString()),
                    const SizedBox(width: 10),
                    _statChip('Pessoa Física', pfCount.toString()),
                    const SizedBox(width: 10),
                    _statChip('Empresa', pjCount.toString()),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final data = docs[index].data() as Map<String, dynamic>;
                    final userId = docs[index].id;
                    final isPJ = data['accountType'] == 'PJ';
                    return Card(
                      color: Colors.grey[900],
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(
                            isPJ ? Icons.corporate_fare : Icons.person_outline,
                            color: accentColor),
                        title: Text(data['fullName'] ?? 'Sem nome',
                            style: const TextStyle(color: Colors.white)),
                        subtitle: Text(data['email'] ?? userId,
                            style: const TextStyle(
                                color: Colors.white54, fontSize: 12)),
                        trailing: _WalletBalanceLabel(userId: userId),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _statChip(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: Colors.grey[900],
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accentColor.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Text(value,
                style: GoogleFonts.orbitron(
                    color: accentColor,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            Text(label,
                style: const TextStyle(color: Colors.white54, fontSize: 10)),
          ],
        ),
      ),
    );
  }
}

class _WalletBalanceLabel extends StatelessWidget {
  final String userId;
  const _WalletBalanceLabel({required this.userId});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('wallets')
          .doc(userId)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData || !snapshot.data!.exists) {
          return const Text('—',
              style: TextStyle(color: Colors.white24, fontSize: 12));
        }
        final balance =
            ((snapshot.data!.data() as Map)['balance'] as num?)?.toDouble() ??
                0.0;
        return Text('B2Y ${NumberFormat("#,##0.00", "pt_BR").format(balance)}',
            style: const TextStyle(
                color: Colors.greenAccent,
                fontSize: 12,
                fontWeight: FontWeight.w600));
      },
    );
  }
}
