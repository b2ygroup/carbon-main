// lib/widgets/basa/basa_wallet_card.dart
//
// Representa a carteira que JÁ EXISTE no B2Y Carbon (saldo, viagens,
// trade) — aqui com a identidade visual do BASA. Valores ilustrativos
// na demo, mas a estrutura (saldo, histórico, trade) é a mesma do app real.

import 'package:carbon/config/white_label_config.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class BasaWalletCard extends StatelessWidget {
  const BasaWalletCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            WhiteLabelConfig.primaryColor.withValues(alpha: 0.15),
            const Color(0xFF14241A)
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.account_balance_wallet_outlined,
                  color: WhiteLabelConfig.primaryColor, size: 18),
              const SizedBox(width: 8),
              Text('CARTEIRA B2Y',
                  style: GoogleFonts.rajdhani(
                      color: WhiteLabelConfig.primaryColor,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2)),
              const Spacer(),
              const Text('já em produção',
                  style: TextStyle(color: Colors.white38, fontSize: 10)),
            ],
          ),
          const SizedBox(height: 10),
          Text('8.420 BASA Carbon Coin',
              style: GoogleFonts.orbitron(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _miniStat('Viagens no mês', '12')),
              Expanded(child: _miniStat('km verificados', '340')),
              Expanded(child: _miniStat('Ordens no Trade', '3')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniStat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(color: Colors.white54, fontSize: 11)),
        Text(value,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.bold)),
      ],
    );
  }
}
