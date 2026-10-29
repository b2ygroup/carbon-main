// lib/screens/p2p_my_orders_screen.dart
//
// Acompanhamento do Trade P2P pelo próprio usuário:
//  - "Minhas ofertas": o que ele colocou à venda (e pode cancelar enquanto
//    estiver à venda), com a situação de cada uma;
//  - "Minhas compras": os pedidos de compra que ele fez, aguardando a
//    confirmação do pagamento pela equipe B2Y.
// Sem isso, a oferta "sumia" do mercado e ninguém sabia onde ela estava.

import 'package:carbon/services/wallet_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class P2PMyOrdersScreen extends StatefulWidget {
  /// 0 = Minhas ofertas, 1 = Minhas compras
  final int initialTab;
  const P2PMyOrdersScreen({super.key, this.initialTab = 0});

  @override
  State<P2PMyOrdersScreen> createState() => _P2PMyOrdersScreenState();
}

class _P2PMyOrdersScreenState extends State<P2PMyOrdersScreen> {
  final _coin = NumberFormat('#,##0', 'pt_BR');
  final _money = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  final _date = DateFormat('dd/MM/yyyy HH:mm');
  final _service = WalletService();
  final Set<String> _busy = {};
  String? _uid;

  @override
  void initState() {
    super.initState();
    _uid = FirebaseAuth.instance.currentUser?.uid;
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? Colors.redAccent : Colors.green,
    ));
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text(body, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Voltar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(action,
                  style: const TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _cancelOrder(String orderId, int coins) async {
    final ok = await _confirm(
        'Cancelar oferta',
        'As ${_coin.format(coins)} B2Y Coins voltam para o seu saldo disponível e a oferta sai do mercado.',
        'Cancelar oferta');
    if (!ok) return;
    setState(() => _busy.add(orderId));
    try {
      await _service.cancelSellOrder(orderId);
      _snack('Oferta cancelada. As coins foram liberadas.');
    } catch (e) {
      _snack(p2pErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(orderId));
    }
  }

  Future<void> _cancelPurchase(String pendingId) async {
    final ok = await _confirm(
        'Desistir da compra',
        'O pedido é cancelado e a oferta volta ao mercado para outros compradores. Se você já pagou o vendedor, fale com a equipe B2Y antes de desistir.',
        'Desistir');
    if (!ok) return;
    setState(() => _busy.add(pendingId));
    try {
      await _service.cancelP2PPurchase(pendingId);
      _snack('Pedido cancelado.');
    } catch (e) {
      _snack(p2pErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(pendingId));
    }
  }

  // ---------------------------------------------------------------- visual

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: color.withAlpha(34),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withAlpha(140)),
        ),
        child: Text(text,
            style: TextStyle(
                color: color, fontSize: 11.5, fontWeight: FontWeight.w600)),
      );

  Widget _card({
    required int coins,
    required double price,
    required Widget chip,
    required String explain,
    DateTime? when,
    String? extra,
    Widget? action,
  }) {
    return Card(
      color: const Color(0xFF1A1A1A),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('${_coin.format(coins)} B2Y Coins',
                      style: GoogleFonts.orbitron(
                          color: Colors.cyanAccent,
                          fontSize: 15,
                          fontWeight: FontWeight.bold)),
                ),
                chip,
              ],
            ),
            const SizedBox(height: 6),
            Text(
                '${_money.format(price)} por coin  ·  total ${_money.format(coins * price)}',
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
            if (when != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(_date.format(when),
                    style:
                        const TextStyle(color: Colors.white38, fontSize: 11.5)),
              ),
            const SizedBox(height: 8),
            Text(explain,
                style: const TextStyle(color: Colors.white60, fontSize: 12.5)),
            if (extra != null && extra.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(extra,
                    style: const TextStyle(
                        color: Colors.orangeAccent, fontSize: 12.5)),
              ),
            if (action != null) ...[const SizedBox(height: 10), action],
          ],
        ),
      ),
    );
  }

  Widget _empty(IconData icon, String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white24, size: 46),
              const SizedBox(height: 12),
              Text(text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white54)),
            ],
          ),
        ),
      );

  Widget _error(Object? e) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
              'Não foi possível carregar agora. Verifique a conexão e tente de novo.\n\n$e',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
        ),
      );

  Widget _cancelButton(String label, bool busy, VoidCallback onTap) => busy
      ? const Center(
          child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2)))
      : OutlinedButton.icon(
          onPressed: onTap,
          icon: const Icon(Icons.close, size: 18),
          label: Text(label),
          style: OutlinedButton.styleFrom(
              foregroundColor: Colors.redAccent,
              side: const BorderSide(color: Colors.redAccent)),
        );

  // ---------------------------------------------------------------- ofertas

  Widget _offers() {
    if (_uid == null) return _empty(Icons.lock_outline, 'Faça login.');
    return StreamBuilder<QuerySnapshot>(
      // Só igualdade: não depende de índice composto. A ordem é feita aqui.
      stream: FirebaseFirestore.instance
          .collection('sell_orders')
          .where('sellerId', isEqualTo: _uid)
          .snapshots(),
      builder: (context, snap) {
        if (snap.hasError) return _error(snap.error);
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = [...snap.data!.docs]..sort((a, b) {
            final ta = (a.data() as Map)['createdAt'];
            final tb = (b.data() as Map)['createdAt'];
            final ma = ta is Timestamp ? ta.millisecondsSinceEpoch : 0;
            final mb = tb is Timestamp ? tb.millisecondsSinceEpoch : 0;
            return mb.compareTo(ma);
          });
        if (docs.isEmpty) {
          return _empty(Icons.sell_outlined,
              'Você ainda não colocou coins à venda.\nVolte ao Trade e toque em Vender.');
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final d in docs) _offerCard(d.id, d.data() as Map<String, dynamic>),
          ],
        );
      },
    );
  }

  Widget _offerCard(String id, Map<String, dynamic> o) {
    final coins = (o['coinsToSell'] as num?)?.toInt() ?? 0;
    final price = (o['pricePerCoin'] as num?)?.toDouble() ?? 0;
    final when = (o['createdAt'] as Timestamp?)?.toDate();
    final status = o['status']?.toString() ?? '';
    switch (status) {
      case 'active':
        return _card(
          coins: coins,
          price: price,
          when: when,
          chip: _chip('À venda', Colors.cyanAccent),
          explain:
              'Sua oferta está visível no mercado. As coins ficam reservadas até alguém comprar ou você cancelar.',
          action: _cancelButton(
              'Cancelar oferta', _busy.contains(id), () => _cancelOrder(id, coins)),
        );
      case 'pending_purchase':
        return _card(
          coins: coins,
          price: price,
          when: when,
          chip: _chip('Comprador no aguardo', Colors.amber),
          explain:
              'Um comprador pediu esta oferta. Combine o pagamento em reais com ele; assim que a equipe B2Y confirmar o pagamento, as coins saem da sua carteira e a oferta é concluída.',
          extra: 'Enquanto isso a oferta não aparece no mercado nem pode ser cancelada.',
        );
      case 'completed':
        return _card(
          coins: coins,
          price: price,
          when: when,
          chip: _chip('Vendida', Colors.greenAccent),
          explain: 'Venda concluída. As coins foram transferidas para o comprador.',
        );
      case 'cancelled_by_seller':
        return _card(
          coins: coins,
          price: price,
          when: when,
          chip: _chip('Cancelada por você', Colors.white54),
          explain: 'As coins foram liberadas para o seu saldo.',
        );
      case 'cancelled_by_admin':
        return _card(
          coins: coins,
          price: price,
          when: when,
          chip: _chip('Cancelada pela B2Y', Colors.white54),
          explain: 'A equipe B2Y cancelou esta oferta e liberou as coins para o seu saldo.',
        );
      default:
        return _card(
          coins: coins,
          price: price,
          when: when,
          chip: _chip(status.isEmpty ? 'Indefinida' : status, Colors.white54),
          explain: 'Situação não reconhecida. Fale com o suporte se precisar.',
        );
    }
  }

  // ---------------------------------------------------------------- compras

  Widget _purchases() {
    if (_uid == null) return _empty(Icons.lock_outline, 'Faça login.');
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('pending_p2p_purchases')
          .where('buyerId', isEqualTo: _uid)
          .snapshots(),
      builder: (context, snap) {
        if (snap.hasError) return _error(snap.error);
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = [...snap.data!.docs]..sort((a, b) {
            final ta = (a.data() as Map)['createdAt'];
            final tb = (b.data() as Map)['createdAt'];
            final ma = ta is Timestamp ? ta.millisecondsSinceEpoch : 0;
            final mb = tb is Timestamp ? tb.millisecondsSinceEpoch : 0;
            return mb.compareTo(ma);
          });
        if (docs.isEmpty) {
          return _empty(Icons.shopping_bag_outlined,
              'Você ainda não pediu nenhuma compra.\nEscolha uma oferta no Trade.');
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final d in docs)
              _purchaseCard(d.id, d.data() as Map<String, dynamic>),
          ],
        );
      },
    );
  }

  Widget _purchaseCard(String id, Map<String, dynamic> p) {
    final coins = (p['coinsAmount'] as num?)?.toInt() ?? 0;
    final price = (p['pricePerCoin'] as num?)?.toDouble() ?? 0;
    final when = (p['createdAt'] as Timestamp?)?.toDate();
    final status = p['status']?.toString() ?? '';
    final seller = p['sellerName']?.toString();
    switch (status) {
      case 'pending_admin_approval':
        return _card(
          coins: coins,
          price: price,
          when: when,
          chip: _chip('Aguardando confirmação', Colors.amber),
          explain:
              '1. Combine e pague ${_money.format(coins * price)} ao vendedor${seller == null ? '' : ' ($seller)'}.\n'
              '2. A equipe B2Y confirma o pagamento.\n'
              '3. As $coins coins entram na sua carteira. Seu saldo só muda nessa etapa.',
          action: _cancelButton(
              'Desistir da compra', _busy.contains(id), () => _cancelPurchase(id)),
        );
      case 'completed':
        return _card(
          coins: coins,
          price: price,
          when: when,
          chip: _chip('Concluída', Colors.greenAccent),
          explain: 'Pagamento confirmado. As coins já estão na sua carteira.',
        );
      case 'rejected':
        return _card(
          coins: coins,
          price: price,
          when: when,
          chip: _chip('Não confirmada', Colors.redAccent),
          explain:
              'A equipe B2Y não confirmou o pagamento e a oferta voltou ao mercado.',
          extra: (p['rejectionReason']?.toString() ?? '').isEmpty
              ? null
              : 'Motivo: ${p['rejectionReason']}',
        );
      case 'cancelled_by_buyer':
        return _card(
          coins: coins,
          price: price,
          when: when,
          chip: _chip('Cancelada por você', Colors.white54),
          explain: 'Você desistiu e a oferta voltou ao mercado.',
        );
      case 'expired':
        return _card(
          coins: coins,
          price: price,
          when: when,
          chip: _chip('Expirada', Colors.white54),
          explain:
              'O pagamento não foi confirmado em 72 horas, então o pedido foi encerrado e a oferta voltou ao mercado. Seu saldo não mudou.',
        );
      default:
        return _card(
          coins: coins,
          price: price,
          when: when,
          chip: _chip(status.isEmpty ? 'Indefinida' : status, Colors.white54),
          explain: 'Situação não reconhecida. Fale com o suporte se precisar.',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab.clamp(0, 1),
      child: Scaffold(
        backgroundColor: const Color(0xFF121212),
        appBar: AppBar(
          backgroundColor: const Color(0xFF121212),
          elevation: 0,
          title: Text('Meus pedidos P2P',
              style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
          bottom: const TabBar(
            indicatorColor: Colors.cyanAccent,
            labelColor: Colors.cyanAccent,
            unselectedLabelColor: Colors.white54,
            tabs: [Tab(text: 'Minhas ofertas'), Tab(text: 'Minhas compras')],
          ),
        ),
        body: TabBarView(children: [_offers(), _purchases()]),
      ),
    );
  }
}
