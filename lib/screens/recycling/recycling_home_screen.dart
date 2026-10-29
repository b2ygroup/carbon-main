// lib/screens/recycling/recycling_home_screen.dart
//
// Home do segmento Reciclagem: lista os registros de destinação do usuário
// (enviados para análise manual) e leva ao formulário de novo registro.

import 'package:carbon/screens/signup/recycling_registration_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class RecyclingHomeScreen extends StatelessWidget {
  const RecyclingHomeScreen({super.key});

  static const Color _amber = Color(0xFFFFC107);

  static const Map<String, String> _materialLabels = {
    'plastico': 'Plástico',
    'papel': 'Papel / Papelão',
    'metal': 'Metal',
    'vidro': 'Vidro',
    'organico': 'Orgânico / Compostável',
    'eletronico': 'Eletrônico',
    'misto': 'Misto',
  };

  Future<void> _openForm(BuildContext context, User user) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RecyclingRegistrationScreen(user: user)));
  }

  String _brDate(dynamic ts) {
    if (ts is! Timestamp) return '';
    final d = ts.toDate();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}';
  }

  Widget _statusChip(String status) {
    String label;
    Color color;
    switch (status) {
      case 'approved':
        label = 'Aprovado';
        color = Colors.greenAccent;
        break;
      case 'rejected':
        label = 'Recusado';
        color = Colors.redAccent;
        break;
      default:
        label = 'Em análise';
        color = _amber;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(36),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(120)),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }

  Widget _summary(List<Map<String, dynamic>> items) {
    int count(String s) => items.where((e) => e['status'] == s).length;
    Widget cell(String label, int value, Color color) => Expanded(
          child: Column(
            children: [
              Text('$value',
                  style: GoogleFonts.rajdhani(
                      fontSize: 26, fontWeight: FontWeight.bold, color: color)),
              Text(label,
                  style: const TextStyle(color: Colors.white60, fontSize: 12)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1C27),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          cell('Enviados', items.length, Colors.white),
          cell('Em análise', count('pending_review'), _amber),
          cell('Aprovados', count('approved'), Colors.greenAccent),
        ],
      ),
    );
  }

  Widget _item(Map<String, dynamic> e) {
    final material =
        _materialLabels[e['materialType']] ?? (e['materialType'] ?? '').toString();
    final qty = (e['quantityApprox'] ?? '').toString();
    final desc = (e['materialDescription'] ?? '').toString();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1C27),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2, right: 12),
            child: Icon(Icons.recycling, color: _amber),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(qty.isEmpty ? material : '$material · $qty kg',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600)),
                if (desc.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(desc,
                        style: const TextStyle(
                            color: Colors.white60, fontSize: 13)),
                  ),
                if ((e['reviewNote'] ?? '').toString().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Equipe: ${e['reviewNote']}',
                        style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12.5,
                            fontStyle: FontStyle.italic)),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_brDate(e['createdAt']),
                      style: const TextStyle(
                          color: Colors.white38, fontSize: 12)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _statusChip((e['status'] ?? 'pending_review').toString()),
        ],
      ),
    );
  }

  Widget _empty() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1C27),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          const Icon(Icons.recycling, color: _amber, size: 44),
          const SizedBox(height: 12),
          Text('Nenhum registro ainda',
              style: GoogleFonts.rajdhani(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
            'Envie o comprovante de destinação (MTR, CDF ou nota fiscal) do material que você encaminhou para reciclagem. Nossa equipe confere o documento e atualiza o status do registro.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const Scaffold(
        body: Center(child: Text('Faça login para continuar.')),
      );
    }

    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Reciclagem',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.grey[900],
        automaticallyImplyLeading: false,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(context, user),
        backgroundColor: _amber,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.add),
        label: const Text('Novo registro',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('recycling_registrations')
            .where('userId', isEqualTo: user.uid)
            .snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Não foi possível carregar seus registros. Verifique a conexão e tente de novo.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator(color: _amber));
          }

          final items = snap.data!.docs.map((d) => d.data()).toList()
            ..sort((a, b) {
              final ta = a['createdAt'];
              final tb = b['createdAt'];
              final ma = ta is Timestamp ? ta.millisecondsSinceEpoch : 1 << 50;
              final mb = tb is Timestamp ? tb.millisecondsSinceEpoch : 1 << 50;
              return mb.compareTo(ma);
            });

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (items.isEmpty) _empty() else _summary(items),
              ...items.map(_item),
            ],
          );
        },
      ),
    );
  }
}
