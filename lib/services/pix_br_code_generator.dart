// lib/services/pix_br_code_generator.dart
//
// Gera o "Pix Copia e Cola" (BR Code) no formato oficial do Banco Central
// — com valor e código de referência (txid) já embutidos. Não depende de
// nenhuma API paga: é só montar o texto no formato certo e calcular o
// checksum (CRC16) — o mesmo padrão que qualquer banco sabe ler.

class PixBRCodeGenerator {
  static String generate({
    required String pixKey,
    required String merchantName,
    required String merchantCity,
    required double amount,
    required String txid,
  }) {
    String tlv(String id, String value) {
      final len = value.length.toString().padLeft(2, '0');
      return '$id$len$value';
    }

    final merchantAccountInfo = tlv('00', 'br.gov.bcb.pix') + tlv('01', pixKey);

    final cleanTxid = txid.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final safeTxid = cleanTxid.isEmpty
        ? '***'
        : cleanTxid.substring(0, cleanTxid.length > 25 ? 25 : cleanTxid.length);
    final additionalDataField = tlv('05', safeTxid);

    final payload = StringBuffer()
      ..write(tlv('00', '01'))
      ..write(tlv('01', '12'))
      ..write(tlv('26', merchantAccountInfo))
      ..write(tlv('52', '0000'))
      ..write(tlv('53', '986'))
      ..write(tlv('54', amount.toStringAsFixed(2)))
      ..write(tlv('58', 'BR'))
      ..write(tlv('59', _sanitize(merchantName, 25)))
      ..write(tlv('60', _sanitize(merchantCity, 15)))
      ..write(tlv('62', additionalDataField));

    final withCrcPlaceholder = '${payload.toString()}6304';
    final crc = _crc16(withCrcPlaceholder);
    return '$withCrcPlaceholder$crc';
  }

  static String _sanitize(String value, int maxLen) {
    final cleaned = value.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9 ]'), '');
    return cleaned.length > maxLen ? cleaned.substring(0, maxLen) : cleaned;
  }

  static String _crc16(String data) {
    int crc = 0xFFFF;
    const polynomial = 0x1021;
    for (int i = 0; i < data.length; i++) {
      crc ^= (data.codeUnitAt(i) << 8);
      for (int bit = 0; bit < 8; bit++) {
        if ((crc & 0x8000) != 0) {
          crc = ((crc << 1) ^ polynomial) & 0xFFFF;
        } else {
          crc = (crc << 1) & 0xFFFF;
        }
      }
    }
    return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
  }
}
