// Compensação de CO₂ da frota com B2Y Coin, direto do cockpit.
//
// Fluxo: o gestor vê quanto falta compensar no período, quanto tem de saldo,
// escolhe o valor (atalhos "tudo" e "o que o saldo cobre") e confirma. Se o
// saldo não cobre, o caminho para comprar moedas está a um toque.
// 1 B2Y Coin = 1 kg de CO₂ — crédito de uso interno, não compensação certificada.

import 'package:carbon/config/store_build.dart';
import 'package:carbon/screens/buy_coins_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Abre a folha de compensação. Retorna `true` se o gestor compensou algo.
Future<bool> showFleetOffsetSheet(
  BuildContext context, {
  required double pendingKg,
  required String periodLabel,
}) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF1C1B27),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: _FleetOffsetSheet(pendingKg: pendingKg, periodLabel: periodLabel),
    ),
  );
  return done == true;
}

class _FleetOffsetSheet extends StatefulWidget {
  final double pendingKg;
  final String periodLabel;
  const _FleetOffsetSheet({required this.pendingKg, required this.periodLabel});

  @override
  State<_FleetOffsetSheet> createState() => _FleetOffsetSheetState();
}

class _FleetOffsetSheetState extends State<_FleetOffsetSheet> {
  final _ctrl = TextEditingController();
  double? _balance;
  bool _loadingBalance = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadBalance();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String _fmt(double v) =>
      v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2).replaceAll('.', ',');

  double? get _amount {
    final t = _ctrl.text.trim().replaceAll(',', '.');
    final v = double.tryParse(t);
    if (v == null || v <= 0) return null;
    return v;
  }

  Future<void> _loadBalance() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      final snap =
          await FirebaseFirestore.instance.collection('wallets').doc(uid).get();
      final d = snap.data();
      final total = (d?['balance'] as num?)?.toDouble() ?? 0;
      final locked = (d?['locked_balance'] as num?)?.toDouble() ?? 0;
      if (!mounted) return;
      final free = (total - locked).clamp(0, double.infinity).toDouble();
      setState(() {
        _balance = free;
        _loadingBalance = false;
        // Sugestão inicial: o que falta, limitado ao saldo (se tiver saldo).
        final suggestion = widget.pendingKg > 0
            ? (free > 0 && free < widget.pendingKg ? free : widget.pendingKg)
            : free;
        if (suggestion > 0) _ctrl.text = _fmt(suggestion.floorToDouble());
      });
    } catch (_) {
      if (mounted) setState(() => _loadingBalance = false);
    }
  }

  Future<void> _confirm() async {
    final amount = _amount;
    if (amount == null) {
      setState(() => _error = 'Informe quantos kg de CO₂ quer compensar.');
      return;
    }
    if (_balance != null && amount > _balance! + 0.0001) {
      setState(() => _error =
          'Seu saldo é de ${_fmt(_balance!)} B2Y Coins — menos que $amount.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('compensateCo2WithCoins')
          .call<dynamic>({'co2ToOffset': amount});
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.code == 'failed-precondition'
            ? 'Saldo de B2Y Coins insuficiente.'
            : (e.message ?? 'Não foi possível compensar agora. Tente de novo.');
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Sem conexão. Confira a internet e tente de novo.';
      });
    }
  }

  Future<void> _buyCoins() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const BuyCoinsScreen()));
    if (mounted) {
      setState(() => _loadingBalance = true);
      _loadBalance();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = widget.pendingKg;
    final balance = _balance;
    final amount = _amount;
    final missing = (balance != null && amount != null && amount > balance)
        ? amount - balance
        : 0.0;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Row(children: [
              Icon(Icons.park_outlined, color: Colors.tealAccent),
              SizedBox(width: 8),
              Text('Compensar emissões da frota',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 14),
            _infoRow(
              'Falta compensar (${widget.periodLabel})',
              pending > 0 ? '${_fmt(pending)} kg CO₂' : 'Nada pendente',
            ),
            _infoRow(
              'Seu saldo',
              _loadingBalance
                  ? 'carregando…'
                  : balance == null
                      ? 'indisponível'
                      : '${_fmt(balance)} B2Y Coins',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              enabled: !_busy,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              onChanged: (_) => setState(() => _error = null),
              style: const TextStyle(color: Colors.white, fontSize: 18),
              decoration: InputDecoration(
                labelText: 'Quanto compensar (kg de CO₂)',
                helperText: '1 B2Y Coin = 1 kg de CO₂',
                helperStyle: const TextStyle(color: Colors.white38),
                labelStyle: const TextStyle(color: Colors.white60),
                suffixText: 'kg',
                filled: true,
                fillColor: Colors.white.withAlpha(10),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              if (pending > 0)
                ActionChip(
                  label: Text('Tudo (${_fmt(pending.ceilToDouble())})'),
                  onPressed: _busy
                      ? null
                      : () => setState(
                          () => _ctrl.text = _fmt(pending.ceilToDouble())),
                ),
              if (balance != null && balance >= 1)
                ActionChip(
                  label: Text('Todo o saldo (${_fmt(balance.floorToDouble())})'),
                  onPressed: _busy
                      ? null
                      : () => setState(
                          () => _ctrl.text = _fmt(balance.floorToDouble())),
                ),
            ]),
            if (missing > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.withAlpha(25),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Faltam ${_fmt(missing)} B2Y Coins para esse valor. '
                  'Reduza o valor ou compre mais moedas.',
                  style: const TextStyle(color: Colors.amber, height: 1.35),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton.icon(
                onPressed: (_busy || _loadingBalance || missing > 0 || amount == null)
                    ? null
                    : _confirm,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check_circle_outline),
                label: Text(amount == null
                    ? 'Compensar'
                    : 'Compensar ${_fmt(amount)} kg com ${_fmt(amount)} B2Y Coins'),
              ),
            ),
            if (!kStoreBuild && !_loadingBalance && (balance == null || balance < 1 || missing > 0)) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _buyCoins,
                  icon: const Icon(Icons.add_card),
                  label: const Text('Comprar B2Y Coins'),
                ),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'B2Y Coin é um crédito de uso interno da plataforma e não é compensação '
              'certificada. A B2Y Carbon não é certificadora nem auditora.',
              style: TextStyle(color: Colors.white38, fontSize: 11.5, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
                child: Text(k, style: const TextStyle(color: Colors.white60))),
            const SizedBox(width: 8),
            Text(v,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w600)),
          ],
        ),
      );
}
