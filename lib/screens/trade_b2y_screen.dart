// lib/screens/trade_b2y_screen.dart
import 'package:carbon/models/sell_order_model.dart';
import 'package:carbon/screens/buy_coins_screen.dart';
import 'package:carbon/screens/p2p_my_orders_screen.dart';
import 'package:carbon/screens/sell_coins_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:carbon/widgets/dashboard/buy_order_bottom_sheet.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:flutter_animate/flutter_animate.dart';

class MarketIndicator extends StatelessWidget {
  final String title;
  final String value;
  final String? subtitle;
  final Color valueColor;

  const MarketIndicator({
    super.key,
    required this.title,
    required this.value,
    this.subtitle,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: Colors.grey[400], fontSize: 12)),
          const SizedBox(height: 4),
          Text(value,
              style: GoogleFonts.orbitron(
                  color: valueColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 16)),
          if (subtitle != null) const SizedBox(height: 2),
          if (subtitle != null)
            Text(subtitle!,
                style: TextStyle(color: Colors.grey[600], fontSize: 10)),
        ],
      ),
    );
  }
}

class TradeB2YScreen extends StatefulWidget {
  const TradeB2YScreen({super.key});

  @override
  State<TradeB2YScreen> createState() => _TradeB2YScreenState();
}

class _TradeB2YScreenState extends State<TradeB2YScreen> {
  final _coinFormatter = NumberFormat("#,##0", "pt_BR");
  final _currencyFormatter =
      NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

  final Stream<QuerySnapshot> _sellOrdersStream = FirebaseFirestore.instance
      .collection('sell_orders')
      .where('status', isEqualTo: 'active')
      .orderBy('pricePerCoin', descending: false)
      .snapshots();

