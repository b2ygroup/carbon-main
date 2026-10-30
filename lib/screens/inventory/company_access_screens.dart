// lib/screens/inventory/company_access_screens.dart
//
// Acesso por equipe ao inventário, com perfis (RBAC) definidos pela empresa.
//  - CompanyTeamScreen: aba "Pessoas" (convidar com cargo e perfil, ver o código de
//    convite, trocar perfil e prazo, remover) e aba "Perfis" (criar e editar perfis
//    com as permissões que a empresa escolher).
//  - MyCompaniesScreen: empresas das quais a pessoa faz parte e campo para entrar
//    com um código recebido.
// Cargo é só identificação; quem manda é o perfil. Quem fez o quê fica na trilha
// de auditoria; aqui só se gerencia o acesso. O servidor confere tudo de novo.

import 'package:carbon/screens/inventory/audit_service.dart';
import 'package:carbon/screens/inventory/company_context.dart';
import 'package:carbon/screens/inventory/inventory_home_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

const Color _kPrimary = Color(0xFF00BFFF);
const Color _kCard = Color(0xFF1E1C27);

void _toast(BuildContext context, String msg, {Color? color}) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(msg), backgroundColor: color));
}

String _dateOf(int? ms) => ms == null
    ? ''
    : DateFormat('dd/MM/yyyy').format(DateTime.fromMillisecondsSinceEpoch(ms));

InputDecoration _fieldDecoration(String label, {String? hint}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(color: Colors.white60),
      hintStyle: const TextStyle(color: Colors.white30),
      enabledBorder: const OutlineInputBorder(
          borderSide: BorderSide(color: Colors.white24)),
      focusedBorder:
          const OutlineInputBorder(borderSide: BorderSide(color: _kPrimary)),
    );

List<String> _stringList(dynamic v) =>
    v is List ? v.map((e) => e.toString()).toList() : <String>[];

// ---------------------------------------------------------------------------
// Modelos (o que o servidor devolve em listCompanyTeam)
// ---------------------------------------------------------------------------

class _Perm {
  final String id;
  final String label;
  final String hint;
  const _Perm(this.id, this.label, this.hint);

  factory _Perm.fromMap(Map<dynamic, dynamic> m) => _Perm(
        (m['id'] ?? '').toString(),
        (m['label'] ?? '').toString(),
        (m['hint'] ?? '').toString(),
      );
}

class _Role {
  final String id;
  final String name;
  final String description;
  final List<String> permissions;
  final bool expiryRequired;
  final bool builtin;
  final int memberCount;

  const _Role({
    required this.id,
    required this.name,
    required this.description,
    required this.permissions,
    required this.expiryRequired,
    required this.builtin,
    required this.memberCount,
  });

