// lib/screens/basa/basa_fno_lines_screen.dart
//
// As 7 linhas reais do FNO (confirmadas em bancoamazonia.com.br/linhas-de-fomento/fno).

import 'package:carbon/config/white_label_config.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class _FnoLine {
  final String name;
  final String description;
  final String carbonLink;
  const _FnoLine(this.name, this.description, this.carbonLink);
}

class BasaFnoLinesScreen extends StatelessWidget {
  const BasaFnoLinesScreen({super.key});

  static const _lines = [
    _FnoLine(
        'Energia Verde',
        'Energia renovável, veículos elétricos/híbridos e estrutura de abastecimento elétrico.',
        'Conecta com: financiamento de elétrico → geração de BASA Carbon Coin'),
    _FnoLine(
        'Amazônia Empresarial Verde',
        'Setor empresarial e serviços em bases sustentáveis.',
        'Conecta com: frota empresarial monitorada no app'),
    _FnoLine(
        'Biodiversidade',
        'Projetos rurais de impacto positivo e aproveitamento consciente de recursos.',
        'Conecta com: Passaporte Ambiental de área preservada'),
    _FnoLine(
        'Amazônia Infraestrutura Verde',
        'Infraestrutura com critério de sustentabilidade.',
        'Conecta com: Green Opportunities do app'),
    _FnoLine(
        'Amazônia Rural',
        'Ampliação, modernização, reforma ou custeio de atividades rurais.',
        'Conecta com: manejo de pecuária e produção rural'),
    _FnoLine('Amazônia Empresarial', 'Comércio, serviços e indústrias.',
        'Conecta com: empresas que compensam via Extrato de Carbono'),
    _FnoLine('Amazônia Infraestrutura', 'Projetos de infraestrutura em geral.',
        'Conecta com: projetos do Amazônia Marketplace'),
  ];

  void _solicitar(BuildContext context, String lineName) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF14241A),
        title: const Text('Solicitação enviada',
            style: TextStyle(color: Colors.white)),
        content: Text(
          'Seu interesse em "$lineName" foi registrado. Um gerente do Banco da Amazônia entrará em contato.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK', style: TextStyle(color: Color(0xFF00E12D))),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A140E),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A140E),
        elevation: 0,
        title: Text('Linhas de Crédito FNO',
            style: GoogleFonts.rajdhani(
                fontWeight: FontWeight.bold, color: Colors.white)),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _lines.length,
        itemBuilder: (context, i) {
          final line = _lines[i];
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: 400 + i * 80),
            curve: Curves.easeOut,
            builder: (context, v, child) => Opacity(
                opacity: v,
                child: Transform.translate(
                    offset: Offset(0, (1 - v) * 16), child: child)),
            child: Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFF14241A),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.eco,
                          color: WhiteLabelConfig.primaryColor, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('FNO · ${line.name}',
                            style: GoogleFonts.rajdhani(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 17)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(line.description,
                      style:
                          const TextStyle(color: Colors.white60, fontSize: 13)),
                  const SizedBox(height: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color:
                          WhiteLabelConfig.primaryColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(line.carbonLink,
                        style: TextStyle(
                            color: WhiteLabelConfig.primaryColor,
                            fontSize: 12)),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => _solicitar(context, line.name),
                      style: OutlinedButton.styleFrom(
                          side:
                              BorderSide(color: WhiteLabelConfig.primaryColor),
                          padding: const EdgeInsets.symmetric(vertical: 10)),
                      child: Text('Solicitar esta linha',
                          style:
                              TextStyle(color: WhiteLabelConfig.primaryColor)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
