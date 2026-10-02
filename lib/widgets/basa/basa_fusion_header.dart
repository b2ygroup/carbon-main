// lib/widgets/basa/basa_fusion_header.dart
//
// Cabeçalho de fusão, vive DENTRO do Cockpit — não é mais tela separada.
// Mostra B2Y Carbon (tecnologia já existente) se conectando ao BASA
// (identidade/produtos do banco), com uma linha de energia pulsante entre os dois.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:carbon/widgets/basa/basa_logo.dart';

class BasaFusionHeader extends StatefulWidget {
  const BasaFusionHeader({super.key});

  @override
  State<BasaFusionHeader> createState() => _BasaFusionHeaderState();
}

class _BasaFusionHeaderState extends State<BasaFusionHeader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0A1A12), Color(0xFF14241A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _badge('B2Y', 'já em produção', const Color(0xFF00BFFF)),
              AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) {
                  final glow = 6 + (_pulseController.value * 14);
                  return Container(
                    width: 48,
                    height: 2,
                    decoration: BoxDecoration(
                      color: const Color(0xFF00E12D),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF00E12D).withValues(alpha: 0.8),
                          blurRadius: glow,
                        ),
                      ],
                    ),
                  );
                },
              ),
              const Column(
                children: [
                  BasaLogo(size: 44, glow: true),
                  SizedBox(height: 6),
                  Text(
                    'Banco da Amazônia',
                    style: TextStyle(color: Colors.white38, fontSize: 10),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'BASA Amazônia Carbon',
            style: GoogleFonts.fraunces(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Tecnologia já validada + identidade e produtos do banco.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white54, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _badge(String label, String subtitle, Color color) {
    return Column(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 2),
            boxShadow: [
              BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 12),
            ],
          ),
          child: Center(
            child: Text(
              label,
              style: GoogleFonts.rajdhani(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: const TextStyle(color: Colors.white38, fontSize: 10),
        ),
      ],
    );
  }
}
