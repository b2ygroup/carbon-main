// lib/services/biometric_login_service.dart
//
// Entrada com biometria (Face ID, impressão digital ou reconhecimento facial).
//
// A biometria é POR CONTA: o e-mail e a senha de cada conta ficam no
// armazenamento seguro do aparelho (Keychain no iOS, EncryptedSharedPreferences/
// Keystore no Android), guardados sob o e-mail da própria conta, e só são lidos
// depois que a pessoa passa pela biometria. Entrar em outra conta nunca troca
// nem apaga a biometria de uma conta já ativada. Nada disso vai para o servidor.
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SavedCredentials {
  final String email;
  final String password;
  const SavedCredentials(this.email, this.password);
}

class BiometricLoginService {
  BiometricLoginService._();

  /// Credenciais do último login com senha, só na memória, para oferecer a
  /// biometria logo depois que a pessoa entrar. Nunca é gravado em disco.
  static SavedCredentials? pending;

  // Mapa {email: senha} das contas com biometria ativada (JSON).
  static const String _kAccounts = 'b2y_bio_accounts';
  // Lista de e-mails que já responderam "quer entrar com biometria?".
  static const String _kAskedAccounts = 'b2y_bio_asked_accounts';
  static const String _kLastEmail = 'b2y_last_email';

  // Chaves do formato antigo (uma única conta por aparelho). Migradas e apagadas.
  static const String _kLegacyEnabled = 'b2y_bio_enabled';
  static const String _kLegacyEmail = 'b2y_bio_email';
  static const String _kLegacyPassword = 'b2y_bio_password';
  static const String _kLegacyAsked = 'b2y_bio_asked';

  /// A biometria só abre sozinha uma vez por abertura do app (não de novo
  /// logo depois de a pessoa tocar em "Sair").
  static bool autoPromptDone = false;

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  static final LocalAuthentication _auth = LocalAuthentication();

  /// Chave de uma conta: e-mail sem espaços e em minúsculas.
  static String norm(String? email) => (email ?? '').trim().toLowerCase();

  // ------------------------------------------------------------ armazenamento