  void _openMyOrders([int tab = 0]) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => P2PMyOrdersScreen(initialTab: tab)));
  }

  void _showPurchaseConfirmation(SellOrder order) {
    if (order.sellerId == FirebaseAuth.instance.currentUser?.uid) {
      // Oferta própria: não dá para comprar; leva o usuário para gerenciá-la.
      _openMyOrders(0);
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.grey[900],
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => BuyOrderBottomSheet(sellOrder: order),
    ).then((success) {
      if (success == true && mounted) {
        // Importante: o pedido foi ENVIADO, a compra só se conclui quando a
        // equipe B2Y confirma o pagamento. Por isso não dizemos "realizada".
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
                "Pedido enviado! Pague o vendedor; as coins entram quando a B2Y confirmar."),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
                label: "ACOMPANHAR",
                textColor: Colors.white,
                onPressed: () => _openMyOrders(1)),
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121212),
        title: Text("B2Y Carbon Trade",
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        elevation: 0,
        actions: [
          TextButton.icon(
            onPressed: _openMyOrders,
            icon: const Icon(Icons.receipt_long_outlined,
                color: Colors.cyanAccent, size: 18),
            label: const Text("Meus pedidos",
                style: TextStyle(color: Colors.cyanAccent)),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12.0),
        child: Column(
          children: [
            _buildMarketIndicators(),
            const SizedBox(height: 16),
            _buildOrderBookSection(),
            _buildActionButtons(),
          ],
        ),
      ),
    );
  }

  Widget _buildMarketIndicators() {
    return Card(
      color: const Color(0xFF1A1A1A),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: StreamBuilder<QuerySnapshot>(
          stream: _sellOrdersStream,
          builder: (context, snapshot) {
            String currentPrice = "---";
            int activeOrders = 0;
            int totalCoinsForSale = 0;

            if (snapshot.hasData) {
              final docs = snapshot.data!.docs;
              activeOrders = docs.length;
              if (docs.isNotEmpty) {
                final firstOrder = SellOrder.fromFirestore(docs.first);
                currentPrice =
                    _currencyFormatter.format(firstOrder.pricePerCoin);
                for (final doc in docs) {
                  totalCoinsForSale += SellOrder.fromFirestore(doc).coinsToSell;
                }
              }
            }

            return Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    MarketIndicator(
                      title: "Melhor Preço",
                      value: currentPrice,
                      subtitle: "menor oferta ativa",
                      valueColor: Colors.cyanAccent,
                    ),
                    MarketIndicator(
                      title: "Ordens Ativas",
                      value: _coinFormatter.format(activeOrders),
                      valueColor: Colors.white,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    MarketIndicator(
                      title: "Coins à Venda",
                      value: _coinFormatter.format(totalCoinsForSale),
                      subtitle: "soma de todas as ofertas",
                      valueColor: Colors.white,
                    ),
                    const MarketIndicator(
                      title: "Volume 24h",
                      value: "em breve",
                      subtitle: "requer histórico no servidor",
                      valueColor: Colors.white38,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    ).animate().fadeIn();
  }

  Widget _buildOrderBookSection() {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("  Livro de Ofertas",
              style: GoogleFonts.rajdhani(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
            child: Row(
              children: [
                Expanded(
                    child: Text("Preço (R\$)",
                        style: TextStyle(color: Colors.white70, fontSize: 12))),
                Expanded(
                    child: Text("Quantidade (B2Y)",
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                        textAlign: TextAlign.center)),
                Expanded(
                    child: Text("Total (R\$)",
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                        textAlign: TextAlign.end)),
              ],
            ),
          ),
          const Divider(color: Colors.white24),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _sellOrdersStream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                      child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                        'Não foi possível carregar as ofertas agora. Verifique a conexão e abra o Trade de novo.\n\n${snapshot.error}',
                        textAlign: TextAlign.center,
                        style:
                            const TextStyle(color: Colors.redAccent, fontSize: 12)),
                  ));
                }
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                      child: SpinKitFadingCube(
                          color: Colors.cyanAccent, size: 30));
                }
                if (snapshot.data!.docs.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.storefront_outlined,
                              color: Colors.white24, size: 44),
                          const SizedBox(height: 12),
                          const Text(
                              "Nenhuma oferta de venda no mercado ainda.",
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white54)),
                          const SizedBox(height: 4),
                          const Text(
                              "Seja o primeiro a vender, ou compre direto via PIX.",
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Colors.white38, fontSize: 12)),
                          const SizedBox(height: 20),
                          ElevatedButton.icon(
                            icon: const Icon(Icons.pix),
                            label: const Text("Comprar via PIX"),
                            style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.cyanAccent[400],
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 12)),
                            onPressed: () {
                              Navigator.of(context).push(MaterialPageRoute(
                                  builder: (ctx) => const BuyCoinsScreen()));
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                }

                final maxCoins = snapshot.data!.docs
                    .map((d) => SellOrder.fromFirestore(d).coinsToSell)
                    .fold<int>(1, (a, b) => a > b ? a : b);

                return ListView.builder(
                  itemCount: snapshot.data!.docs.length,
                  itemBuilder: (context, index) {
                    final order =
                        SellOrder.fromFirestore(snapshot.data!.docs[index]);
                    return _buildOrderItem(order, maxCoins);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderItem(SellOrder order, int maxCoinsInBook) {
    final totalValue = order.coinsToSell * order.pricePerCoin;
    final double depthPercentage =
        (order.coinsToSell / maxCoinsInBook).clamp(0.0, 1.0);

    final mine = order.sellerId == FirebaseAuth.instance.currentUser?.uid;
    return InkWell(
      onTap: () => _showPurchaseConfirmation(order),
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: depthPercentage,
              child: Container(
                height: 42,
                decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.15)),
              ),
            ),
          ),
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 8.0, vertical: 10.0),
            child: Row(
              children: [
                Expanded(
                    child: Row(children: [
                  Text(_currencyFormatter.format(order.pricePerCoin),
                      style: const TextStyle(
                          color: Colors.redAccent,
                          fontWeight: FontWeight.w600)),
                  if (mine) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                          color: Colors.cyanAccent.withAlpha(40),
                          borderRadius: BorderRadius.circular(6)),
                      child: const Text("sua",
                          style: TextStyle(
                              color: Colors.cyanAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.bold)),
                    ),
                  ],
                ])),
                Expanded(
                    child: Text(_coinFormatter.format(order.coinsToSell),
                        style: const TextStyle(color: Colors.white),
                        textAlign: TextAlign.center)),
                Expanded(
                    child: Text(_currencyFormatter.format(totalValue),
                        style: const TextStyle(color: Colors.white70),
                        textAlign: TextAlign.end)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        children: [
          Expanded(
            child: ElevatedButton(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content:
                        Text("Selecione uma ordem da lista para comprar.")));
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                padding: const EdgeInsets.symmetric(vertical: 16),
                textStyle:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              child: const Text("Comprar"),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (ctx) => const SellCoinsScreen()));
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                padding: const EdgeInsets.symmetric(vertical: 16),
                textStyle:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              child: const Text("Vender"),
            ),
          ),
        ],
      ),
    );
  }
}
