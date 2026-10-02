// lib/screens/basa/basa_card_points_screen.dart
//
// MOCK de conceito — demonstra a ideia de converter uso do cartão BASA em
// BASA Carbon Coin. Não há integração real com API de cartão do banco.
// Valores ilustrativos, editáveis na hora da demo.

import 'package:carbon/config/white_label_config.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class BasaCardPointsScreen extends StatefulWidget {
  const BasaCardPointsScreen({super.key});

  @override
  State<BasaCardPointsScreen> createState() => _BasaCardPointsScreenState();
}

class _BasaCardPointsScreenState extends State<BasaCardPointsScreen> {
  double _gastoSimulado = 1200;

  int get _coinsEstimados => _gastoSimulado.round();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        backgroundColor: Colors.grey[900],
        title: Text(
          'Cartão BASA → BASA Carbon Coin',
          style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, color: Colors.amber, size: 18),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Demonstração de conceito — ainda sem integração real com o cartão BASA. Valores ilustrativos.',
                      style: TextStyle(color: Colors.amber, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            const Text(
              'Simule um gasto mensal no cartão',
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
            Slider(
              value: _gastoSimulado,
              min: 0,
              max: 10000,
              divisions: 100,
              activeColor: WhiteLabelConfig.primaryColor,
              label: 'R\$ ${_gastoSimulado.round()}',
              onChanged: (v) => setState(() => _gastoSimulado = v),
            ),
            Text(
              'R\$ ${_gastoSimulado.round()}',
              textAlign: TextAlign.center,
              style: GoogleFonts.orbitron(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 28),
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: WhiteLabelConfig.primaryColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: WhiteLabelConfig.primaryColor),
              ),
              child: Column(
                children: [
                  Text(
                    '$_coinsEstimados BASA Carbon Coin',
                    style: GoogleFonts.orbitron(
                      color: WhiteLabelConfig.primaryColor,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'estimativa — fator a definir com o BASA',
                    style: TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            const Text(
              'Resgatável em (conceito)',
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 10),
            ...[
              'Desconto em recarga de veículo elétrico',
              'Prioridade em linhas de crédito verde (FNO)',
              'Chamar corrida (99/Uber) com desconto sustentável',
              'Benefícios em produtos sustentáveis BASA',
            ].map(
              (t) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      color: WhiteLabelConfig.primaryColor,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        t,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
