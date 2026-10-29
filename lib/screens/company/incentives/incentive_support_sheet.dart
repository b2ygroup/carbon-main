// lib/screens/company/incentives/incentive_support_sheet.dart
//
// Pedido de apoio/diagnóstico à B2Y. Exige consentimento (LGPD) e deixa claro
// que não é contratação nem promessa de benefício.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'incentives_common.dart';

/// Retorna true se o pedido foi enviado.
Future<bool> showIncentiveSupportSheet(
  BuildContext context, {
  required List<Map<String, dynamic>> incentives,
  required List<String> preselected,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kIncCard,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: _SupportSheet(incentives: incentives, preselected: preselected),
    ),
  );
  return ok == true;
}

class _SupportSheet extends StatefulWidget {
  final List<Map<String, dynamic>> incentives;
  final List<String> preselected;
  const _SupportSheet({required this.incentives, required this.preselected});

  @override
  State<_SupportSheet> createState() => _SupportSheetState();
}

class _SupportSheetState extends State<_SupportSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _msg = TextEditingController();
  late final Set<String> _ids = {...widget.preselected};
  bool _consent = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _prefill();
  }

  Future<void> _prefill() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      final d = (await FirebaseFirestore.instance.collection('users').doc(uid).get()).data();
      final phone = (d?['phone'] ?? '').toString();
      if (mounted && _phone.text.isEmpty && phone.isNotEmpty) _phone.text = phone;
    } catch (_) {}
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _msg.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_ids.isEmpty) {
      setState(() => _error = 'Escolha ao menos um tema.');
      return;
    }
    if (_name.text.trim().length < 2) {
      setState(() => _error = 'Informe o nome de quem vai conversar com a B2Y.');
      return;
    }
    if (_phone.text.replaceAll(RegExp(r'\D'), '').length < 10) {
      setState(() => _error = 'Informe um telefone com DDD.');
      return;
    }
    if (!_consent) {
      setState(() => _error = 'Marque a autorização para enviar o pedido.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await incCall('requestIncentiveSupport', {
        'incentiveIds': _ids.toList(),
        'contactName': _name.text.trim(),
        'phone': _phone.text.trim(),
        'message': _msg.text.trim(),
        'consent': true,
      });
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = incError(e);
      });
    }
  }

  InputDecoration _deco(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white60),
        filled: true,
        fillColor: Colors.white.withAlpha(10),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );

  @override
  Widget build(BuildContext context) {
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
                    color: Colors.white24, borderRadius: BorderRadius.circular(4)),
              ),
            ),
            const SizedBox(height: 14),
            const Text('Pedir apoio da B2Y',
                style: TextStyle(
                    color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text(
              'A B2Y responde com uma conversa de diagnóstico sobre os temas escolhidos, '
              'sugerindo checar o caso com seu contador. Não é contratação, nem promessa de benefício.',
              style: TextStyle(color: Colors.white60, height: 1.4, fontSize: 13),
            ),
            const SizedBox(height: 14),
            const Text('Temas de interesse',
                style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final i in widget.incentives)
                  FilterChip(
                    label: Text((i['title'] ?? '').toString().split(' — ').first,
                        style: TextStyle(
                            color: _ids.contains(i['id']) ? Colors.black : Colors.white70,
                            fontSize: 12.5)),
                    selected: _ids.contains(i['id']),
                    selectedColor: kIncPrimary,
                    checkmarkColor: Colors.black,
                    backgroundColor: Colors.white.withAlpha(12),
                    onSelected: _busy
                        ? null
                        : (v) => setState(() {
                              final id = i['id'].toString();
                              if (v) {
                                _ids.add(id);
                              } else {
                                _ids.remove(id);
                              }
                            }),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _name,
              enabled: !_busy,
              textCapitalization: TextCapitalization.words,
              style: const TextStyle(color: Colors.white),
              decoration: _deco('Nome de contato*'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phone,
              enabled: !_busy,
              keyboardType: TextInputType.phone,
              style: const TextStyle(color: Colors.white),
              decoration: _deco('Telefone / WhatsApp com DDD*'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _msg,
              enabled: !_busy,
              maxLines: 3,
              maxLength: 600,
              style: const TextStyle(color: Colors.white),
              decoration: _deco('Quer contar algo sobre a sua operação? (opcional)'),
            ),
            CheckboxListTile(
              value: _consent,
              onChanged: _busy ? null : (v) => setState(() => _consent = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              activeColor: kIncPrimary,
              title: const Text(
                'Autorizo a B2Y a receber estes dados e as respostas do meu diagnóstico (regime, porte, estado e atividades) para entrar em contato sobre o pedido.',
                style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.4),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 4),
              Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton.icon(
                onPressed: _busy ? null : _send,
                style: FilledButton.styleFrom(
                    backgroundColor: kIncPrimary, foregroundColor: Colors.black),
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send_outlined),
                label: const Text('Enviar pedido'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
