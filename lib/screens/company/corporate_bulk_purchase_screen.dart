// lib/screens/company/corporate_bulk_purchase_screen.dart
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class CorporateBulkPurchaseScreen extends StatefulWidget {
  const CorporateBulkPurchaseScreen({super.key});

  @override
  State<CorporateBulkPurchaseScreen> createState() =>
      _CorporateBulkPurchaseScreenState();
}

class _CorporateBulkPurchaseScreenState
    extends State<CorporateBulkPurchaseScreen> {
  static const Color primaryColor = Color(0xFF00BFFF);
  static const Color secondaryColor = Color(0xFF00FFFF);
  static final Color errorColor = Colors.redAccent[100]!;
  final _currencyFormatter =
      NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

  final TextEditingController _coinsController = TextEditingController();
  bool _isSubmitting = false;

  double get _basePricePerCoin => 0.25;

  ({double pricePerCoin, double discount, double totalPriceBRL})? get _preview {
    final coins = int.tryParse(_coinsController.text.trim());
    if (coins == null || coins <= 0) return null;
    double discount;
    if (coins >= 20000) {
      discount = 0.15;
    } else if (coins >= 5000) {
      discount = 0.10;
    } else if (coins >= 1000) {
      discount = 0.05;
    } else {
      discount = 0.0;
    }
    final pricePerCoin = _basePricePerCoin * (1 - discount);
    return (
      pricePerCoin: pricePerCoin,
      discount: discount,
      totalPriceBRL: coins * pricePerCoin
    );
  }

  Future<void> _submit() async {
    final coins = int.tryParse(_coinsController.text.trim());
    if (coins == null || coins <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Informe uma quantidade válida de B2Y Coins.'),
          backgroundColor: Colors.orangeAccent));
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final callable =
          FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('requestBulkPurchase');
      final response =
          await callable.call<Map<String, dynamic>>({'coinsRequested': coins});
      final data = response.data;
      final total = (data['totalPriceBRL'] as num?)?.toDouble() ?? 0.0;
      final discount = ((data['discount'] as num?)?.toDouble() ?? 0.0) * 100;

      if (mounted) {
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Colors.grey[900],
            title: Text('Solicitação Enviada',
                style: GoogleFonts.orbitron(color: primaryColor)),
            content: Text(
              'Valor total: ${_currencyFormatter.format(total)}\nDesconto aplicado: ${discount.toStringAsFixed(0)}%\n\nNossa equipe vai entrar em contato pra confirmar o pagamento. As B2Y Coins são creditadas assim que o pagamento for confirmado.',
              style: const TextStyle(color: Colors.white70),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child:
                    const Text('OK', style: TextStyle(color: secondaryColor)),
              ),
            ],
          ),
        );
        if (mounted) Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao solicitar: $e'),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Compra Corporativa em Volume',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF1A1A1A),
        elevation: 0,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Faixas de desconto',
                style: GoogleFonts.rajdhani(
                    color: primaryColor,
                    fontSize: 16,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            _tierRow('Até 999 coins', 'sem desconto'),
            _tierRow('1.000 a 4.999 coins', '5% de desconto'),
            _tierRow('5.000 a 19.999 coins', '10% de desconto'),
            _tierRow('20.000+ coins', '15% de desconto'),
            const SizedBox(height: 24),
            TextField(
              controller: _coinsController,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Quantidade de B2Y Coins',
                labelStyle: const TextStyle(color: Colors.white70),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.05),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 16),
            if (preview != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: primaryColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border:
                      Border.all(color: primaryColor.withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        'Preço por coin: ${_currencyFormatter.format(preview.pricePerCoin)}',
                        style: const TextStyle(color: Colors.white70)),
                    if (preview.discount > 0)
                      Text(
                          'Desconto: ${(preview.discount * 100).toStringAsFixed(0)}%',
                          style: const TextStyle(color: Colors.greenAccent)),
                    const SizedBox(height: 6),
                    Text(
                        'Total: ${_currencyFormatter.format(preview.totalPriceBRL)}',
                        style: GoogleFonts.orbitron(
                            color: primaryColor,
                            fontSize: 20,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            const SizedBox(height: 24),
            _isSubmitting
                ? const Center(
                    child: CircularProgressIndicator(color: primaryColor))
                : ElevatedButton(
                    onPressed: preview != null ? _submit : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Solicitar Compra'),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _tierRow(String range, String discount) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(range,
              style: const TextStyle(color: Colors.white70, fontSize: 13)),
          Text(discount,
              style: const TextStyle(color: Colors.white54, fontSize: 13)),
        ],
      ),
    );
  }
}