  factory _Role.fromMap(Map<dynamic, dynamic> m) => _Role(
        id: (m['id'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        description: (m['description'] ?? '').toString(),
        permissions: _stringList(m['permissions']),
        expiryRequired: m['expiryRequired'] == true,
        builtin: m['builtin'] == true,
        memberCount: (m['memberCount'] as num?)?.toInt() ?? 0,
      );
}

class _Member {
  final String uid;
  final String name;
  final String email;
  final String title;
  final String role;
  final String roleLabel;
  final List<String> permissions;
  final int? expiresAtMs;
  final bool expired;

  const _Member({
    required this.uid,
    required this.name,
    required this.email,
    required this.title,
    required this.role,
    required this.roleLabel,
    required this.permissions,
    required this.expiresAtMs,
    required this.expired,
  });

  factory _Member.fromMap(Map<dynamic, dynamic> m) => _Member(
        uid: (m['uid'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        email: (m['email'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        role: (m['role'] ?? '').toString(),
        roleLabel: (m['roleLabel'] ?? '').toString(),
        permissions: _stringList(m['permissions']),
        expiresAtMs: (m['expiresAtMs'] as num?)?.toInt(),
        expired: m['expired'] == true,
      );
}

class _Invite {
  final String id;
  final String email;
  final String title;
  final String roleLabel;
  final int? expiresAtMs;

  const _Invite({
    required this.id,
    required this.email,
    required this.title,
    required this.roleLabel,
    required this.expiresAtMs,
  });

  factory _Invite.fromMap(Map<dynamic, dynamic> m) => _Invite(
        id: (m['id'] ?? '').toString(),
        email: (m['email'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        roleLabel: (m['roleLabel'] ?? '').toString(),
        expiresAtMs: (m['expiresAtMs'] as num?)?.toInt(),
      );
}

// ---------------------------------------------------------------------------
// Equipe e perfis
// ---------------------------------------------------------------------------

class CompanyTeamScreen extends StatefulWidget {
  const CompanyTeamScreen({super.key});

  @override
  State<CompanyTeamScreen> createState() => _CompanyTeamScreenState();
}

class _CompanyTeamScreenState extends State<CompanyTeamScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)
    ..addListener(() {
      if (mounted) setState(() {});
    });

  bool _loading = true;
  String? _error;
  String _ownerName = '';
  String _ownerEmail = '';
  List<_Member> _members = [];
  List<_Invite> _invites = [];
  List<_Role> _roles = [];
  List<_Perm> _catalog = [];

  ActiveCompany get _me => CompanyContext.current;
  String get _myUid => FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  List<Map> _maps(dynamic v) => v is List ? v.whereType<Map>().toList() : [];

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await AuditService.call('listCompanyTeam', {});
      final owner = res['owner'] is Map ? res['owner'] as Map : const {};
      if (!mounted) return;
      setState(() {
        _ownerName = (owner['name'] ?? '').toString();
        _ownerEmail = (owner['email'] ?? '').toString();
        _members = _maps(res['members']).map(_Member.fromMap).toList();
        _invites = _maps(res['invites']).map(_Invite.fromMap).toList();
        _roles = _maps(res['roles']).map(_Role.fromMap).toList();
        _catalog = _maps(res['permissionCatalog']).map(_Perm.fromMap).toList();
      });
    } catch (e) {
      if (mounted) setState(() => _error = AuditService.errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _permLabel(String id) {
    for (final p in _catalog) {
      if (p.id == id) return p.label;
    }
    return id;
  }

  // ----- pessoas -----------------------------------------------------------

  Future<void> _invite() async {
    final result = await showModalBottomSheet<_InviteResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.grey[900],
      builder: (_) => _InviteSheet(roles: _assignableRoles()),
    );
    if (result == null || !mounted) return;
    await _showCode(result);
    await _load();
  }

  /// Só oferece perfis que a própria pessoa pode conceder (o servidor confere de novo).
  List<_Role> _assignableRoles() =>
      _roles.where((r) => r.permissions.every((p) => _me.has(p))).toList();

  Future<void> _showCode(_InviteResult r) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: const Text('Convite criado',
            style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                'Envie este código a ${r.email}. Ele aparece só agora e vale por 7 dias. A pessoa entra com o próprio login, em Conta > "Empresas que eu acesso", usando este mesmo e-mail.',
                style: const TextStyle(
                    color: Colors.white70, fontSize: 13, height: 1.4)),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                color: _kPrimary.withAlpha(25),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _kPrimary.withAlpha(120)),
              ),
              child: SelectableText(r.code,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.robotoMono(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: r.code));
              _toast(ctx, 'Código copiado.', color: Colors.green);
            },
            child: const Text('Copiar código'),
          ),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fechar')),
        ],
      ),
    );
  }

  Future<void> _editMember(_Member m) async {
    final picked = await showModalBottomSheet<_MemberEdit>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.grey[900],
      builder: (_) => _MemberSheet(member: m, roles: _assignableRoles()),
    );
    if (picked == null) return;
    try {
      await AuditService.call('updateCompanyMember', {
        'uid': m.uid,
        if (picked.role.isNotEmpty) 'role': picked.role,
        'title': picked.title,
        if (picked.days != null) 'accessDays': picked.days,
      });
      if (mounted) _toast(context, 'Acesso atualizado.', color: Colors.green);
      await _load();
    } catch (e) {
      if (mounted) {
        _toast(context, AuditService.errorText(e), color: Colors.redAccent);
      }
    }
  }

  Future<void> _removeMember(_Member m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: const Text('Remover da equipe?',
            style: TextStyle(color: Colors.white)),
        content: Text(
            '${m.name.isEmpty ? m.email : m.name} perde o acesso agora. O que ela já fez continua registrado na trilha de auditoria.',
            style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Remover',
                  style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await AuditService.call('removeCompanyMember', {'uid': m.uid});
      await _load();
    } catch (e) {
      if (mounted) {
        _toast(context, AuditService.errorText(e), color: Colors.redAccent);
      }
    }
  }

  Future<void> _revoke(_Invite i) async {
    try {
      await AuditService.call('revokeCompanyInvite', {'inviteId': i.id});
      await _load();
    } catch (e) {
      if (mounted) {
        _toast(context, AuditService.errorText(e), color: Colors.redAccent);
      }
    }
  }

  Widget _chip(String label, {Color color = Colors.lightBlueAccent}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
          color: color.withAlpha(30), borderRadius: BorderRadius.circular(8)),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 11.5, fontWeight: FontWeight.bold)),
    );
  }

  Widget _ownerTile() {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _kCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kPrimary.withAlpha(70)),
      ),
      child: Row(
        children: [
          const Icon(Icons.verified_user_outlined, color: _kPrimary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(
                        _ownerName.isEmpty ? 'Conta da empresa' : _ownerName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  _chip('Titular da conta', color: _kPrimary),
                ]),
                if (_ownerEmail.isNotEmpty)
                  Text(_ownerEmail,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white54, fontSize: 12.5)),
                const Text('Tem todas as permissões e não pode ser removida.',
                    style: TextStyle(color: Colors.white38, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _memberTile(_Member m) {
    final until = m.expiresAtMs == null
        ? 'Sem prazo'
        : (m.expired
            ? 'Venceu em ${_dateOf(m.expiresAtMs)}'
            : 'Até ${_dateOf(m.expiresAtMs)}');
    final canTouch = _me.canTeam &&
        m.uid != _myUid &&
        m.permissions.every((p) => _me.has(p));
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration:
          BoxDecoration(color: _kCard, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(m.name.isEmpty ? m.email : m.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  _chip(m.roleLabel),
                ]),
                if (m.title.isNotEmpty)
                  Text(m.title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 12.5)),
                if (m.name.isNotEmpty)
                  Text(m.email,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white54, fontSize: 12.5)),
                Text(until,
                    style: TextStyle(
                        color: m.expired ? Colors.redAccent : Colors.white38,
                        fontSize: 12)),
              ],
            ),
          ),
          if (canTouch)
            PopupMenuButton<String>(
              icon:
                  const Icon(Icons.more_vert, color: Colors.white54, size: 20),
              color: Colors.grey[850],
              onSelected: (v) {
                if (v == 'edit') _editMember(m);
                if (v == 'remove') _removeMember(m);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Editar acesso')),
                PopupMenuItem(value: 'remove', child: Text('Remover')),
              ],
            )
          else
            const SizedBox(width: 12),
        ],
      ),
    );
  }

  Widget _inviteTile(_Invite i) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration:
          BoxDecoration(color: _kCard, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(i.email,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  _chip(i.roleLabel),
                ]),
                if (i.title.isNotEmpty)
                  Text(i.title,
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 12.5)),
                Text('Convite pendente até ${_dateOf(i.expiresAtMs)}',
                    style: const TextStyle(color: Colors.white38, fontSize: 12)),
              ],
            ),
          ),
          if (_me.canTeam)
            IconButton(
              tooltip: 'Revogar convite',
              icon: const Icon(Icons.close, color: Colors.white54, size: 20),
              onPressed: () => _revoke(i),
            ),
        ],
      ),
    );
  }

  Widget _peopleTab() {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          const Text(
            'Cada pessoa entra com o próprio login. O cargo identifica a pessoa; quem define o que ela pode fazer é o perfil. Tudo que ela fizer fica na trilha de auditoria com nome, cargo e perfil.',
            style: TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 12),
          _ownerTile(),
          const SizedBox(height: 14),
          Text('Equipe (${_members.length})',
              style: GoogleFonts.rajdhani(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          if (_members.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Ninguém na equipe ainda.',
                  style: TextStyle(color: Colors.white54)),
            ),
          ..._members.map(_memberTile),
          if (_invites.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text('Convites pendentes (${_invites.length})',
                style: GoogleFonts.rajdhani(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            ..._invites.map(_inviteTile),
          ],
        ],
      ),
    );
  }

  // ----- perfis ------------------------------------------------------------

  Future<void> _editRole({_Role? existing, _Role? copyFrom}) async {
    final res = await showModalBottomSheet<_RoleEditResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.grey[900],
      builder: (_) =>
          _RoleSheet(existing: existing, copyFrom: copyFrom, catalog: _catalog),
    );
    if (res == null) return;
    try {
      if (res.delete && existing != null) {
        await AuditService.call('deleteCompanyRole', {'roleId': existing.id});
        if (mounted) _toast(context, 'Perfil apagado.', color: Colors.green);
      } else if (existing != null) {
        final r = await AuditService.call('updateCompanyRole', {
          'roleId': existing.id,
          'name': res.name,
          'description': res.description,
          'permissions': res.permissions,
          'expiryRequired': res.expiryRequired,
        });
        final n = (r['affected'] as num?)?.toInt() ?? 0;
        if (mounted) {
          _toast(
              context,
              n > 0
                  ? 'Perfil atualizado para $n pessoa(s).'
                  : 'Perfil atualizado.',
              color: Colors.green);
        }
      } else {
        await AuditService.call('createCompanyRole', {
          'name': res.name,
          'description': res.description,
          'permissions': res.permissions,
          'expiryRequired': res.expiryRequired,
        });
        if (mounted) _toast(context, 'Perfil criado.', color: Colors.green);
      }
      await _load();
    } catch (e) {
      if (mounted) {
        _toast(context, AuditService.errorText(e), color: Colors.redAccent);
      }
    }
  }

  Widget _roleTile(_Role r) {
    final canEdit =
        _me.canRoles && !r.builtin && r.permissions.every((p) => _me.has(p));
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration:
          BoxDecoration(color: _kCard, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(r.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  if (r.builtin)
                    const Icon(Icons.lock_outline,
                        size: 14, color: Colors.white38),
                  if (r.expiryRequired) ...[
                    const SizedBox(width: 6),
                    _chip('Com prazo', color: Colors.orangeAccent),
                  ],
                ]),
                if (r.description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(r.description,
                        style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 12.5,
                            height: 1.35)),
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: r.permissions
                      .map((p) => _chip(_permLabel(p),
                          color: p == 'team' || p == 'roles'
                              ? Colors.orangeAccent
                              : Colors.greenAccent))
                      .toList(),
                ),
                const SizedBox(height: 6),
                Text('${r.memberCount} pessoa(s)',
                    style: const TextStyle(color: Colors.white38, fontSize: 12)),
              ],
            ),
          ),
          if (_me.canRoles)
            PopupMenuButton<String>(
              icon:
                  const Icon(Icons.more_vert, color: Colors.white54, size: 20),
              color: Colors.grey[850],
              onSelected: (v) {
                if (v == 'edit') _editRole(existing: r);
                if (v == 'copy') _editRole(copyFrom: r);
              },
              itemBuilder: (_) => [
                if (canEdit)
                  const PopupMenuItem(value: 'edit', child: Text('Editar')),
                const PopupMenuItem(
                    value: 'copy',
                    child: Text('Criar um perfil a partir deste')),
              ],
            ),
        ],
      ),
    );
  }

  Widget _rolesTab() {
    final builtin = _roles.where((r) => r.builtin).toList();
    final custom = _roles.where((r) => !r.builtin).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          const Text(
            'Perfil é um conjunto de permissões com o nome que fizer sentido na sua empresa (por exemplo, "Comitê ESG" ou "Auditoria interna"). Você só concede o que você mesmo tem. Mudar um perfil vale na hora para todas as pessoas que o usam.',
            style: TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 14),
          Text('Perfis da empresa (${custom.length})',
              style: GoogleFonts.rajdhani(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          if (custom.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                  'Nenhum perfil próprio ainda. Use os modelos abaixo ou crie o seu.',
                  style: TextStyle(color: Colors.white54)),
            ),
          ...custom.map(_roleTile),
          const SizedBox(height: 18),
          Text('Modelos prontos',
              style: GoogleFonts.rajdhani(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          ...builtin.map(_roleTile),
        ],
      ),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 12),
            OutlinedButton(
                onPressed: _load, child: const Text('Tentar de novo')),
          ],
        ),
      ),
    );
  }

  Widget? _fab() {
    if (_loading || _error != null) return null;
    if (_tabs.index == 0 && _me.canTeam) {
      return FloatingActionButton.extended(
        onPressed: _invite,
        backgroundColor: _kPrimary,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Convidar pessoa',
            style: TextStyle(fontWeight: FontWeight.bold)),
      );
    }
    if (_tabs.index == 1 && _me.canRoles) {
      return FloatingActionButton.extended(
        onPressed: () => _editRole(),
        backgroundColor: _kPrimary,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.add_moderator_outlined),
        label: const Text('Novo perfil',
            style: TextStyle(fontWeight: FontWeight.bold)),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Equipe e acessos',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.grey[900],
        actions: [
          IconButton(
            tooltip: 'Tenho um código de convite',
            icon: const Icon(Icons.vpn_key_outlined),
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MyCompaniesScreen())),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: _kPrimary,
          labelColor: _kPrimary,
          unselectedLabelColor: Colors.white54,
          tabs: const [Tab(text: 'Pessoas'), Tab(text: 'Perfis')],
        ),
      ),
      floatingActionButton: _fab(),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _kPrimary))
          : _error != null
              ? _errorView()
              : TabBarView(
                  controller: _tabs,
                  children: [_peopleTab(), _rolesTab()],
                ),
    );
  }
}

