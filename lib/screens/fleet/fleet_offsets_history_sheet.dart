// Histórico de compensações da empresa (B2Y Coin), aberto ao tocar em
// "Compensado". Mostra o total, o que ainda falta e cada compensação feita.

import 'package:carbon/services/company_totals_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

Future<void> showOffsetsHistorySheet(
  BuildContext context, {
  required CompanyTotals totals,
  VoidCallback? onOffset,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF1C1B27),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.62,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      builder: (_, scroll) => _OffsetsHistory(
        totals: totals,
        scroll: scroll,
        onOffset: onOffset == null
            ? null
            : () {
                Navigator.of(ctx).pop();
                onOffset();
              },
      ),
    ),
  );
}

class _OffsetsHistory extends StatelessWidget {
  final CompanyTotals totals;
  final ScrollController scroll;
  final VoidCallback? onOffset;
  const _OffsetsHistory(
      {required this.totals, required this.scroll, this.onOffset});

  String _kg(num v) =>
      '${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2).replaceAll('.', ',')} kg';

  String _date(dynamic v) {
    DateTime? d;
    if (v is Timestamp) d = v.toDate();
    if (v is DateTime) d = v;
    if (d == null) return '—';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final open = totals.toOffsetKg;
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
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
        const Text('Compensações da empresa',
            style: TextStyle(
                color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Row(
          children: [
            _stat('Emitido (aprovado)', _kg(totals.co2Kg), Colors.orangeAccent),
            const SizedBox(width: 10),
            _stat('Compensado', _kg(totals.offsetKg), Colors.tealAccent),
            const SizedBox(width: 10),
            _stat('Falta compensar', _kg(open),
                open > 0.01 ? Colors.redAccent : Colors.greenAccent),
          ],
        ),
        if (onOffset != null && open > 0.01) ...[
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: onOffset,
            icon: const Icon(Icons.park_outlined),
            label: Text('Compensar ${_kg(open)}'),
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.tealAccent[400],
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 12)),
          ),
        ],
        const SizedBox(height: 18),
        const Text('Histórico',
            style: TextStyle(
                color: Colors.white70,
                fontSize: 13,
                fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        if (totals.offsets.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Nenhuma compensação feita ainda. Só as viagens aprovadas pelo gestor entram no “a compensar”.',
              style: TextStyle(color: Colors.white54, height: 1.4),
            ),
          )
        else
          for (final o in totals.offsets)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.shield_outlined, color: Colors.tealAccent),
              title: Text(_kg((o['offsetAmountKg'] as num?) ?? 0),
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w600)),
              subtitle: Text(
                  '${_date(o['createdAt'])} · ${(o['method'] ?? 'b2y_coins') == 'b2y_coins' ? 'B2Y Coin' : o['method']}',
                  style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ),
      ],
    );
  }

  Widget _stat(String label, String value, Color color) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withAlpha(24),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withAlpha(90)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: const TextStyle(color: Colors.white60, fontSize: 11)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value,
                    style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.bold,
                        fontSize: 15)),
              ),
            ],
          ),
        ),
      );
}
