// lib/screens/inventory/company_context.dart
//
// Em nome de QUAL empresa a pessoa está trabalhando e com QUAIS permissões.
// Padrão: a própria conta (titular). Quem foi convidado para a equipe de outra
// empresa entra por "Empresas que eu acesso", e todas as chamadas do inventário
// passam a levar o companyId dela. O servidor confere as permissões em toda
// ação; o app só esconde o que a pessoa não pode fazer.
//
// Perfil (nome e permissões) é definido pela empresa. O cargo é só um texto de
// identificação e não dá permissão.

import 'package:firebase_auth/firebase_auth.dart';

const List<String> kAllPermissions = [
  'read',
  'write',
  'documents',
  'validate',
  'submit',
  'team',
  'roles',
];

class ActiveCompany {
  final String companyId;
  final String role; // owner | admin | approver | analyst | viewer | verifier | c_xxxxxxxx
  final String roleName;
  final String title;
  final String name;
  final List<String> permissions;
  final int? expiresAtMs;

  const ActiveCompany({
    required this.companyId,
    required this.role,
    this.roleName = '',
    this.title = '',
    this.name = '',
    this.permissions = const [],
    this.expiresAtMs,
  });

  bool get isOwner => role == 'owner';

  bool has(String permission) =>
      isOwner || permissions.contains(permission);

  bool get canWrite => has('write');
  bool get canDocuments => has('documents');
  bool get canValidate => has('validate');
  bool get canSubmit => has('submit');
  bool get canTeam => has('team');
  bool get canRoles => has('roles');

  /// Pode ao menos uma ação além de consultar.
  bool get canChangeAnything =>
      canWrite || canDocuments || canValidate || canSubmit;

  String get roleLabel => roleName.isNotEmpty ? roleName : roleLabelOf(role);

  static String roleLabelOf(String role) {
    switch (role) {
      case 'owner':
        return 'Titular da conta';
      case 'admin':
        return 'Administrador';
      case 'approver':
        return 'Aprovador';
      case 'analyst':
        return 'Analista';
      case 'viewer':
        return 'Leitor';
      case 'verifier':
        return 'Verificador externo';
      default:
        return role.startsWith('c_') ? 'Perfil da empresa' : role;
    }
  }
}

class CompanyContext {
  CompanyContext._();

  static ActiveCompany? _override;
  static String _overrideFor = '';

  static String get _myUid => FirebaseAuth.instance.currentUser?.uid ?? '';

  /// A empresa ativa. Se mudou o usuário logado, volta para a própria conta.
  static ActiveCompany get current {
    final o = _override;
    if (o != null && _overrideFor == _myUid) return o;
    return ActiveCompany(
        companyId: _myUid, role: 'owner', permissions: kAllPermissions);
  }

  static bool get isOwnCompany => current.companyId == _myUid;

  static void use(ActiveCompany company) {
    if (company.companyId == _myUid) {
      _override = null;
      return;
    }
    _override = company;
    _overrideFor = _myUid;
  }

  static void reset() {
    _override = null;
    _overrideFor = '';
  }
}
