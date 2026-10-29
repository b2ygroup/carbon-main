// lib/screens/company/incentives/incentives_common.dart
//
// Peças compartilhadas do Hub de Incentivos: chamada ao servidor, conversão
// profunda de mapas, formatação e cores de status.

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

const Color kIncPrimary = Color(0xFF00E6A8);
const Color kIncBg = Color(0xFF14131C);
const Color kIncCard = Color(0xFF1E1D29);

final NumberFormat _n0 = NumberFormat('#,##0', 'pt_BR');
final NumberFormat _n1 = NumberFormat('#,##0.0', 'pt_BR');
final NumberFormat _n3 = NumberFormat('#,##0.000', 'pt_BR');

String incKg(num? kg) {
  final v = (kg ?? 0).toDouble();
  if (v.abs() >= 1000) return '${_n1.format(v / 1000)} t CO₂';
  return '${_n0.format(v)} kg CO₂';
}

String incInt(num? v) => _n0.format((v ?? 0).toDouble());
String incPerKm(num? v) => _n3.format((v ?? 0).toDouble());

/// Converte o retorno do callable (Map<Object?, Object?> aninhado) em tipos
/// normais do Dart, para os `as` das telas não falharem em tempo de execução.
dynamic incDeep(dynamic v) {
  if (v is Map) {
    return v.map((k, x) => MapEntry(k.toString(), incDeep(x)));
  }
  if (v is List) return v.map(incDeep).toList();
  return v;
}

Map<String, dynamic> incMap(dynamic v) {
  final d = incDeep(v);
  return d is Map<String, dynamic> ? d : <String, dynamic>{};
}

List<Map<String, dynamic>> incList(dynamic v) {
  final d = incDeep(v);
  if (d is! List) return const [];
  return d.whereType<Map<String, dynamic>>().toList();
}

Future<Map<String, dynamic>> incCall(String name,
    [Map<String, dynamic> data = const {}]) async {
  final res = await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
      .httpsCallable(name)
      .call<dynamic>(data);
  return incMap(res.data);
}

String incError(Object e) {
  if (e is FirebaseFunctionsException) {
    if (e.code == 'permission-denied') {
      return e.message ?? 'Disponível apenas para contas de empresa.';
    }
    if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
      return 'Sem conexão com o servidor. Confira a internet e tente de novo.';
    }
    return e.message ?? 'Não foi possível concluir. Tente de novo.';
  }
  return 'Sem conexão. Confira a internet e tente de novo.';
}

Future<void> incOpenUrl(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Não foi possível abrir o link.')));
  }
}

Color incStatusColor(String s) {
  switch (s) {
    case 'avaliar':
      return kIncPrimary;
    case 'depende':
      return Colors.amber;
    case 'improvavel':
      return Colors.orangeAccent;
    default:
      return Colors.white38;
  }
}

IconData incStatusIcon(String s) {
  switch (s) {
    case 'avaliar':
      return Icons.fact_check_outlined;
    case 'depende':
      return Icons.hourglass_empty;
    case 'improvavel':
      return Icons.remove_circle_outline;
    default:
      return Icons.block;
  }
}

Widget incChip(String label, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withAlpha(35),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withAlpha(120)),
      ),
      child: Text(label,
          style: TextStyle(color: c, fontSize: 11.5, fontWeight: FontWeight.w600)),
    );

BoxDecoration incCardDeco({Color? border}) => BoxDecoration(
      color: kIncCard,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: border ?? Colors.white12),
    );

const String kIncLegalShort =
    'Informativo. Não prometemos créditos de carbono, redução tributária ou recursos públicos automáticos pela adoção da plataforma. '
    'Cada incentivo tem lei, elegibilidade e documentação próprias, e a B2Y Carbon não substitui assessoria jurídica, tributária ou de auditoria de emissões.';
