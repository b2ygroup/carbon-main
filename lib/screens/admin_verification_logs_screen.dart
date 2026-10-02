// lib/screens/admin_verification_logs_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class AdminVerificationLogsScreen extends StatelessWidget {
  const AdminVerificationLogsScreen({super.key});

  static const Color accentColor = Color(0xFFFFC107);

  Color _outcomeColor(String outcome) {
    switch (outcome) {
      case 'success':
        return Colors.greenAccent;
      case 'mismatch':
        return Colors.redAccent;
      case 'unreadable':
        return Colors.orangeAccent;
      case 'cancelled':
        return Colors.white38;
      default:
        return Colors.white54;
    }
  }

  String _outcomeLabel(String outcome) {
    switch (outcome) {
      case 'success':
        return 'Sucesso';
      case 'mismatch':
        return 'Placa não confere';
      case 'unreadable':
        return 'Não foi possível ler';
      case 'cancelled':
        return 'Cancelado pelo usuário';
      default:
        return outcome;
    }
  }

  String _stepLabel(String step) {
    switch (step) {
      case 'plate':
        return 'Placa';
      case 'odometer_start':
        return 'Hodômetro Inicial';
      case 'odometer_end':
        return 'Hodômetro Final';
      default:
        return step;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('dd/MM HH:mm', 'pt_BR');

    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      appBar: AppBar(
        title: Text('Log de Verificações',
            style: GoogleFonts.orbitron(color: accentColor, fontSize: 16)),
        backgroundColor: Colors.black,
        elevation: 0,
        iconTheme: const IconThemeData(color: accentColor),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('verification_logs')
            .orderBy('createdAt', descending: true)
            .limit(200)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
                child: CircularProgressIndicator(color: accentColor));
          }
          if (snapshot.hasError) {
            return Center(
                child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text('Erro ao carregar: ${snapshot.error}',
                  style: const TextStyle(color: Colors.redAccent),
                  textAlign: TextAlign.center),
            ));
          }
          final docs = snapshot.data?.docs ?? [];
          if (docs.isEmpty) {
            return const Center(
                child: Text('Nenhum registro de verificação ainda.',
                    style: TextStyle(color: Colors.white54)));
          }

          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data() as Map<String, dynamic>;
              final outcome = data['outcome'] as String? ?? '-';
              final step = data['step'] as String? ?? '-';
              final userId = data['userId'] as String? ?? '-';
              final vehicleId = data['vehicleId'] as String?;
              final ocrResult = data['ocrResult'] as String?;
              final expectedPlate = data['expectedPlate'] as String?;
              final createdAt = data['createdAt'] as Timestamp?;

              return Card(
                color: Colors.grey[900],
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: _outcomeColor(outcome)
                                  .withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                  color: _outcomeColor(outcome)
                                      .withValues(alpha: 0.4)),
                            ),
                            child: Text(_outcomeLabel(outcome),
                                style: TextStyle(
                                    color: _outcomeColor(outcome),
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold)),
                          ),
                          Text(
                              createdAt != null
                                  ? dateFormat.format(createdAt.toDate())
                                  : '-',
                              style: const TextStyle(
                                  color: Colors.white38, fontSize: 11)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(_stepLabel(step),
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(
                          'Usuário: ${userId.substring(0, userId.length > 10 ? 10 : userId.length)}...',
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 11.5)),
                      if (vehicleId != null)
                        Text(
                            'Veículo: ${vehicleId.substring(0, vehicleId.length > 10 ? 10 : vehicleId.length)}...',
                            style: const TextStyle(
                                color: Colors.white54, fontSize: 11.5)),
                      if (ocrResult != null)
                        Text('OCR leu: $ocrResult',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12)),
                      if (expectedPlate != null)
                        Text('Esperado: $expectedPlate',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12)),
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
