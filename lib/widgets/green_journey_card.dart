// lib/widgets/green_journey_card.dart
//
// Transforma o CO2 salvo num número frio em algo que dá vontade de ver de
// novo — equivalência em árvores (estimativa pública, não valor oficial) +
// barra de progresso até o próximo marco redondo, com sensação de conquista.
import 'package:animated_digit/animated_digit.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

// Uma árvore adulta absorve, em média, ~22kg de CO2 por ano (estimativa
// pública amplamente usada em comunicação ambiental — não é medição
// certificada por árvore específica).
const double _kgCo2PerTreeEquivalent = 22.0;

class GreenJourneyCard extends StatelessWidget {
  final String userId;
  const GreenJourneyCard({super.key, required this.userId});

  double _nextMilestone(double current) {
    if (current < 50) return 50;
    if (current < 100) return 100;
    if (current < 250) return 250;
    if (current < 500) return 500;
    if (current < 1000) return 1000;
    return ((current / 500).ceil() + 1) * 500;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('trips')
          .where('userId', isEqualTo: userId)
          .snapshots(),
      builder: (context, snapshot) {
        double totalSaved = 0.0;
        if (snapshot.hasData) {
          for (var doc in snapshot.data!.docs) {
            totalSaved +=
                (doc.data() as Map<String, dynamic>)['co2SavedKg'] as num? ??
                    0.0;
          }
        }

        final treeEquivalent = (totalSaved / _kgCo2PerTreeEquivalent).floor();
        final milestone = _nextMilestone(totalSaved);
        final progress = (totalSaved / milestone).clamp(0.0, 1.0);
        final remaining = (milestone - totalSaved).clamp(0.0, milestone);

        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0F6E56), Color(0xFF1A3D33)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.park, color: Colors.white, size: 22),
                  const SizedBox(width: 8),
                  Text('SUA JORNADA VERDE',
                      style: GoogleFonts.rajdhani(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2)),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('$treeEquivalent',
                      style: GoogleFonts.orbitron(
                          color: Colors.white,
                          fontSize: 42,
                          fontWeight: FontWeight.bold,
                          height: 1.0)),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                        treeEquivalent == 1
                            ? 'árvore equivalente\nsalva por você'
                            : 'árvores equivalentes\nsalvas por você',
                        style: GoogleFonts.poppins(
                            color: Colors.white70, fontSize: 12, height: 1.2)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text('Equivalência estimada, não é medição por árvore',
                  style: TextStyle(color: Colors.white38, fontSize: 10)),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  backgroundColor: Colors.white.withValues(alpha: 0.15),
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Color(0xFF00E6A8)),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  AnimatedDigitWidget(
                    value: totalSaved,
                    fractionDigits: 1,
                    suffix: ' kg salvos',
                    textStyle:
                        const TextStyle(color: Colors.white70, fontSize: 11.5),
                  ),
                  Text(
                      'Faltam ${remaining.toStringAsFixed(0)} kg pro próximo marco',
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 11.5)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