// ---------------------------------------------------------------------------
// Folhas: convite, edição de acesso e editor de perfil
// ---------------------------------------------------------------------------

class _InviteResult {
  final String email;
  final String code;
  const _InviteResult(this.email, this.code);
}

class _MemberEdit {
  final String role;
  final String title;
  final int? days;
  const _MemberEdit(this.role, this.title, this.days);
}

class _RoleEditResult {
  final bool delete;
  final String name;
  final String description;
  final List<String> permissions;
  final bool expiryRequired;
  const _RoleEditResult({
    this.delete = false,
    this.name = '',
    this.description = '',
    this.permissions = const [],
    this.expiryRequired = false,
  });
}

Widget _rolePicker({
  required List<_Role> roles,
  required String groupValue,
  required ValueChanged<String> onChanged,
}) {
  return Column(
    children: [
      for (final r in roles)
        RadioListTile<String>(
          value: r.id,
          groupValue: groupValue,
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
          activeColor: _kPrimary,
          contentPadding: EdgeInsets.zero,
          title: Text(r.name,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w600)),
          subtitle: Text(
              r.description.isEmpty
                  ? '${r.permissions.length} permissões'
                  : r.description,
              style: const TextStyle(color: Colors.white54, fontSize: 12)),
        ),
    ],
  );
}

