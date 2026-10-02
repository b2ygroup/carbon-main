// lib/config/white_label_config.dart
import 'package:flutter/material.dart';

const bool isBasaVariant =
    false; // true = build para o BASA, false = B2Y Carbon normal

class WhiteLabelConfig {
  static String get appName =>
      isBasaVariant ? 'BASA Amazônia Carbon' : 'B2Y Carbon';

  static String get poweredByLine =>
      isBasaVariant ? 'Powered by B2Y Carbon' : '';

  static Color get primaryColor =>
      isBasaVariant ? const Color(0xFF00E12D) : const Color(0xFF00BFFF);

  static Color get secondaryColor =>
      isBasaVariant ? const Color(0xFF16261D) : const Color(0xFF00FFFF);
}
