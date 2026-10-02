// lib/screens/basa/basa_hub_screen.dart
//
// MOCK de conceito completo, reunindo todos os módulos descritos na
// apresentação BASA Amazônia Carbon (Carbon Mobility, Carbon Score,
// Amazônia Viva, Green Score, Green Opportunities, Carteira de Impacto).
// Números iguais aos usados como exemplo na própria apresentação, pra
// bater com o que será mostrado na reunião. Nenhum desses módulos tem
// cálculo real por trás ainda — são mock de UX pra validar o conceito
// com o BASA antes de construir a versão funcional de cada um.

import 'package:carbon/config/white_label_config.dart';
import 'package:carbon/screens/basa/basa_card_points_screen.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class BasaHubScreen extends StatelessWidget {
  const BasaHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A140E),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A140E),
        elevation: 0,
        title: Text('BASA Amazônia Carbon',
            style: GoogleFonts.rajdhani(
                fontWeight: FontWeight.bold, color: Colors.white)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _mockBanner(),
            const SizedBox(height: 20),
            _carbonScoreCard(),
            const SizedBox(height: 16),
            _carbonMobilityCard(),
            const SizedBox(height: 16),
            _cardPointsEntry(context),
            const SizedBox(height: 16),
            _passaporteAmbientalCard(),
            const SizedBox(height: 16),
            _greenScoreCard(),
            const SizedBox(height: 16),
            _greenOpportunitiesCard(),
            const SizedBox(height: 16),
            _carteiraImpactoCard(),
            const SizedBox(height: 16),
            _marketplaceCard(),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _mockBanner() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: Colors.amber.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.amber.withValues(alpha: 0.4))),
      child: const Row(
        children: [
          Icon(Icons.info_outline, color: Colors.amber, size: 16),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Visão de conceito para avaliação do BASA — dados ilustrativos.',
              style: TextStyle(color: Colors.amber, fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({required String label, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF14241A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: GoogleFonts.rajdhani(
                  color: WhiteLabelConfig.primaryColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _statRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(color: Colors.white60, fontSize: 13)),
          Text(value,
              style: TextStyle(
                  color: valueColor ?? Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  // Módulo 1 — Carbon Mobility (p.12 da apresentação)
  Widget _carbonMobilityCard() {
    return _sectionCard(
      label: 'MÓDULO · CARBON MOBILITY',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _statRow('Distância (mês)', '1.250 km'),
          _statRow('Emissão', '238 kg CO₂e'),
          _statRow('Compensado', '100%',
              valueColor: WhiteLabelConfig.primaryColor),
          _statRow('Carbon Coins', '+1.250',
              valueColor: WhiteLabelConfig.primaryColor),
        ],
      ),
    );
  }

  // Módulo 3 — Carbon Score (p.14)
  Widget _carbonScoreCard() {
    return _sectionCard(
      label: 'MÓDULO · CARBON SCORE',
      child: Row(
        children: [
          Column(
            children: [
              Text('86',
                  style: GoogleFonts.orbitron(
                      color: WhiteLabelConfig.primaryColor,
                      fontSize: 42,
                      fontWeight: FontWeight.bold)),
              const Text('de 100',
                  style: TextStyle(color: Colors.white54, fontSize: 11)),
            ],
          ),
          const SizedBox(width: 24),
          Expanded(
            child: Column(
              children: [
                _statRow('Mobilidade', '92'),
                _statRow('Emissões evitadas', '87'),
                _statRow('Compensação', '100'),
                _statRow('Preservação', '78'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cardPointsEntry(BuildContext context) {
    return InkWell(
      onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const BasaCardPointsScreen())),
      child: _sectionCard(
        label: 'MÓDULO · CARTÃO BASA → CARBON COINS',
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Text(
                  'Simular conversão de gasto no cartão em Carbon Coins',
                  style: TextStyle(color: Colors.white70, fontSize: 13)),
            ),
            Icon(Icons.chevron_right, color: WhiteLabelConfig.primaryColor),
          ],
        ),
      ),
    );
  }

  // Módulo 4 — Amazônia Viva / Passaporte Ambiental (p.15)
  Widget _passaporteAmbientalCard() {
    return _sectionCard(
      label: 'MÓDULO · AMAZÔNIA VIVA — PASSAPORTE AMBIENTAL',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Fazenda / Reserva',
                  style: TextStyle(color: Colors.white70)),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                    color: WhiteLabelConfig.primaryColor,
                    borderRadius: BorderRadius.circular(20)),
                child: const Text('Preservada',
                    style: TextStyle(
                        color: Colors.black,
                        fontSize: 11,
                        fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _statRow('Área', '1.240 ha'),
          _statRow('Cobertura', '94,8%'),
          _statRow('Risco', 'Baixo', valueColor: WhiteLabelConfig.primaryColor),
          _statRow('Alertas', '0'),
        ],
      ),
    );
  }

  // Módulo 5 — Green Score + Green Credit Intelligence (p.17)
  Widget _greenScoreCard() {
    return _sectionCard(
      label: 'MÓDULO · GREEN SCORE + GREEN CREDIT INTELLIGENCE',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('87',
                  style: GoogleFonts.orbitron(
                      color: WhiteLabelConfig.primaryColor,
                      fontSize: 32,
                      fontWeight: FontWeight.bold)),
              const SizedBox(width: 8),
              const Text('Green Score',
                  style: TextStyle(color: Colors.white70)),
            ],
          ),
          const Divider(color: Colors.white12, height: 24),
          _statRow('Área preservada', '850 ha'),
          _statRow('Risco de desmatamento', 'Baixo'),
          _statRow('Energia renovável', 'Sim'),
          _statRow('Emissões', '−24% a/a',
              valueColor: WhiteLabelConfig.primaryColor),
          const SizedBox(height: 8),
          const Text(
              'Não aprova nem nega crédito sozinho — dá inteligência para análise, dentro das políticas do banco.',
              style: TextStyle(color: Colors.white38, fontSize: 11)),
        ],
      ),
    );
  }

  // Green Opportunities (p.18)
  Widget _greenOpportunitiesCard() {
    return _sectionCard(
      label: 'GREEN OPPORTUNITIES',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _statRow('Diagnóstico', '82 tCO₂e/ano'),
          _statRow('Oportunidade', '−61 tCO₂e/ano',
              valueColor: WhiteLabelConfig.primaryColor),
          const SizedBox(height: 8),
          const Text('Com substituição parcial por veículos elétricos.',
              style: TextStyle(color: Colors.white54, fontSize: 12)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(8)),
            child: const Text(
                'O BASA pode financiar essa transição — linha Energia Verde / FNO.',
                style: TextStyle(color: Colors.white70, fontSize: 12)),
          ),
        ],
      ),
    );
  }

  // Carteira de Impacto (p.21)
  Widget _carteiraImpactoCard() {
    return _sectionCard(
      label: 'MINHA CARTEIRA DE IMPACTO',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Impacto total',
              style: TextStyle(color: Colors.white54, fontSize: 12)),
          Text('1.284 kg CO₂e',
              style: GoogleFonts.orbitron(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold)),
          const Divider(color: Colors.white12, height: 24),
          Row(
            children: [
              Expanded(child: _statRow('Árvores', '182')),
              Expanded(child: _statRow('Área protegida', '12,4 ha')),
            ],
          ),
          Row(
            children: [
              Expanded(
                  child: _statRow('Carbon Coins', '8.420',
                      valueColor: WhiteLabelConfig.primaryColor)),
              Expanded(child: _statRow('Projetos apoiados', '6')),
            ],
          ),
        ],
      ),
    );
  }

  // Amazônia Marketplace (p.20)
  Widget _marketplaceCard() {
    return _sectionCard(
      label: 'AMAZÔNIA MARKETPLACE',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _marketplaceItem(
              'Projeto Castanheira', 'Pará · Conservação · 4.200 ha'),
          _marketplaceItem(
              'Projeto Agrofloresta', 'Amazonas · Bioeconomia · 850 ha'),
          _marketplaceItem(
              'APP / Reserva Legal', 'Recuperação · linha FNO Biodiversidade'),
        ],
      ),
    );
  }

  Widget _marketplaceItem(String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
                color: WhiteLabelConfig.primaryColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 13)),
                Text(subtitle,
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
