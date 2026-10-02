// lib/screens/buy_coins_screen.dart (PIX manual — Stripe volta quando o Blaze estiver ativo)

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:carbon/widgets/manual_pix_dialog.dart';

// Chave PIX real da conta que recebe os pagamentos — CPF pessoal por
// enquanto; trocar aqui se/quando migrar pra chave PIX de CNPJ.
const String kPixKey = '334.021.198-11';

// Preço por B2Y Coin usado só no campo de "valor personalizado" abaixo —
// escolhido pra ficar próximo do preço efetivo dos pacotes Bronze/Prata.
// AJUSTE AQUI se quiser outro valor; é a única linha que precisa mudar.
const double kPricePerCoin = 0.05;
const double kMinimumCustomPurchaseBRL = 5.0;

class CoinPackage {
  final String id;
  final String name;
  final String description;
  final String priceDisplay;
  final double priceReal;
  final int coins;
  final IconData icon;

  CoinPackage({
    required this.id,
    required this.name,
    required this.description,
    required this.priceDisplay,
    required this.priceReal,
    required this.coins,
    this.icon = Icons.monetization_on,
  });
}

class BuyCoinsScreen extends StatefulWidget {
  const BuyCoinsScreen({super.key});

  @override
  State<BuyCoinsScreen> createState() => _BuyCoinsScreenState();
}

class _BuyCoinsScreenState extends State<BuyCoinsScreen> {
  final List<CoinPackage> _packages = [
    CoinPackage(
      id: 'bronze',
      name: 'Pacote Bronze',
      description: '100 moedas',
      priceDisplay: 'R\$ 4,99',
      priceReal: 4.99,
      coins: 100,
    ),
    CoinPackage(
      id: 'prata',
      name: 'Pacote Prata',
      description: '200 moedas',
      priceDisplay: 'R\$ 8,99',
      priceReal: 8.99,
      coins: 200,
    ),
    CoinPackage(
      id: 'ouro',
      name: 'Pacote Ouro',
      description: '300 moedas',
      priceDisplay: 'R\$ 17,99',
      priceReal: 17.99,
      coins: 300,
    ),
  ];

  String? _loadingPackageId;
  bool _isSubmittingCustom = false;

  // Campos do valor personalizado — dois controllers ligados, editar um
  // recalcula o outro automaticamente. A flag evita loop entre os dois
  // listeners quando um está atualizando o texto do outro.
  final TextEditingController _brlController = TextEditingController();
  final TextEditingController _coinsController = TextEditingController();
  bool _isSyncingCustomFields = false;
  double? _customBrlValue;

  @override
  void dispose() {
    _brlController.dispose();
    _coinsController.dispose();
    super.dispose();
  }

  /// Gera um código curto e digitável a partir do ID único que o próprio
  /// Firestore já cria pra cada pedido — não precisa de gerador separado,
  /// e o admin consegue achar o pedido exato buscando por esse código.
  String _referenceCodeFromDocId(String docId) {
    final tail = docId.length >= 6 ? docId.substring(docId.length - 6) : docId;
    return 'B2Y-${tail.toUpperCase()}';
  }