  static Future<Map<String, String>> _readAccounts() async {
    final out = <String, String>{};
    try {
      final raw = await _storage.read(key: _kAccounts);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (k is String && v is String) out[k] = v;
          });
        }
      }
      // Migração do formato antigo: a conta única vira uma entrada do mapa.
      final oldEmail = await _storage.read(key: _kLegacyEmail);
      final oldPass = await _storage.read(key: _kLegacyPassword);
      if (oldEmail != null && oldPass != null) {
        out.putIfAbsent(norm(oldEmail), () => oldPass);
        await _writeAccounts(out);
      }
      if (oldEmail != null ||
          oldPass != null ||
          await _storage.read(key: _kLegacyEnabled) != null) {
        await _storage.delete(key: _kLegacyEmail);
        await _storage.delete(key: _kLegacyPassword);
        await _storage.delete(key: _kLegacyEnabled);
      }
    } catch (_) {}
    return out;
  }

  static Future<void> _writeAccounts(Map<String, String> accounts) async {
    await _storage.write(key: _kAccounts, value: jsonEncode(accounts));
  }

  static Future<Set<String>> _readAsked() async {
    final out = <String>{};
    try {
      final raw = await _storage.read(key: _kAskedAccounts);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final e in decoded) {
            if (e is String) out.add(e);
          }
        }
      }
    } catch (_) {}
    return out;
  }

  // ------------------------------------------------------------ disponibilidade

  /// O aparelho tem biometria cadastrada e disponível?
  static Future<bool> isAvailable() async {
    if (kIsWeb) return false;
    try {
      final supported = await _auth.isDeviceSupported();
      if (!supported) return false;
      final canCheck = await _auth.canCheckBiometrics;
      if (!canCheck) return false;
      final types = await _auth.getAvailableBiometrics();
      return types.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Nome amigável: "Face ID", "Impressão digital" ou "Biometria".
  static Future<String> label() async {
    try {
      final types = await _auth.getAvailableBiometrics();
      if (types.contains(BiometricType.face)) return 'Face ID';
      if (types.contains(BiometricType.fingerprint)) return 'Impressão digital';
    } catch (_) {}
    return 'Biometria';
  }

  // ------------------------------------------------------------ por conta

  /// A biometria está ativada para ESTE e-mail?
  static Future<bool> isEnabledFor(String? email) async {
    if (kIsWeb) return false;
    final key = norm(email);
    if (key.isEmpty) return false;
    return (await _readAccounts()).containsKey(key);
  }

  /// A pessoa já respondeu à pergunta "quer entrar com biometria?" para esta conta?
  static Future<bool> wasAskedFor(String? email) async {
    final key = norm(email);
    if (key.isEmpty) return false;
    if ((await _readAsked()).contains(key)) return true;
    // Formato antigo: a resposta valia para o aparelho todo.
    try {
      return (await _storage.read(key: _kLegacyAsked)) == '1' &&
          (await _readAccounts()).containsKey(key);
    } catch (_) {
      return false;
    }
  }

  static Future<void> markAskedFor(String? email) async {
    final key = norm(email);
    if (key.isEmpty) return;
    try {
      final asked = await _readAsked();
      asked.add(key);
      await _storage.write(
          key: _kAskedAccounts, value: jsonEncode(asked.toList()));
    } catch (_) {}
  }

  /// Último e-mail usado com sucesso (não é segredo, nunca a senha). Volta
  /// preenchido na tela de login, mesmo sem biometria.
  ///
  /// Fica em dois lugares: no armazenamento seguro e numa cópia simples em
  /// SharedPreferences. A cópia simples entra no backup automático do Android
  /// (ver res/xml/backup_rules.xml), então volta sozinha quando o app é
  /// reinstalado e restaurado pela conta Google.
  static Future<String?> lastEmail() async {
    if (kIsWeb) return null;
    try {
      final v = await _storage.read(key: _kLastEmail);
      if (v != null && v.trim().isNotEmpty) return v.trim();
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString(_kLastEmail);
      if (v != null && v.trim().isNotEmpty) return v.trim();
    } catch (_) {}
    return null;
  }

  static Future<void> saveLastEmail(String email) async {
    final clean = email.trim();
    if (kIsWeb || clean.isEmpty) return;
    try {
      await _storage.write(key: _kLastEmail, value: clean);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kLastEmail, clean);
    } catch (_) {}
  }

  /// Ativa (ou atualiza a senha de) a biometria SÓ desta conta.
  static Future<bool> enable(String email, String password) async {
    final key = norm(email);
    if (key.isEmpty) return false;
    try {
      final accounts = await _readAccounts();
      accounts[key] = password;
      await _writeAccounts(accounts);
      await markAskedFor(key);
      await saveLastEmail(email);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Desativa a biometria SÓ desta conta; as outras continuam ativas.
  static Future<void> disable(String? email) async {
    final key = norm(email);
    if (key.isEmpty) return;
    try {
      final accounts = await _readAccounts();
      if (accounts.remove(key) != null) await _writeAccounts(accounts);
    } catch (_) {}
  }

  /// Pede a biometria e, se passar, devolve o e-mail e a senha guardados
  /// DESTA conta. Devolve null se a biometria falhar ou se a conta não tiver
  /// biometria ativada (nunca devolve a senha de outra conta).
  static Future<SavedCredentials?> authenticateAndRead({
    required String email,
    String reason = 'Confirme sua identidade para entrar no B2Y Carbon',
  }) async {
    final key = norm(email);
    if (key.isEmpty) return null;
    try {
      final accounts = await _readAccounts();
      final password = accounts[key];
      if (password == null) return null;
      final ok = await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
      if (!ok) return null;
      return SavedCredentials(email.trim(), password);
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Exige biometria antes de uma ação sensível (ex.: ativar nas configurações).
  static Future<bool> confirm(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }
}
