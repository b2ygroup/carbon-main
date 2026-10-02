// lib/widgets/manual_pix_dialog.dart

import 'package:carbon/services/pix_br_code_generator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:qr_flutter/qr_flutter.dart';

void showManualPixDialog(
  BuildContext context, {
  required double amount,
  required String pixKey,
  String? referenceCode,
}) {
  final pixPayload = PixBRCodeGenerator.generate(
    pixKey: pixKey,
    merchantName: 'B2Y GROUP',
    merchantCity: 'SAO PAULO',
    amount: amount,
    txid: referenceCode ?? 'B2YCARBON',
  );

  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF2c2c2e),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        "Pagar com PIX",
        style: GoogleFonts.orbitron(
          color: Colors.greenAccent[400],
          fontWeight: FontWeight.bold,
        ),
        textAlign: TextAlign.center,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Escaneie o QR Code — o valor já vem preenchido sozinho.",
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white.withValues(alpha: 0.8)),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
              ),
              child: QrImageView(
                data: pixPayload,
                size: 180,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              "VALOR: R\$ ${amount.toStringAsFixed(2)}",
              style: GoogleFonts.orbitron(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              icon: const Icon(Icons.copy, size: 18, color: Colors.cyanAccent),
              label: const Text(
                "Copiar código Pix (Copia e Cola)",
                style: TextStyle(color: Colors.cyanAccent),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.cyanAccent),
              ),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: pixPayload));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      "Código copiado — cole no 'Pix Copia e Cola' do seu banco.",
                    ),
                    backgroundColor: Colors.green,
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.amberAccent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Colors.amberAccent.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.hourglass_top,
                    color: Colors.amberAccent,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      "Após pagar, seu crédito fica PENDENTE até um administrador confirmar (normalmente em até 24h). Você pode acompanhar o status no seu Extrato.",
                      style: TextStyle(
                        color: Colors.amberAccent[100],
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text(
            "Já paguei, fechar",
            style: TextStyle(color: Colors.white70),
          ),
        ),
      ],
    ),
  );
}