  Future<void> _showReferenceCodeDialog(String referenceCode) async {
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1c1c1e),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.tag, color: Colors.cyanAccent),
            const SizedBox(width: 10),
            Text(
              'Seu código de referência',
              style: GoogleFonts.orbitron(color: Colors.white, fontSize: 15),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Cole esse código na descrição/mensagem do PIX — é assim que confirmamos que o pagamento é seu, sem erro.',
              style: GoogleFonts.poppins(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Colors.cyanAccent.withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                referenceCode,
                textAlign: TextAlign.center,
                style: GoogleFonts.orbitron(
                  color: Colors.cyanAccent,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copiar código'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: referenceCode));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Código copiado.'),
                    backgroundColor: Colors.green,
                    duration: Duration(seconds: 1),
                  ),
                );
              },
              style: TextButton.styleFrom(foregroundColor: Colors.white70),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.cyanAccent[400],
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Entendi, continuar'),
          ),
        ],
      ),
    );
  }

  /// Fluxo único de compra — usado tanto pelos pacotes fixos quanto pelo
  /// valor personalizado. Gera o ID do documento no cliente antes de
  /// escrever (sem chamada ao servidor ainda), calcula o código de
  /// referência, e grava tudo junto num único .set() — a regra de
  /// segurança do Firestore trata isso como "criar" (permitido), nunca
  /// como "atualizar" (bloqueado de propósito contra fraude).
  Future<void> _submitPurchaseRequest({
    required String packageId,
    required String packageName,
    required int coins,
    required double priceReal,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Você precisa estar logado para comprar.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    try {
      final docRef = FirebaseFirestore.instance
          .collection('pix_purchase_requests')
          .doc();
      final referenceCode = _referenceCodeFromDocId(docRef.id);

      await docRef.set({
        'userId': user.uid,
        'packageId': packageId,
        'packageName': packageName,
        'coinsRequested': coins,
        'amountBRL': priceReal,
        'status': 'pendente',
        'createdAt': FieldValue.serverTimestamp(),
        'referenceCode': referenceCode,
      });

      if (mounted) {
        await _showReferenceCodeDialog(referenceCode);
      }

      if (mounted) {
        showManualPixDialog(
          context,
          amount: priceReal,
          pixKey: kPixKey,
          referenceCode: referenceCode,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro ao registrar pedido: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _initiatePurchase(CoinPackage package) async {
    setState(() => _loadingPackageId = package.id);
    await _submitPurchaseRequest(
      packageId: package.id,
      packageName: package.name,
      coins: package.coins,
      priceReal: package.priceReal,
    );
    if (mounted) setState(() => _loadingPackageId = null);
  }

  Future<void> _initiateCustomPurchase() async {
    final brl = _customBrlValue;
    if (brl == null || brl < kMinimumCustomPurchaseBRL) return;
    final coins = (brl / kPricePerCoin).round();

    setState(() => _isSubmittingCustom = true);
    await _submitPurchaseRequest(
      packageId: 'personalizado',
      packageName: 'Valor Personalizado',
      coins: coins,
      priceReal: brl,
    );
    if (mounted) {
      setState(() => _isSubmittingCustom = false);
      _brlController.clear();
      _coinsController.clear();
    }
  }

  void _onBrlFieldChanged(String value) {
    if (_isSyncingCustomFields) return;
    _isSyncingCustomFields = true;
    final brl = double.tryParse(value.replaceAll(',', '.'));
    setState(() {
      _customBrlValue = brl;
      if (brl != null && brl > 0) {
        final coins = (brl / kPricePerCoin).round();
        _coinsController.text = coins.toString();
      } else {
        _coinsController.clear();
      }
    });
    _isSyncingCustomFields = false;
  }

  void _onCoinsFieldChanged(String value) {
    if (_isSyncingCustomFields) return;
    _isSyncingCustomFields = true;
    final coins = int.tryParse(value);
    setState(() {
      if (coins != null && coins > 0) {
        final brl = coins * kPricePerCoin;
        _customBrlValue = brl;
        _brlController.text = brl.toStringAsFixed(2).replaceAll('.', ',');
      } else {
        _customBrlValue = null;
        _brlController.clear();
      }
    });
    _isSyncingCustomFields = false;
  }

  Widget _buildCustomAmountSection() {
    final bool canSubmit =
        !_isSubmittingCustom &&
        _customBrlValue != null &&
        _customBrlValue! >= kMinimumCustomPurchaseBRL;
    final bool belowMinimum =
        _customBrlValue != null && _customBrlValue! < kMinimumCustomPurchaseBRL;

    return Card(
      color: Colors.grey[850],
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.tune, color: Colors.cyanAccent, size: 20),
                const SizedBox(width: 8),
                Text(
                  'Ou escolha o valor exato',
                  style: GoogleFonts.rajdhani(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '1 B2Y Coin = R\$ ${kPricePerCoin.toStringAsFixed(2).replaceAll('.', ',')}',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _brlController,
                    onChanged: _onBrlFieldChanged,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Valor em R\$',
                      labelStyle: const TextStyle(color: Colors.white54),
                      prefixIcon: const Icon(
                        Icons.payments_outlined,
                        color: Colors.white54,
                        size: 20,
                      ),
                      filled: true,
                      fillColor: Colors.black.withValues(alpha: 0.25),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(Icons.sync_alt, color: Colors.white38, size: 20),
                ),
                Expanded(
                  child: TextField(
                    controller: _coinsController,
                    onChanged: _onCoinsFieldChanged,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'B2Y Coins',
                      labelStyle: const TextStyle(color: Colors.white54),
                      prefixIcon: const Icon(
                        Icons.monetization_on_outlined,
                        color: Colors.amber,
                        size: 20,
                      ),
                      filled: true,
                      fillColor: Colors.black.withValues(alpha: 0.25),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (belowMinimum) ...[
              const SizedBox(height: 8),
              Text(
                'Valor mínimo: R\$ ${kMinimumCustomPurchaseBRL.toStringAsFixed(2).replaceAll('.', ',')}',
                style: const TextStyle(
                  color: Colors.orangeAccent,
                  fontSize: 12,
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                icon: _isSubmittingCustom
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black54,
                        ),
                      )
                    : const Icon(Icons.pix),
                label: Text(
                  _isSubmittingCustom
                      ? 'Registrando...'
                      : 'Comprar Valor Personalizado',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.cyanAccent[400],
                  foregroundColor: Colors.black,
                  disabledBackgroundColor: Colors.grey[700],
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: canSubmit ? _initiateCustomPurchase : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Comprar B2Y Coins',
          style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFF1A1A1A),
        elevation: 0,
      ),
      backgroundColor: const Color(0xFF1c1c1e),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          Text(
            'Pacotes prontos',
            style: GoogleFonts.rajdhani(
              color: Colors.white54,
              fontSize: 12,
              letterSpacing: 1,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          ..._packages.map((package) {
            final isLoading = _loadingPackageId == package.id;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                color: Colors.grey[850],
                elevation: 2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: isLoading ? null : () => _initiatePurchase(package),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 20.0,
                    ),
                    child: Row(
                      children: [
                        Icon(package.icon, color: Colors.amber, size: 32),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                package.name,
                                style: GoogleFonts.poppins(
                                  textStyle: theme.textTheme.titleMedium,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                package.description,
                                style: GoogleFonts.poppins(
                                  textStyle: theme.textTheme.bodySmall,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 300),
                          child: isLoading
                              ? const SpinKitFadingCircle(
                                  key: ValueKey('loader'),
                                  color: Colors.cyan,
                                  size: 28,
                                )
                              : Chip(
                                  key: const ValueKey('price'),
                                  label: Text(
                                    package.priceDisplay,
                                    style: GoogleFonts.orbitron(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  backgroundColor: Colors.cyan[700],
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 8),
          _buildCustomAmountSection(),
        ],
      ),
    );
  }
}
