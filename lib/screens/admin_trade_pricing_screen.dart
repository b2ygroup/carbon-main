// lib/screens/admin_trade_pricing_screen.dart
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

Map<String, dynamic> _asStringKeyedMapTP(dynamic value) {
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), v));
  }
  return {};
}

class AdminTradePricingScreen extends StatefulWidget {
  const AdminTradePricingScreen({super.key});

  @override
  State<AdminTradePricingScreen> createState() =>
      _AdminTradePricingScreenState();
}

class _TierInput {
  final TextEditingController minController;
  final TextEditingController maxController;
  final TextEditingController discountController;
  _TierInput(
      {required String min,
      required String max,
      required String discountPercent})
      : minController = TextEditingController(text: min),
        maxController = TextEditingController(text: max),
        discountController = TextEditingController(text: discountPercent);
}

class _AdminTradePricingScreenState extends State<AdminTradePricingScreen> {
  static const Color accentColor = Color(0xFFFFC107);
  final TextEditingController _baseController = TextEditingController();
  final List<_TierInput> _tiers = [];
  bool _isLoading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    try {
      final callable =
          FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('getTradePricingConfig');
      final response = await callable.call<Map<Object?, Object?>>({});
      final data = _asStringKeyedMapTP(response.data);
      _baseController.text =
          ((data['basePricePerCoin'] as num?)?.toDouble() ?? 0.25)
              .toStringAsFixed(2);
      final tiersData = (data['tiers'] as List?) ?? [];
      _tiers.clear();
      for (final t in tiersData) {
        final tierMap = _asStringKeyedMapTP(t);
        _tiers.add(_TierInput(
          min: '${tierMap['min'] ?? 0}',
          max: '${tierMap['max'] ?? 0}',
          discountPercent:
              (((tierMap['discount'] as num?)?.toDouble() ?? 0) * 100)
                  .toStringAsFixed(0),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao carregar: $e'),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _save() async {
    final base =
        double.tryParse(_baseController.text.trim().replaceAll(',', '.'));
    if (base == null || base <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Preço base inválido.'),
          backgroundColor: Colors.orangeAccent));
      return;
    }
    final tiers = <Map<String, dynamic>>[];
    for (final t in _tiers) {
      final min = int.tryParse(t.minController.text.trim());
      final max = int.tryParse(t.maxController.text.trim());
      final discountPercent = double.tryParse(
          t.discountController.text.trim().replaceAll(',', '.'));
      if (min == null || max == null || discountPercent == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Preencha todas as faixas corretamente.'),
            backgroundColor: Colors.orangeAccent));
        return;
      }
      tiers.add({'min': min, 'max': max, 'discount': discountPercent / 100});
    }

    setState(() => _isSaving = true);
    try {
      final callable =
          FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('updateTradePricingConfig');
      await callable.call<Map<Object?, Object?>>(
          {'basePricePerCoin': base, 'tiers': tiers});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Preços atualizados.'),
            backgroundColor: Colors.green));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao salvar: $e'),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      appBar: AppBar(
        title: Text('Preços do Trade',
            style: GoogleFonts.orbitron(color: accentColor)),
        backgroundColor: Colors.black,
        elevation: 0,
        iconTheme: const IconThemeData(color: accentColor),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: accentColor))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('Preço base por B2Y Coin (R\$)',
                    style: GoogleFonts.rajdhani(
                        color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 6),
                TextField(
                  controller: _baseController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Colors.grey[900],
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 24),
                Text('Faixas de desconto por volume (Compra Corporativa)',
                    style: GoogleFonts.rajdhani(
                        color: accentColor,
                        fontSize: 15,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                ..._tiers.map((tier) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: tier.minController,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                  labelText: 'Mín.',
                                  labelStyle: const TextStyle(
                                      color: Colors.white38, fontSize: 11),
                                  filled: true,
                                  fillColor: Colors.grey[900],
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8))),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: tier.maxController,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                  labelText: 'Máx.',
                                  labelStyle: const TextStyle(
                                      color: Colors.white38, fontSize: 11),
                                  filled: true,
                                  fillColor: Colors.grey[900],
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8))),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: tier.discountController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                  labelText: 'Desc. %',
                                  labelStyle: const TextStyle(
                                      color: Colors.white38, fontSize: 11),
                                  filled: true,
                                  fillColor: Colors.grey[900],
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8))),
                            ),
                          ),
                        ],
                      ),
                    )),
                const SizedBox(height: 20),
                _isSaving
                    ? const Center(
                        child: CircularProgressIndicator(color: accentColor))
                    : ElevatedButton(
                        onPressed: _save,
                        style: ElevatedButton.styleFrom(
                            backgroundColor: accentColor,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10))),
                        child: const Text('Salvar Preços'),
                      ),
              ],
            ),
    );
  }
}
