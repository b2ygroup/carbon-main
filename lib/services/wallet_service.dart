// lib/services/wallet_service.dart
//
// Toda escrita de saldo passa por Cloud Functions agora — o cliente nunca
// grava balance/locked_balance direto no Firestore. As regras de segurança
// bloqueiam essa escrita para qualquer um que não seja o Admin SDK.
import 'package:carbon/models/product_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

/// Mensagem em português para mostrar ao usuário quando uma chamada do Trade falha.
String p2pErrorMessage(Object e) {
  if (e is FirebaseFunctionsException) {
    final m = (e.message ?? '').trim();
    if (m.isNotEmpty && m != 'INTERNAL') return m;
    switch (e.code) {
      case 'unavailable':
      case 'deadline-exceeded':
        return 'Sem conexão com o servidor. Tente novamente em instantes.';
      case 'unauthenticated':
        return 'Sua sessão expirou. Faça login novamente.';
      case 'permission-denied':
        return 'Você não tem permissão para esta ação.';
      case 'not-found':
        return 'Esta função ainda não está disponível. Atualize o app.';
    }
  }
  return 'Não foi possível concluir agora. Tente novamente.';
}

class WalletService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseFunctions _functions =
      FirebaseFunctions.instanceFor(region: 'southamerica-east1');

  /// Inicializa a carteira para um novo usuário com saldos zerados.
  Future<void> initializeWallet(String userId) async {
    final callable = _functions.httpsCallable('initializeWallet');
    await callable.call<Map<String, dynamic>>({'userId': userId});
  }

  /// Retorna um Stream com o saldo total da carteira do usuário.
  Stream<double> getWalletBalanceStream(String userId) {
    return _db.collection('wallets').doc(userId).snapshots().map((snapshot) {
      if (snapshot.exists && snapshot.data()!.containsKey('balance')) {
        return (snapshot.data()!['balance'] as num).toDouble();
      }
      return 0.0;
    }).handleError((error) {
      debugPrint("Erro ao ouvir saldo da carteira: $error");
      return 0.0;
    });
  }

  /// Retorna um Stream com o saldo DISPONÍVEL (Total - Bloqueado).
  Stream<double> getAvailableWalletBalanceStream(String userId) {
    return _db.collection('wallets').doc(userId).snapshots().map((snapshot) {
      if (snapshot.exists) {
        final data = snapshot.data()!;
        final totalBalance = (data['balance'] as num?)?.toDouble() ?? 0.0;
        final lockedBalance =
            (data['locked_balance'] as num?)?.toDouble() ?? 0.0;
        return totalBalance - lockedBalance;
      }
      return 0.0;
    }).handleError((error) {
      debugPrint("Erro ao ouvir saldo disponível da carteira: $error");
      return 0.0;
    });
  }

  // ⚠️ PENDENTE: crédito de coin por viagem ainda não passa por Cloud
  // Function — é a próxima peça (precisa recalcular o CO2 no servidor a
  // partir do trip_provider.dart antes de creditar, pra não confiar no
  // valor que o próprio celular calculou).

  /// Tenta compensar uma quantidade de CO₂ usando o saldo de B2Y Coins do usuário.
  Future<bool> compensateWithCoins({
    required String userId,
    required double co2ToOffset,
    String? tripId,
  }) async {
    try {
      final callable = _functions.httpsCallable('compensateCo2WithCoins');
      await callable.call<Map<String, dynamic>>({
        'co2ToOffset': co2ToOffset,
        if (tripId != null) 'tripId': tripId,
      });
      return true;
    } catch (e) {
      debugPrint("Erro ao compensar com B2Y Coins: $e");
      return false;
    }
  }

  /// Executa a compra de um produto usando B2Y Coins.
  Future<String> executePurchase({
    required String userId,
    required Product product,
  }) async {
    try {
      final callable = _functions.httpsCallable('purchaseProduct');
      await callable.call<Map<String, dynamic>>({'productId': product.id});
      return "success";
    } on FirebaseFunctionsException catch (e) {
      return e.message ?? e.code;
    } catch (e) {
      debugPrint("Erro ao executar compra com moedas: $e");
      return e.toString();
    }
  }

  /// Cria uma ordem de venda no mercado P2P — bloqueia o saldo e cria a
  /// ordem numa única operação atômica no servidor.
  Future<String?> createSellOrder({
    required int coinsToSell,
    required double pricePerCoin,
  }) async {
    final callable = _functions.httpsCallable('createSellOrder');
    final result = await callable.call<Map<String, dynamic>>({
      'coinsToSell': coinsToSell,
      'pricePerCoin': pricePerCoin,
    });
    return result.data['orderId'] as String?;
  }

  /// Pede a compra de uma oferta no mercado P2P. Não move coins: cria um
  /// pedido que a equipe B2Y confirma depois do pagamento.
  Future<void> requestP2PPurchase(String orderId) async {
    final callable = _functions.httpsCallable('requestP2PPurchase');
    await callable.call<Map<String, dynamic>>({'orderId': orderId});
  }

  /// O vendedor cancela a própria oferta (enquanto à venda) e libera as coins.
  Future<void> cancelSellOrder(String orderId) async {
    final callable = _functions.httpsCallable('cancelSellOrder');
    await callable.call<Map<String, dynamic>>({'orderId': orderId});
  }

  /// O comprador desiste do pedido antes da confirmação; a oferta volta ao mercado.
  Future<void> cancelP2PPurchase(String pendingId) async {
    final callable = _functions.httpsCallable('cancelP2PPurchase');
    await callable.call<Map<String, dynamic>>({'pendingId': pendingId});
  }

  /// Chama uma Cloud Function para criar uma sessão de checkout do Stripe.
  Future<String> purchaseProductWithStripe({required String priceId}) async {
    final callable = _functions.httpsCallable('createStripeProductCheckout');
    final HttpsCallableResult<Map<String, dynamic>> result;
    try {
      result = await callable.call<Map<String, dynamic>>({'priceId': priceId});
    } on FirebaseFunctionsException catch (e) {
      // A função de checkout de produtos ainda não existe no servidor.
      if (e.code == 'not-found' || e.code == 'unimplemented') {
        throw Exception(
            'O pagamento deste produto por cartão ainda não está disponível. Tente novamente em breve.');
      }
      throw Exception(e.message ?? 'Não foi possível iniciar o pagamento.');
    }

    if (result.data['url'] != null) {
      return result.data['url'];
    } else {
      throw Exception(
          result.data['error'] ?? 'Não foi possível obter a URL de pagamento.');
    }
  }
}
