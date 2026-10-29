// lib/screens/fleet/fleet_format.dart
//
// Formatação e conversão de dados usados nas telas da frota.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class FleetFmt {
  static final NumberFormat _n1 = NumberFormat('#,##0.0', 'pt_BR');
  static final NumberFormat _n0 = NumberFormat('#,##0', 'pt_BR');
  static final NumberFormat _n2 = NumberFormat('#,##0.00', 'pt_BR');
  static final DateFormat _dm = DateFormat('dd/MM');
  static final DateFormat _hm = DateFormat('HH:mm');
  static final DateFormat _dmhm = DateFormat('dd/MM HH:mm');
  static final DateFormat _dmy = DateFormat('dd/MM/yyyy');

  static String km(num? v) => '${_n1.format(v ?? 0)} km';
  static String int0(num? v) => _n0.format(v ?? 0);

  /// CO₂ em kg; acima de 1.000 kg mostra em toneladas.
  static String co2(num? kg) {
    final v = (kg ?? 0).toDouble();
    if (v.abs() >= 1000) return '${_n2.format(v / 1000)} t CO₂';
    return '${_n1.format(v)} kg CO₂';
  }

  /// Árvores equivalentes: 2 casas abaixo de 1, 1 casa até 10, inteiro acima.
  static String trees(num? v) {
    final d = (v ?? 0).toDouble();
    if (d >= 10) return _n0.format(d.round());
    if (d >= 1) return _n1.format(d);
    return _n2.format(d);
  }

  /// Emissão e, quando houver, o que o veículo evitou (elétricos etc.).
  static String co2WithSaved(num? emitted, num? saved) {
    final s = (saved ?? 0).toDouble();
    return s > 0.005 ? '${co2(emitted)} · evitou ${co2(s)}' : co2(emitted);
  }

  static DateTime? dt(dynamic ms) {
    if (ms is num) return DateTime.fromMillisecondsSinceEpoch(ms.toInt());
    return null;
  }

  static String hm(dynamic ms) {
    final d = dt(ms);
    return d == null ? '--:--' : _hm.format(d);
  }

  static String dm(dynamic ms) {
    final d = dt(ms);
    return d == null ? '--/--' : _dm.format(d);
  }

  static String dmhm(dynamic ms) {
    final d = dt(ms);
    return d == null ? '--' : _dmhm.format(d);
  }

  static String dmy(dynamic ms) {
    final d = dt(ms);
    return d == null ? '--' : _dmy.format(d);
  }

  static String duration(num? minutes) {
    if (minutes == null) return '--';
    final m = minutes.round();
    if (m < 60) return '$m min';
    final h = m ~/ 60;
    final r = m % 60;
    return r == 0 ? '${h}h' : '${h}h${r.toString().padLeft(2, '0')}';
  }

  /// "há 3 min", "há 2 h", "há 1 dia".
  static String ago(dynamic ms) {
    final d = dt(ms);
    if (d == null) return 'sem sinal';
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 1) return 'agora';
    if (diff.inMinutes < 60) return 'há ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'há ${diff.inHours} h';
    return 'há ${diff.inDays} d';
  }

  static String driverTypeLabel(String? t) =>
      t == 'third_party' ? 'Terceiro' : 'Próprio';

  static Color driverTypeColor(String? t) =>
      t == 'third_party' ? Colors.orangeAccent : Colors.cyanAccent;

  static String rangeLabel(String range) {
    switch (range) {
      case 'day':
        return 'Hoje';
      case 'week':
        return '7 dias';
      case 'all':
        return 'Tudo';
      default:
        return 'Mês';
    }
  }

  static Map<String, dynamic> map(dynamic v) =>
      v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

  static List<Map<String, dynamic>> list(dynamic v) => v is List
      ? v.map((e) => map(e)).toList()
      : <Map<String, dynamic>>[];

  static double num0(dynamic v) => v is num ? v.toDouble() : 0.0;
}

/// Etiqueta pequena "Próprio" / "Terceiro".
class DriverTypeChip extends StatelessWidget {
  final String? type;
  final String? company;
  const DriverTypeChip({super.key, required this.type, this.company});

  @override
  Widget build(BuildContext context) {
    final c = FleetFmt.driverTypeColor(type);
    final label = type == 'third_party' && (company ?? '').isNotEmpty
        ? 'Terceiro · $company'
        : FleetFmt.driverTypeLabel(type);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: c.withAlpha(30),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withAlpha(110)),
      ),
      child: Text(
        label,
        style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}
