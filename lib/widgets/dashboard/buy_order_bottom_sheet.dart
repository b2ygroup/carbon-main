// lib/widgets/dashboard/buy_order_bottom_sheet.dart
//
// A compra P2P não transfere mais coin na hora. O comprador confirma que
// vai fazer o acerto em reais por fora — isso cria um pedido pendente, e
// só o admin, depois de confirmar que o pagamento realmente aconteceu,
// libera a transferência de verdade (mesmo padrão do PIX manual).

import 'package:carbon/models/sell_order_model.dart';
import 'package:carbon/services/wallet_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class BuyOrderBottomSheet extends StatefulWidget {
  final SellOrder sellOrder;
  const BuyOrderBottomSheet({super.key, required this.sellOrder});

  @override
  State<BuyOrderBottomSheet> createState() => _BuyOrderBottomSheetState();
}

class _BuyOrderBottomSheetState extends State<BuyOrderBottomSheet> {
  final _currencyFormatter =
      NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  bool _isProcessing = false;

  Future<void> _executePurchase() async {
    setState(() => _isProcessing = true);

    final buyerId = FirebaseAuth.instance.currentUser?.uid;
    if (buyerId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text("Sua sessão expirou. Faça login novamente."),
          backgroundColor: Colors.redAccent));
      setState(() => _isProcessing = false);
      return;
    }

    try {
      await WalletService().requestP2PPurchase(widget.sellOrder.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(p2pErrorMessage(e)),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.sellOrder;
    final totalAmount = order.coinsToSell * order.pricePerCoin;

    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            24, 24, 24, MediaQuery.of(context).viewInsets.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text("Confirmar Compra",
                textAlign: TextAlign.center,
                style: GoogleFonts.rajdhani(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.white)),
            const SizedBox(height: 24),
            _buildSummaryRow("Quantidade:",
                "${NumberFormat("#,##0", "pt_BR").format(order.coinsToSell)} B2Y Coins"),
            const Divider(color: Colors.white12),
            _buildSummaryRow("Preço por Moeda:",
                _currencyFormatter.format(order.pricePerCoin)),
            const Divider(color: Colors.white24, thickness: 1.5),
            const SizedBox(height: 8),
            _buildSummaryRow(
                "TOTAL A COMBINAR:", _currencyFormatter.format(totalAmount),
                isTotal: true),
            const SizedBox(height: 8),
            const SizedBox(height: 4),
            const Text(
              "Como funciona:\n"
              "1. Você pede a compra e a oferta é reservada para você.\n"
              "2. Combine e pague o valor em reais ao vendedor.\n"
              "3. A equipe B2Y confirma o pagamento e as coins entram na sua carteira.\n\n"
              "Seu saldo só muda no passo 3 — isso protege comprador e vendedor. Acompanhe em Meus pedidos P2P.",
              style: TextStyle(color: Colors.white54, fontSize: 12.5, height: 1.35),
            ),
            const SizedBox(height: 32),
            if (_isProcessing)
              const Center(
                  child: SpinKitFadingCube(color: Colors.greenAccent, size: 40))
            else
              ElevatedButton(
                onPressed: _executePurchase,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text("Pedir compra",
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text("Cancelar",
                  style: TextStyle(color: Colors.white70)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryRow(String title, String value, {bool isTotal = false}) {
    final valueStyle = GoogleFonts.orbitron(
      fontSize: isTotal ? 20 : 16,
      fontWeight: isTotal ? FontWeight.bold : FontWeight.normal,
      color: Colors.white,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title,
              style: const TextStyle(color: Colors.white70, fontSize: 14)),
          Text(value, style: valueStyle),
        ],
      ),
    );
  }
}
