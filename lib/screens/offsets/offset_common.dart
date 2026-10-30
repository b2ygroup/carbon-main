// lib/screens/offsets/offset_common.dart

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

const Color kOffPrimary = Color(0xFF00E676);
const Color kOffCard = Color(0xFF1A1A1A);

const Map<String, String> kOffsetStatusLabels = {
  'requested': 'Aguardando cotação',
  'quoted': 'Cotação recebida',
  'accepted': 'Aceita, aguardando pagamento',
  'declined': 'Cotação recusada',
  'paid': 'Pago, em aposentadoria',
  'retired': 'Aposentado',
  'cancelled': 'Cancelado',
};

Color offsetStatusColor(String s) {
  switch (s) {
    case 'retired':
      return kOffPrimary;
    case 'quoted':
    case 'accepted':
    case 'paid':
      return Colors.amber;
    case 'declined':
    case 'cancelled':
      return Colors.redAccent;
    default:
      return Colors.lightBlueAccent;
  }
}

final NumberFormat offBrl = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
final NumberFormat offTon = NumberFormat('#,##0.###', 'pt_BR');
final DateFormat offDate = DateFormat('dd/MM/yyyy');

String offFmtTs(dynamic ts) {
  if (ts is Timestamp) return offDate.format(ts.toDate());
  return '-';
}

final FirebaseFunctions offFn =
    FirebaseFunctions.instanceFor(region: 'southamerica-east1');

/// Página pública onde qualquer pessoa confere um certificado pelo código.
const String kCertificateVerifyUrl = 'https://carbonsite-8f282.web.app/certificado/';

Future<Map<String, dynamic>> offCall(String name, Map<String, dynamic> data) async {
  final res = await offFn.httpsCallable(name).call(data);
  final d = res.data;
  return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
}

String offError(Object e) {
  if (e is FirebaseFunctionsException) {
    return e.message ?? 'Não foi possível concluir. Tente novamente.';
  }
  return 'Não foi possível concluir. Tente novamente.';
}

Future<void> offOpenUrl(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Não foi possível abrir o link.')));
  }
}

Widget offStatusChip(String status) {
  final c = offsetStatusColor(status);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
        color: c.withAlpha(35),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withAlpha(120))),
    child: Text(kOffsetStatusLabels[status] ?? status,
        style: TextStyle(color: c, fontSize: 11.5, fontWeight: FontWeight.w600)),
  );
}

Widget offRow(String label, String value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
            width: 120,
            child: Text(label,
                style: const TextStyle(color: Colors.white54, fontSize: 12.5))),
        Expanded(
            child: Text(value,
                style: const TextStyle(color: Colors.white, fontSize: 12.5))),
      ],
    ),
  );
}

const String kOffsetDisclaimer =
    'A B2Y Carbon não é certificadora nem auditora. O crédito vem de projeto certificado por terceiro (por exemplo Verra ou Gold Standard) e é aposentado em registro externo, em nome da sua empresa. O preço e a disponibilidade são confirmados na cotação. Nada é cobrado antes do seu aceite.';
