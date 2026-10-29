// lib/utils/br_documents.dart
//
// Validação e máscaras de documentos brasileiros (CPF, CNPJ, telefone).
// O CNPJ já aceita letras: a Receita Federal passou a emitir CNPJ alfanumérico
// em julho de 2026 (12 primeiros caracteres letras ou números e 2 dígitos verificadores).

import 'package:flutter/services.dart';

String onlyDigits(String value) => value.replaceAll(RegExp(r'[^0-9]'), '');

String onlyAlphanumeric(String value) =>
    value.toUpperCase().replaceAll(RegExp(r'[^0-9A-Z]'), '');

/// Valida CPF pelos dígitos verificadores.
bool isValidCpf(String input) {
  final digits = onlyDigits(input);
  if (digits.length != 11) return false;
  if (RegExp(r'^(\d)\1{10}$').hasMatch(digits)) return false;

  int checkDigit(int length) {
    var sum = 0;
    for (var i = 0; i < length; i++) {
      sum += int.parse(digits[i]) * (length + 1 - i);
    }
    final rest = (sum * 10) % 11;
    return rest == 10 ? 0 : rest;
  }

  return checkDigit(9) == int.parse(digits[9]) &&
      checkDigit(10) == int.parse(digits[10]);
}

/// Valida CNPJ numérico ou alfanumérico pelos dígitos verificadores.
bool isValidCnpj(String input) {
  final value = onlyAlphanumeric(input);
  if (!RegExp(r'^[0-9A-Z]{12}[0-9]{2}$').hasMatch(value)) return false;
  if (RegExp(r'^(.)\1{13}$').hasMatch(value)) return false;

  int charValue(String c) => c.codeUnitAt(0) - 48;

  int checkDigit(String base) {
    final weights = base.length == 12
        ? const [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]
        : const [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
    var sum = 0;
    for (var i = 0; i < base.length; i++) {
      sum += charValue(base[i]) * weights[i];
    }
    final rest = sum % 11;
    return rest < 2 ? 0 : 11 - rest;
  }

  final first = checkDigit(value.substring(0, 12));
  final second = checkDigit('${value.substring(0, 12)}$first');
  return first == charValue(value[12]) && second == charValue(value[13]);
}

/// Máscara de CNPJ: 00.000.000/0000-00 (aceita letras nos 12 primeiros caracteres).
class CnpjInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    var raw = onlyAlphanumeric(newValue.text);
    if (raw.length > 14) raw = raw.substring(0, 14);
    final buffer = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      if (i == 2 || i == 5) buffer.write('.');
      if (i == 8) buffer.write('/');
      if (i == 12) buffer.write('-');
      buffer.write(raw[i]);
    }
    final text = buffer.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Máscara de telefone: (11) 3333-4444 ou (11) 99999-8888.
class PhoneInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    var d = onlyDigits(newValue.text);
    if (d.length > 11) d = d.substring(0, 11);
    String text;
    if (d.isEmpty) {
      text = '';
    } else if (d.length <= 2) {
      text = '($d';
    } else if (d.length <= 6) {
      text = '(${d.substring(0, 2)}) ${d.substring(2)}';
    } else if (d.length <= 10) {
      text = '(${d.substring(0, 2)}) ${d.substring(2, 6)}-${d.substring(6)}';
    } else {
      text = '(${d.substring(0, 2)}) ${d.substring(2, 7)}-${d.substring(7)}';
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Formata dígitos de telefone já normalizados (ex.: vindos de uma API).
String formatPhoneDigits(String digits) {
  return PhoneInputFormatter()
      .formatEditUpdate(
          TextEditingValue.empty, TextEditingValue(text: onlyDigits(digits)))
      .text;
}

/// "AVENIDA PAULISTA" -> "Avenida Paulista" (mantém de, da, do, e em minúsculas).
String toTitleCase(String input) {
  const small = {'de', 'da', 'do', 'das', 'dos', 'e'};
  final words = input.trim().toLowerCase().split(RegExp(r'\s+'));
  final out = <String>[];
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    if (w.isEmpty) continue;
    if (i > 0 && small.contains(w)) {
      out.add(w);
    } else {
      out.add(w[0].toUpperCase() + w.substring(1));
    }
  }
  return out.join(' ');
}
