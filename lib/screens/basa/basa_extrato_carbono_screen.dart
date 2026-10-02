// lib/screens/basa/basa_extrato_carbono_screen.dart
//
// Mesmo conceito do Extrato de Carbono do C6 Bank (confirmado real, em
// produção): pegada por transação, compensação fracionada direto na tela.
// Diferença real: entradas de MOBILIDADE vêm de GPS/foto verificados.

import 'package:carbon/config/white_label_config.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class _ExtratoItem {
  final String title;
  final String subtitle;
  final double co2Kg;
  final bool verified;
  const _ExtratoItem(this.title, this.subtitle, this.co2Kg, this.verified);
}

class BasaExtratoCarbonoScreen extends StatefulWidget {
  const BasaExtratoCarbonoScreen({super.key});

  @override
  State<BasaExtratoCarbonoScreen> createState() =>
      _BasaExtratoCarbonoScreenState();
}

class _BasaExtratoCarbonoScreenState extends State<BasaExtratoCarbonoScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  final List<_ExtratoItem> _items = const [
    _ExtratoItem(
        'Viagem verificada', '18,4 km · elétrico · GPS + foto', -2.1, true),
    _ExtratoItem(
        'Abastecimento', 'Posto Ipiranga · cartão de crédito', 12.8, false),
    _ExtratoItem('Supermercado', 'Compra no débito', 4.3, false),
    _ExtratoItem(
        'Viagem verificada', '42,0 km · combustão · GPS + foto', 9.6, true),
    _ExtratoItem('Restaurante', 'Pix para pessoa jurídica', 2.1, false),
  ];

  double get _totalKg => _items.fold(0, (sum, i) => sum + i.co2Kg);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1200))
      ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _showCompensarSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF14241A),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Compensar pegada',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text(
                'Crédito certificado real, fracionado a partir de 1 kg — mesmo princípio já validado no mercado.',
                style: TextStyle(color: Colors.white54, fontSize: 13)),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              style: ElevatedButton.styleFrom(
                  backgroundColor: WhiteLabelConfig.primaryColor,
                  padding: const EdgeInsets.symmetric(vertical: 14)),
              child: const Text('Compensar via débito',
                  style: TextStyle(
                      color: Colors.black, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              style: OutlinedButton.styleFrom(
                  side: BorderSide(color: WhiteLabelConfig.primaryColor),
                  padding: const EdgeInsets.symmetric(vertical: 14)),
              child: Text('Compensar com BASA Carbon Coin',
                  style: TextStyle(color: WhiteLabelConfig.primaryColor)),
            ),
          ],
        ),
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
        title: Text('Extrato de Carbono',
            style: GoogleFonts.rajdhani(
                fontWeight: FontWeight.bold, color: Colors.white)),
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.all(16),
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
                        'Demonstração de conceito — valores ilustrativos, mesmo modelo já validado no mercado bancário brasileiro.',
                        style: TextStyle(color: Colors.amber, fontSize: 11.5))),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Pegada do mês',
                    style: TextStyle(color: Colors.white54, fontSize: 13)),
                AnimatedBuilder(
                  animation: _controller,
                  builder: (context, child) {
                    final shown = _totalKg *
                        Curves.easeOutCubic.transform(_controller.value);
                    return Text('${shown.toStringAsFixed(1)} kg CO2e',
                        style: GoogleFonts.orbitron(
                            color: Colors.white,
                            fontSize: 38,
                            fontWeight: FontWeight.bold));
                  },
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => _showCompensarSheet(context),
                    icon: const Icon(Icons.eco_outlined),
                    label: const Text('Compensar agora, a partir de 1 kg'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: WhiteLabelConfig.primaryColor,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: _items.length,
              separatorBuilder: (_, __) => const Divider(color: Colors.white12),
              itemBuilder: (context, i) {
                final item = _items[i];
                final isNegative = item.co2Kg < 0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: item.verified
                              ? WhiteLabelConfig.primaryColor
                                  .withValues(alpha: 0.15)
                              : Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          item.verified
                              ? Icons.verified_outlined
                              : Icons.receipt_long_outlined,
                          color: item.verified
                              ? WhiteLabelConfig.primaryColor
                              : Colors.white38,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.title,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 14)),
                            Text(item.subtitle,
                                style: const TextStyle(
                                    color: Colors.white38, fontSize: 12)),
                          ],
                        ),
                      ),
                      Text(
                        '${isNegative ? '' : '+'}${item.co2Kg.toStringAsFixed(1)} kg',
                        style: TextStyle(
                            color: isNegative
                                ? WhiteLabelConfig.primaryColor
                                : Colors.white70,
                            fontWeight: FontWeight.bold,
                            fontSize: 14),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
