// lib/providers/user_provider.dart (Atualizado para Admin e Login com Google)
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:carbon/services/wallet_service.dart';

/// Mesma regra do servidor (functions/company_impact.js): o motorista terceiro
/// faz uma rota contratada pela empresa, então a empresa contabiliza e compensa.
const bool kThirdPartyDriverCanCompensate = false;

class UserProvider with ChangeNotifier {
  String? _userId;
  String? _userEmail;
  String? _userName;
  String? _accountType;
  String? _companyId;
  String? _driverType;
  bool _isAdmin = false;
  bool _isGoogleSignIn = false;
  String? get userId => _userId;
  String? get userEmail => _userEmail;
  String? get userName => _userName;
  String? get accountType => _accountType;

  /// Motorista de uma empresa (próprio ou terceiro): não é a conta da empresa
  /// e está ligado a uma.
  bool get isCompanyDriver =>
      _accountType != 'PJ' && (_companyId ?? '').isNotEmpty;

  /// Motorista de empresa só visualiza: a contabilização e a compensação são
  /// da empresa, nos indicadores e no Cockpit da Frota.
  bool get canCompensate {
    if (!isCompanyDriver) return true;
    return _driverType == 'third_party' && kThirdPartyDriverCanCompensate;
  }
  bool get isAdmin => _isAdmin;
  bool get isGoogleSignIn => _isGoogleSignIn;
  // Permissão de admin depende só do campo isAdmin no Firestore — o
  // requisito de login via Google foi removido, já que agora existe
  // uma conta de admin dedicada com e-mail/senha (admin@carbon.com).
  bool get canAccessAdminPanel => _isAdmin;
  bool get isLoggedIn => _userId != null;
  void updateUserName(String name) {
    _userName = name;
    notifyListeners();
  }

  Future<void> loadUserData(String uid) async {
    if (_userId == uid && _userName != null) {
      return; // Não recarrega se já estiver carregado
    }
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null || currentUser.uid != uid) {
      _clearLocalData();
      notifyListeners();
      return;
    }
    _userId = uid;
    _userEmail = currentUser.email;
    // Verifica se o provedor de login foi o Google
    _isGoogleSignIn = currentUser.providerData
        .any((provider) => provider.providerId == 'google.com');
    if (kDebugMode) print('UserProvider: Carregando dados para UID: $uid');
    if (kDebugMode) {
      print('UserProvider: Método de login é Google? $_isGoogleSignIn');
    }
    try {
      DocumentSnapshot userDataSnapshot =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      if (userDataSnapshot.exists) {
        final data = userDataSnapshot.data() as Map<String, dynamic>;
        _userName = data['fullName'] ?? data['companyName'];
        _accountType = data['accountType'];
        _companyId = (data['companyId'] ?? '').toString();
        _driverType = data['driverType']?.toString();
        _isAdmin = data['isAdmin'] ?? false; // Carrega o status de admin
        if (kDebugMode) {
          print('UserProvider: Dados carregados: $_userName ($_accountType)');
        }
        if (kDebugMode) print('UserProvider: Usuário é admin? $_isAdmin');
      } else {
        if (kDebugMode) {
          print('UserProvider: Documento do usuário não encontrado.');
        }
        // Primeiro acesso por Google/Apple: não passou pelo cadastro com senha,
        // então cria o perfil básico (pessoa física) e a carteira. As jornadas
        // e os dados complementares podem ser escolhidos depois, em Conta.
        final isSocial = currentUser.providerData.any(
            (p) => p.providerId == 'google.com' || p.providerId == 'apple.com');
        if (isSocial && await _createSocialProfile(currentUser)) {
          _userName = currentUser.displayName;
          _accountType = 'PF';
          _companyId = '';
          _driverType = null;
          _isAdmin = false;
        } else {
          _clearLocalData();
        }
      }
    } catch (error) {
      if (kDebugMode) print("UserProvider: Erro ao carregar dados: $error");
      _clearLocalData();
    } finally {
      notifyListeners();
    }
  }

  /// Perfil mínimo de quem entrou pela primeira vez com Google/Apple.
  Future<bool> _createSocialProfile(User user) async {
    try {
      final email = user.email ??
          (user.providerData
              .map((p) => p.email)
              .firstWhere((e) => (e ?? '').isNotEmpty, orElse: () => null));
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'uid': user.uid,
        'fullName': (user.displayName ?? '').trim(),
        'email': email,
        'createdAt': FieldValue.serverTimestamp(),
        'accountType': 'PF',
        'isAdmin': false,
        'signupMethod': user.providerData.any((p) => p.providerId == 'apple.com')
            ? 'apple'
            : 'google',
      });
      await WalletService().initializeWallet(user.uid);
      return true;
    } catch (e) {
      if (kDebugMode) print('UserProvider: falha ao criar perfil social: $e');
      return false;
    }
  }

  void _clearLocalData() {
    _userId = null;
    _userEmail = null;
    _userName = null;
    _accountType = null;
    _companyId = null;
    _driverType = null;
    _isAdmin = false;
    _isGoogleSignIn = false;
  }

  void clearUserDataOnLogout() {
    if (_userId != null) {
      if (kDebugMode) {
        print('UserProvider: Limpando dados do usuário ao fazer logout.');
      }
      _clearLocalData();
      notifyListeners();
    }
  }
}