class _InviteSheet extends StatefulWidget {
  final List<_Role> roles;
  const _InviteSheet({required this.roles});

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _title = TextEditingController();
  final TextEditingController _days = TextEditingController();
  late String _role = widget.roles.isEmpty
      ? ''
      : (widget.roles.any((r) => r.id == 'viewer')
          ? 'viewer'
          : widget.roles.first.id);
  bool _busy = false;
  String? _problem;

  _Role? get _picked {
    for (final r in widget.roles) {
      if (r.id == _role) return r;
    }
    return null;
  }

  @override
  void dispose() {
    _email.dispose();
    _title.dispose();
    _days.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(email)) {
      setState(() => _problem = 'Informe um e-mail válido.');
      return;
    }
    if (_picked == null) {
      setState(() => _problem = 'Escolha um perfil.');
      return;
    }
    int? days;
    final text = _days.text.trim();
    if (text.isNotEmpty) {
      days = int.tryParse(text);
      if (days == null || days < 1 || days > 365) {
        setState(() => _problem = 'Prazo de 1 a 365 dias.');
        return;
      }
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final res = await AuditService.call('inviteCompanyMember', {
        'email': email,
        'role': _role,
        'title': _title.text.trim(),
        if (days != null) 'accessDays': days,
      });
      final code = (res['code'] ?? '').toString();
      if (!mounted) return;
      Navigator.of(context).pop(_InviteResult(email, code));
    } catch (e) {
      if (mounted) setState(() => _problem = AuditService.errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final needsExpiry = _picked?.expiryRequired ?? false;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Convidar pessoa',
                style: GoogleFonts.rajdhani(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              style: const TextStyle(color: Colors.white),
              decoration: _fieldDecoration('E-mail da pessoa',
                  hint: 'nome@empresa.com'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(color: Colors.white),
              decoration: _fieldDecoration('Cargo (opcional)',
                  hint: 'Ex.: Diretora de Sustentabilidade'),
            ),
            const SizedBox(height: 8),
            const Text('Perfil',
                style: TextStyle(color: Colors.white60, fontSize: 13)),
            _rolePicker(
                roles: widget.roles,
                groupValue: _role,
                onChanged: (v) => setState(() => _role = v)),
            TextField(
              controller: _days,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              decoration: _fieldDecoration(
                  needsExpiry
                      ? 'Prazo de acesso em dias (padrão 30)'
                      : 'Prazo de acesso em dias (opcional)',
                  hint: needsExpiry ? '30' : 'vazio = sem prazo'),
            ),
            if (_problem != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_problem!,
                    style: const TextStyle(color: Colors.redAccent)),
              ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _busy ? null : _send,
                style: ElevatedButton.styleFrom(
                    backgroundColor: _kPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                child: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Gerar código de convite',
                        style: TextStyle(
                            color: Colors.black, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MemberSheet extends StatefulWidget {
  final _Member member;
  final List<_Role> roles;
  const _MemberSheet({required this.member, required this.roles});

  @override
  State<_MemberSheet> createState() => _MemberSheetState();
}

class _MemberSheetState extends State<_MemberSheet> {
  late String _role = widget.member.role;
  late final TextEditingController _title =
      TextEditingController(text: widget.member.title);
  final TextEditingController _days = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    _days.dispose();
    super.dispose();
  }

  void _save() {
    int? days;
    final text = _days.text.trim();
    if (text.isNotEmpty) {
      days = int.tryParse(text);
      if (days == null || days < 1 || days > 365) {
        _toast(context, 'Prazo de 1 a 365 dias.', color: Colors.redAccent);
        return;
      }
    }
    // Se o perfil atual não está entre os que a pessoa pode conceder, não o enviamos.
    final role = widget.roles.any((r) => r.id == _role) ? _role : '';
    Navigator.of(context).pop(_MemberEdit(role, _title.text.trim(), days));
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.member;
    final value = widget.roles.any((r) => r.id == _role) ? _role : '';
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(m.name.isEmpty ? m.email : m.name,
                style: GoogleFonts.rajdhani(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(color: Colors.white),
              decoration: _fieldDecoration('Cargo'),
            ),
            const SizedBox(height: 8),
            const Text('Perfil',
                style: TextStyle(color: Colors.white60, fontSize: 13)),
            _rolePicker(
                roles: widget.roles,
                groupValue: value,
                onChanged: (v) => setState(() => _role = v)),
            TextField(
              controller: _days,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              decoration: _fieldDecoration('Novo prazo em dias (opcional)',
                  hint: 'vazio = mantém o prazo atual'),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _save,
                style: ElevatedButton.styleFrom(
                    backgroundColor: _kPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                child: const Text('Salvar',
                    style: TextStyle(
                        color: Colors.black, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoleSheet extends StatefulWidget {
  final _Role? existing;
  final _Role? copyFrom;
  final List<_Perm> catalog;
  const _RoleSheet({this.existing, this.copyFrom, required this.catalog});

  @override
  State<_RoleSheet> createState() => _RoleSheetState();
}

class _RoleSheetState extends State<_RoleSheet> {
  late final TextEditingController _name;
  late final TextEditingController _desc;
  late final Set<String> _perms;
  late bool _expiry;
  String? _problem;

  @override
  void initState() {
    super.initState();
    final base = widget.existing ?? widget.copyFrom;
    _name = TextEditingController(text: widget.existing?.name ?? '');
    _desc = TextEditingController(text: base?.description ?? '');
    _perms = {...(base?.permissions ?? const ['read']), 'read'};
    _expiry = base?.expiryRequired ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.length < 2) {
      setState(() => _problem = 'Dê um nome ao perfil (2 a 40 letras).');
      return;
    }
    Navigator.of(context).pop(_RoleEditResult(
      name: name,
      description: _desc.text.trim(),
      permissions: kAllPermissions.where(_perms.contains).toList(),
      expiryRequired: _expiry,
    ));
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: const Text('Apagar este perfil?',
            style: TextStyle(color: Colors.white)),
        content: const Text(
            'Só é possível se nenhuma pessoa nem convite usar o perfil. A trilha de auditoria continua com o registro.',
            style: TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Apagar',
                  style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (ok == true && mounted) {
      Navigator.of(context).pop(const _RoleEditResult(delete: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = CompanyContext.current;
    final catalog = widget.catalog.isNotEmpty
        ? widget.catalog
        : kAllPermissions.map((p) => _Perm(p, p, '')).toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.existing == null ? 'Novo perfil' : 'Editar perfil',
                style: GoogleFonts.rajdhani(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              maxLength: 40,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(color: Colors.white),
              decoration: _fieldDecoration('Nome do perfil',
                  hint: 'Ex.: Comitê ESG, Auditoria interna'),
            ),
            TextField(
              controller: _desc,
              maxLength: 200,
              style: const TextStyle(color: Colors.white),
              decoration: _fieldDecoration('Descrição (opcional)'),
            ),
            const SizedBox(height: 4),
            const Text('Permissões',
                style: TextStyle(color: Colors.white60, fontSize: 13)),
            for (final p in catalog)
              SwitchListTile(
                value: _perms.contains(p.id),
                // consultar é sempre ligado; e ninguém concede o que não tem
                onChanged: (p.id == 'read' || !me.has(p.id))
                    ? null
                    : (v) => setState(() {
                          if (v) {
                            _perms.add(p.id);
                          } else {
                            _perms.remove(p.id);
                          }
                        }),
                activeThumbColor: _kPrimary,
                contentPadding: EdgeInsets.zero,
                title: Text(p.label,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600)),
                subtitle: Text(
                    me.has(p.id)
                        ? p.hint
                        : '${p.hint} (você não tem esta permissão)',
                    style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ),
            SwitchListTile(
              value: _expiry,
              onChanged: (v) => setState(() => _expiry = v),
              activeThumbColor: _kPrimary,
              contentPadding: EdgeInsets.zero,
              title: const Text('Acesso sempre com prazo',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w600)),
              subtitle: const Text(
                  'Para auditor ou consultor externo: quem entra com este perfil precisa de data para acabar.',
                  style: TextStyle(color: Colors.white54, fontSize: 12)),
            ),
            if (_problem != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_problem!,
                    style: const TextStyle(color: Colors.redAccent)),
              ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _save,
                style: ElevatedButton.styleFrom(
                    backgroundColor: _kPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                child: const Text('Salvar perfil',
                    style: TextStyle(
                        color: Colors.black, fontWeight: FontWeight.bold)),
              ),
            ),
            if (widget.existing != null)
              Center(
                child: TextButton(
                  onPressed: _delete,
                  child: const Text('Apagar perfil',
                      style: TextStyle(color: Colors.redAccent)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Empresas que eu acesso (qualquer conta) + entrar com código
// ---------------------------------------------------------------------------

class _Access {
  final String companyId;
  final String name;
  final String role;
  final String roleLabel;
  final String title;
  final List<String> permissions;
  final int? expiresAtMs;
  const _Access(this.companyId, this.name, this.role, this.roleLabel,
      this.title, this.permissions, this.expiresAtMs);
}

class MyCompaniesScreen extends StatefulWidget {
  const MyCompaniesScreen({super.key});

  @override
  State<MyCompaniesScreen> createState() => _MyCompaniesScreenState();
}

class _MyCompaniesScreenState extends State<MyCompaniesScreen> {
  final TextEditingController _code = TextEditingController();
  bool _loading = true;
  bool _joining = false;
  String? _error;
  List<_Access> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await AuditService.call('getMyCompanyAccess', {});
      final list = res['memberships'] is List ? res['memberships'] as List : [];
      if (!mounted) return;
      setState(() {
        _items = list.whereType<Map>().map((m) {
          return _Access(
            (m['companyId'] ?? '').toString(),
            (m['companyName'] ?? 'Empresa').toString(),
            (m['role'] ?? '').toString(),
            (m['roleLabel'] ?? '').toString(),
            (m['title'] ?? '').toString(),
            _stringList(m['permissions']),
            (m['expiresAtMs'] as num?)?.toInt(),
          );
        }).toList();
      });
    } catch (e) {
      if (mounted) setState(() => _error = AuditService.errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _join() async {
    final code = _code.text.trim();
    if (code.length < 8) {
      _toast(context, 'Digite o código completo, ex.: AB3CD-EF4GH.',
          color: Colors.redAccent);
      return;
    }
    setState(() => _joining = true);
    try {
      await AuditService.call('acceptCompanyInvite', {'code': code});
      _code.clear();
      if (mounted) {
        _toast(context, 'Pronto! Você entrou na equipe.', color: Colors.green);
      }
      await _load();
    } catch (e) {
      if (mounted) {
        _toast(context, AuditService.errorText(e), color: Colors.redAccent);
      }
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Future<void> _open(_Access a) async {
    CompanyContext.use(ActiveCompany(
        companyId: a.companyId,
        role: a.role,
        roleName: a.roleLabel,
        title: a.title,
        name: a.name,
        permissions: a.permissions,
        expiresAtMs: a.expiresAtMs));
    try {
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => const InventoryHomeScreen(standalone: true)));
    } finally {
      // Ao voltar, a conta volta a ser a própria empresa.
      CompanyContext.reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Empresas que eu acesso',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.grey[900],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: _kCard, borderRadius: BorderRadius.circular(14)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tenho um código de convite',
                    style: GoogleFonts.rajdhani(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text(
                    'Use o mesmo e-mail para o qual o convite foi enviado. O código vale uma vez.',
                    style: TextStyle(color: Colors.white54, fontSize: 12.5)),
                const SizedBox(height: 10),
                TextField(
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  style: GoogleFonts.robotoMono(
                      color: Colors.white, fontSize: 18, letterSpacing: 1.5),
                  decoration: _fieldDecoration('Código', hint: 'AB3CD-EF4GH'),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _joining ? null : _join,
                    style: ElevatedButton.styleFrom(
                        backgroundColor: _kPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 13)),
                    child: _joining
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Entrar na equipe',
                            style: TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text('Minhas empresas',
              style: GoogleFonts.rajdhani(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator(color: _kPrimary)),
            )
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(children: [
                Text(_error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 8),
                OutlinedButton(
                    onPressed: _load, child: const Text('Tentar de novo')),
              ]),
            )
          else if (_items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                  'Você ainda não faz parte da equipe de nenhuma outra empresa.',
                  style: TextStyle(color: Colors.white54)),
            )
          else
            ..._items.map((a) => Container(
                  margin: const EdgeInsets.only(top: 8),
                  decoration: BoxDecoration(
                      color: _kCard, borderRadius: BorderRadius.circular(12)),
                  child: ListTile(
                    onTap: () => _open(a),
                    leading:
                        const Icon(Icons.apartment_outlined, color: _kPrimary),
                    title: Text(a.name,
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w600)),
                    subtitle: Text(
                        '${a.roleLabel}${a.title.isEmpty ? '' : ' · ${a.title}'}${a.expiresAtMs == null ? '' : ' · até ${_dateOf(a.expiresAtMs)}'}',
                        style: const TextStyle(color: Colors.white54)),
                    trailing:
                        const Icon(Icons.chevron_right, color: Colors.white38),
                  ),
                )),
        ],
      ),
    );
  }
}
