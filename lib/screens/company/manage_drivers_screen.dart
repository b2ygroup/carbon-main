// lib/screens/company/manage_drivers_screen.dart
//
// Gestão de motoristas da empresa: próprios (CLT/agregados da casa) e
// terceiros (de outra transportadora). Permite cadastrar, editar tipo/telefone
// e ativar/desativar o acesso sem apagar o histórico de viagens.
import 'dart:async';
import 'dart:math';

import 'package:carbon/screens/fleet/fleet_format.dart';
import 'package:carbon/screens/fleet/fleet_trips_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

class ManageDriversScreen extends StatefulWidget {
  final String companyId;
  final String companyName;

  const ManageDriversScreen({
    super.key,
    required this.companyId,
    required this.companyName,
  });

  @override
  State<ManageDriversScreen> createState() => _ManageDriversScreenState();
}

class _ManageDriversScreenState extends State<ManageDriversScreen> {
  static const Color primaryColor = Color(0xFF00BFFF);
  static final Color errorColor = Colors.redAccent[100]!;

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _stream;
  String _filter = 'all'; // all | own | third_party | inactive

  // Veículos da frota da empresa (para atribuir ao motorista).
  List<_FleetVehicle> _vehicles = const [];
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _vehiclesSub;

  @override
  void dispose() {
    _vehiclesSub?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _vehiclesSub = FirebaseFirestore.instance
        .collection('vehicles')
        .where('userId', isEqualTo: widget.companyId)
        .snapshots()
        .listen((snap) {
      final list = snap.docs.map((d) => _FleetVehicle.fromDoc(d.id, d.data())).toList()
        ..sort((a, b) => a.label.compareTo(b.label));
      if (mounted) setState(() => _vehicles = list);
    }, onError: (Object e) {
      debugPrint('[ManageDrivers] veículos da frota indisponíveis: $e');
    });
    // Sem orderBy: não exige índice composto; a ordenação é feita no app.
    _stream = FirebaseFirestore.instance
        .collection('users')
        .where('companyId', isEqualTo: widget.companyId)
        .snapshots();
  }

  // ---------------------------------------------------------------- helpers

  String _friendlyAuthError(Object e) {
    if (e is FirebaseFunctionsException) {
      switch (e.code) {
        case 'unavailable':
        case 'deadline-exceeded':
          return 'Sem conexão com o servidor. Confira a internet e tente de novo.';
        case 'unauthenticated':
          return 'Sua sessão expirou. Entre novamente com a conta da empresa.';
        case 'not-found':
        case 'internal':
        case 'unknown':
          if ((e.message ?? '').isEmpty || e.message == 'INTERNAL') {
            return 'O servidor ainda não está pronto para esta ação. Tente de novo em alguns minutos.';
          }
      }
      return e.message ?? 'Não foi possível concluir. Tente de novo.';
    }
    if (e is FirebaseException && e.code == 'permission-denied') {
      return 'Sem permissão para salvar. Entre novamente com a conta da empresa.';
    }
    return 'Não foi possível concluir. Tente de novo. ($e)';
  }

  void _toast(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? errorColor : Colors.green,
    ));
  }

  Future<void> _callUpdate(Map<String, dynamic> payload) async {
    await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
        .httpsCallable('updateDriver')
        .call<dynamic>(payload);
  }

  _FleetVehicle? _vehicleById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final v in _vehicles) {
      if (v.id == id) return v;
    }
    return null;
  }

  // Senha temporária legível (sem 0/O, 1/l/I) para o gestor repassar ao motorista.
  String _generatePassword() {
    const chars = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    return List.generate(8, (_) => chars[r.nextInt(chars.length)]).join();
  }

  Future<void> _callAssign(String driverId, String? vehicleId) async {
    await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
        .httpsCallable('assignVehicle')
        .call<dynamic>({'driverId': driverId, 'vehicleId': vehicleId});
  }

  Future<void> _showAssignDialog(String driverId, Map<String, dynamic> data) async {
    final current = (data['assignedVehicleId'] ?? '').toString();
    String? selected = current.isEmpty ? null : current;
    bool isSaving = false;
    final name = (data['fullName'] ?? 'Motorista').toString();

    Widget option({
      required bool isSelected,
      required IconData icon,
      required String title,
      String? subtitle,
      required VoidCallback onTap,
    }) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: isSelected ? primaryColor : Colors.white54),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        subtitle: subtitle == null
            ? null
            : Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
        trailing: Icon(
          isSelected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          color: isSelected ? primaryColor : Colors.white38,
        ),
        onTap: onTap,
      );
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: Colors.grey[900],
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Veículo de $name',
              style: GoogleFonts.orbitron(color: primaryColor, fontSize: 14)),
          content: SizedBox(
            width: double.maxFinite,
            child: _vehicles.isEmpty
                ? const Text(
                    'Sua frota ainda não tem veículos. Cadastre um veículo em "Gestão de Frota" para poder atribuí-lo.',
                    style: TextStyle(color: Colors.white70))
                : ListView(
                    shrinkWrap: true,
                    children: [
                      const Text(
                        'O veículo atribuído fica reservado para este motorista: só ele (ou você) consegue iniciar viagem nele. Sem atribuição, o motorista escolhe qualquer veículo livre da frota.',
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                      const SizedBox(height: 6),
                      option(
                        isSelected: selected == null,
                        icon: Icons.swap_horiz,
                        title: 'Sem veículo fixo',
                        subtitle: 'Escolhe um veículo disponível ao iniciar a viagem',
                        onTap: () => setDialogState(() => selected = null),
                      ),
                      for (final v in _vehicles)
                        option(
                          isSelected: selected == v.id,
                          icon: Icons.local_shipping_outlined,
                          title: v.label,
                          subtitle: [
                            if (v.plate.isNotEmpty) v.plate,
                            if (v.assignedDriverId != null && v.assignedDriverId != driverId)
                              'Reservado para ${v.assignedDriverName ?? 'outro motorista'} (a reserva passa para $name)',
                          ].join(' · '),
                          onTap: () => setDialogState(() => selected = v.id),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar', style: TextStyle(color: Colors.white70)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor, foregroundColor: Colors.black),
              onPressed: isSaving || _vehicles.isEmpty
                  ? null
                  : () async {
                      if ((selected ?? '') == current) {
                        Navigator.of(ctx).pop();
                        return;
                      }
                      setDialogState(() => isSaving = true);
                      try {
                        await _callAssign(driverId, selected);
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        _toast(selected == null
                            ? 'Veículo liberado. $name escolhe um disponível.'
                            : 'Veículo atribuído a $name.');
                      } catch (e) {
                        setDialogState(() => isSaving = false);
                        _toast(_friendlyAuthError(e), error: true);
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                  : const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------- envio do acesso

  // Telefone digitado -> número de WhatsApp com DDI (null se não der para usar).
  String? _whatsAppNumber(String raw) {
    var d = raw.replaceAll(RegExp(r'\D'), '');
    d = d.replaceFirst(RegExp(r'^0+'), '');
    if (d.length == 10 || d.length == 11) d = '55$d';
    if ((d.length == 12 || d.length == 13) && d.startsWith('55')) return d;
    return null;
  }

  String _firstName(String full) {
    final parts = full.trim().split(RegExp(r'\s+'));
    return parts.isEmpty || parts.first.isEmpty ? 'motorista' : parts.first;
  }

  String _accessMessage({
    required String name,
    required String email,
    required String password,
    String? vehicleLabel,
    bool reset = false,
    bool emoji = true,
  }) {
    String ic(String s) => emoji ? '$s ' : '';
    final b = StringBuffer()
      ..writeln(
          'Olá, ${_firstName(name)}! ${reset ? 'Sua nova senha do' : 'Seu acesso ao'} B2Y Carbon (${widget.companyName}) ${reset ? 'está abaixo.' : 'está pronto.'}')
      ..writeln()
      ..writeln('${ic('📲')}Baixe o app: https://appcarbon.com.br/baixar/')
      ..writeln('${ic('✉️')}E-mail: $email')
      ..writeln('${ic('🔑')}Senha temporária: $password');
    if (vehicleLabel != null) b.writeln('${ic('🚚')}Seu veículo: $vehicleLabel');
    b
      ..writeln()
      ..write(
          'Como usar: entre no app, escolha o veículo, fotografe a placa e o hodômetro e inicie a viagem. Ao chegar, encerre a viagem no app.');
    return b.toString();
  }

  Future<bool> _openExternal(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  // Mostra login e senha (a senha só aparece agora) e deixa o gestor enviar
  // por WhatsApp ou e-mail com a mensagem já pronta.
  Future<void> _showCredentialsDialog({
    required String driverId,
    required String name,
    required String email,
    required String password,
    String phone = '',
    String? vehicleLabel,
    bool reset = false,
  }) async {
    final phoneController = TextEditingController(text: phone);
    final savedPhone = phone.trim();
    String? phoneError;
    bool delivered = false;
    String? sentNote;

    Widget line(BuildContext ctx, String label, String value, {bool copy = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                  width: 66,
                  child: Text(label,
                      style: const TextStyle(color: Colors.white54, fontSize: 13))),
              Expanded(
                  child: SelectableText(value,
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w600))),
              if (copy)
                IconButton(
                  tooltip: 'Copiar $label',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.copy, size: 18, color: Colors.white54),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: value));
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                          content: Text('$label copiado.'),
                          duration: const Duration(seconds: 2)));
                    }
                  },
                ),
            ],
          ),
        );

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          String message({bool emoji = true}) => _accessMessage(
              name: name,
              email: email,
              password: password,
              vehicleLabel: vehicleLabel,
              reset: reset,
              emoji: emoji);

          Future<void> sendWhatsApp() async {
            final raw = phoneController.text.trim();
            final number = raw.isEmpty ? null : _whatsAppNumber(raw);
            if (raw.isNotEmpty && number == null) {
              setDialogState(() => phoneError =
                  'Número inválido. Use DDD + número, ex.: (11) 98888-7777');
              return;
            }
            setDialogState(() => phoneError = null);
            final text = Uri.encodeComponent(message());
            final url = number == null
                ? 'https://wa.me/?text=$text'
                : 'https://wa.me/$number?text=$text';
            final ok = await _openExternal(Uri.parse(url));
            if (!ok) {
              _toast(
                  'Não consegui abrir o WhatsApp. Toque em "Copiar mensagem" e cole na conversa.',
                  error: true);
              return;
            }
            // Guarda o número no cadastro do motorista se o gestor acabou de digitar.
            if (number != null && raw != savedPhone) {
              unawaited(_callUpdate({'driverId': driverId, 'phone': raw})
                  .catchError((Object _) {}));
            }
            setDialogState(() {
              delivered = true;
              sentNote = number == null
                  ? 'WhatsApp aberto: escolha o contato do motorista e envie.'
                  : 'WhatsApp aberto com a mensagem pronta. Toque em enviar.';
            });
          }

          Future<void> sendEmail() async {
            final uri = Uri.parse('mailto:$email'
                '?subject=${Uri.encodeComponent('Seu acesso ao B2Y Carbon')}'
                '&body=${Uri.encodeComponent(message(emoji: false))}');
            final ok = await _openExternal(uri);
            if (!ok) {
              _toast(
                  'Não consegui abrir o e-mail neste aparelho. Toque em "Copiar mensagem" e cole no seu e-mail.',
                  error: true);
              return;
            }
            setDialogState(() {
              delivered = true;
              sentNote = 'E-mail aberto para $email. Toque em enviar.';
            });
          }

          Future<void> copyMessage() async {
            await Clipboard.setData(ClipboardData(text: message()));
            setDialogState(() {
              delivered = true;
              sentNote = 'Mensagem copiada. Cole no WhatsApp, e-mail ou SMS.';
            });
          }

          Future<void> finish() async {
            if (delivered) {
              Navigator.of(ctx).pop();
              return;
            }
            final close = await showDialog<bool>(
              context: ctx,
              builder: (c2) => AlertDialog(
                backgroundColor: Colors.grey[900],
                title: const Text('Ainda não enviou o acesso',
                    style: TextStyle(color: Colors.white)),
                content: const Text(
                  'A senha só aparece agora. Se fechar sem enviar, você pode gerar uma nova senha depois em ⋮ > "Reenviar acesso".',
                  style: TextStyle(color: Colors.white70),
                ),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.of(c2).pop(false),
                      child: const Text('Voltar e enviar')),
                  TextButton(
                      onPressed: () => Navigator.of(c2).pop(true),
                      child: const Text('Fechar mesmo assim')),
                ],
              ),
            );
            if (close == true && ctx.mounted) Navigator.of(ctx).pop();
          }

          return AlertDialog(
            backgroundColor: Colors.grey[900],
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(children: [
              const Icon(Icons.check_circle, color: Colors.greenAccent),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(reset ? 'Nova senha gerada' : 'Acesso criado',
                      style: GoogleFonts.orbitron(color: primaryColor, fontSize: 15))),
            ]),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(10),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          line(ctx, 'Motorista', name),
                          line(ctx, 'E-mail', email, copy: true),
                          line(ctx, 'Senha', password, copy: true),
                          if (vehicleLabel != null) line(ctx, 'Veículo', vehicleLabel),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text('Enviar o acesso ao motorista',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      style: const TextStyle(color: Colors.white),
                      onChanged: (_) {
                        if (phoneError != null) setDialogState(() => phoneError = null);
                      },
                      decoration: _dec('WhatsApp do motorista', hint: '(11) 98888-7777')
                          .copyWith(
                        errorText: phoneError,
                        prefixIcon:
                            const Icon(Icons.phone_iphone, color: Colors.white54),
                        helperText: 'Deixe em branco para escolher o contato no WhatsApp.',
                        helperStyle:
                            const TextStyle(color: Colors.white38, fontSize: 11.5),
                        helperMaxLines: 2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF25D366),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 13)),
                      icon: const Icon(Icons.send, size: 18),
                      label: const Text('Enviar pelo WhatsApp',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: sendWhatsApp,
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          foregroundColor: primaryColor,
                          side: const BorderSide(color: primaryColor),
                          padding: const EdgeInsets.symmetric(vertical: 12)),
                      icon: const Icon(Icons.email_outlined, size: 18),
                      label: const Text('Enviar por e-mail'),
                      onPressed: sendEmail,
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copiar mensagem'),
                      onPressed: copyMessage,
                    ),
                    if (sentNote != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.check, size: 16, color: Colors.greenAccent),
                            const SizedBox(width: 6),
                            Expanded(
                                child: Text(sentNote!,
                                    style: const TextStyle(
                                        color: Colors.greenAccent, fontSize: 12.5))),
                          ],
                        ),
                      ),
                    const SizedBox(height: 10),
                    const Text(
                      'A senha só aparece agora. Se precisar de outra, use ⋮ > "Reenviar acesso" no motorista.',
                      style: TextStyle(color: Colors.white38, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor, foregroundColor: Colors.black),
                onPressed: finish,
                child: const Text('Concluir'),
              ),
            ],
          );
        },
      ),
    );
    phoneController.dispose();
  }

  // Gera outra senha temporária e abre o envio (motorista esqueceu a senha ou
  // o gestor perdeu a mensagem).
  Future<void> _resendAccess(String driverId, Map<String, dynamic> data) async {
    final name = (data['fullName'] ?? 'motorista').toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: const Text('Gerar nova senha?', style: TextStyle(color: Colors.white)),
        content: Text(
          '$name vai entrar com uma senha nova e a senha atual deixa de funcionar. Em seguida você envia a nova por WhatsApp ou e-mail.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Voltar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Gerar nova senha')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('resetDriverPassword')
          .call<dynamic>({'driverId': driverId});
      final m = Map<String, dynamic>.from(res.data as Map);
      if (!mounted) return;
      await _showCredentialsDialog(
        driverId: driverId,
        name: name,
        email: (m['email'] ?? data['email'] ?? '').toString(),
        password: (m['password'] ?? '').toString(),
        phone: (m['phone'] ?? data['phone'] ?? '').toString(),
        vehicleLabel: _vehicleById(data['assignedVehicleId']?.toString())?.labelWithPlate,
        reset: true,
      );
    } catch (e) {
      _toast(_friendlyAuthError(e), error: true);
    }
  }

  // ------------------------------------------------------------- diálogos

  Widget _typeSelector(
      String value, void Function(String) onChanged) {
    Widget opt(String v, String label, IconData icon) {
      final sel = value == v;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => onChanged(v),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: sel ? primaryColor.withAlpha(40) : Colors.white.withAlpha(10),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: sel ? primaryColor : Colors.white24),
            ),
            child: Column(
              children: [
                Icon(icon, color: sel ? primaryColor : Colors.white54),
                const SizedBox(height: 4),
                Text(label,
                    style: TextStyle(
                        color: sel ? primaryColor : Colors.white70, fontSize: 12.5)),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        opt('own', 'Próprio', Icons.badge_outlined),
        const SizedBox(width: 8),
        opt('third_party', 'Terceiro', Icons.handshake_outlined),
      ],
    );
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: const TextStyle(color: Colors.grey),
        hintStyle: const TextStyle(color: Colors.white24),
      );

  Future<void> _showAddDriverDialog() async {
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController();
    final emailController = TextEditingController();
    final passwordController = TextEditingController(text: _generatePassword());
    final phoneController = TextEditingController();
    final thirdController = TextEditingController();
    String type = 'own';
    String? vehicleId;
    bool showPassword = true;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.grey[900],
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text('Adicionar Motorista',
                  style: GoogleFonts.orbitron(color: primaryColor, fontSize: 16)),
              content: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _typeSelector(type, (v) => setDialogState(() => type = v)),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: nameController,
                        style: const TextStyle(color: Colors.white),
                        textCapitalization: TextCapitalization.words,
                        decoration: _dec('Nome completo'),
                        validator: (v) =>
                            (v == null || v.trim().length < 3) ? 'Informe o nome' : null,
                      ),
                      if (type == 'third_party')
                        TextFormField(
                          controller: thirdController,
                          style: const TextStyle(color: Colors.white),
                          textCapitalization: TextCapitalization.words,
                          decoration: _dec('Empresa do terceiro',
                              hint: 'Ex.: Transportes Silva'),
                          validator: (v) => (type == 'third_party' &&
                                  (v == null || v.trim().isEmpty))
                              ? 'Informe a empresa do terceiro'
                              : null,
                        ),
                      TextFormField(
                        controller: phoneController,
                        style: const TextStyle(color: Colors.white),
                        keyboardType: TextInputType.phone,
                        decoration: _dec('WhatsApp do motorista (opcional)', hint: '(11) 98888-7777'),
                      ),
                      TextFormField(
                        controller: emailController,
                        style: const TextStyle(color: Colors.white),
                        decoration: _dec('E-mail de login'),
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        validator: (v) {
                          final t = (v ?? '').trim();
                          return (!t.contains('@') || !t.contains('.'))
                              ? 'E-mail inválido'
                              : null;
                        },
                      ),
                      TextFormField(
                        controller: passwordController,
                        style: const TextStyle(color: Colors.white),
                        decoration: _dec('Senha temporária (mín. 6)').copyWith(
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Gerar outra senha',
                                icon: const Icon(Icons.refresh, color: Colors.white54),
                                onPressed: () => setDialogState(() =>
                                    passwordController.text = _generatePassword()),
                              ),
                              IconButton(
                                tooltip: showPassword ? 'Ocultar' : 'Mostrar',
                                icon: Icon(
                                    showPassword ? Icons.visibility_off : Icons.visibility,
                                    color: Colors.white54),
                                onPressed: () =>
                                    setDialogState(() => showPassword = !showPassword),
                              ),
                            ],
                          ),
                        ),
                        obscureText: !showPassword,
                        validator: (v) =>
                            (v == null || v.length < 6) ? 'Mínimo 6 caracteres' : null,
                      ),
                      if (_vehicles.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String?>(
                          key: const ValueKey('add_driver_vehicle'),
                          initialValue: vehicleId,
                          isExpanded: true,
                          dropdownColor: Colors.grey[850],
                          style: const TextStyle(color: Colors.white),
                          decoration: _dec('Veículo do motorista (opcional)'),
                          items: [
                            const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('Sem veículo fixo — escolhe ao iniciar',
                                    overflow: TextOverflow.ellipsis)),
                            for (final v in _vehicles)
                              DropdownMenuItem<String?>(
                                  value: v.id,
                                  child: Text(
                                      v.plate.isEmpty ? v.label : '${v.label} · ${v.plate}',
                                      overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setDialogState(() => vehicleId = v),
                        ),
                      ],
                      const SizedBox(height: 10),
                      const Text(
                        'Ao salvar, o login é criado e você envia o acesso ao motorista por WhatsApp ou e-mail, com a mensagem já pronta. Ele entra no app, escolhe o veículo, fotografa a placa e o hodômetro e inicia a viagem.',
                        style: TextStyle(color: Colors.white38, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('Cancelar', style: TextStyle(color: Colors.white70)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor, foregroundColor: Colors.black),
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (!(formKey.currentState?.validate() ?? false)) return;
                          setDialogState(() => isSaving = true);
                          final name = nameController.text.trim();
                          final email = emailController.text.trim();
                          final password = passwordController.text;
                          final phone = phoneController.text.trim();
                          final Map<String, dynamic> created;
                          try {
                            created = await _createDriver(
                              name: name,
                              email: email,
                              password: password,
                              driverType: type,
                              thirdPartyCompany: thirdController.text.trim(),
                              phone: phone,
                              vehicleId: vehicleId,
                            );
                          } catch (e) {
                            setDialogState(() => isSaving = false);
                            _toast(_friendlyAuthError(e), error: true);
                            return;
                          }
                          // O motorista já existe: a partir daqui nada pode esconder a senha.
                          String? vehicleLabel;
                          if (vehicleId != null) {
                            if (created['vehicleAssigned'] == true) {
                              vehicleLabel = _vehicleById(vehicleId)?.labelWithPlate;
                            } else {
                              _toast(
                                  'Motorista criado, mas não foi possível atribuir o veículo: ${created['vehicleError'] ?? 'tente em "Atribuir veículo".'}',
                                  error: true);
                            }
                          }
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (!mounted) return;
                          await _showCredentialsDialog(
                            driverId: (created['driverId'] ?? '').toString(),
                            name: name,
                            email: (created['email'] ?? email).toString(),
                            password: (created['password'] ?? password).toString(),
                            phone: phone,
                            vehicleLabel: vehicleLabel,
                          );
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.black))
                      : const Text('Cadastrar'),
                ),
              ],
            );
          },
        );
      },
    );
    nameController.dispose();
    emailController.dispose();
    passwordController.dispose();
    phoneController.dispose();
    thirdController.dispose();
  }

  Future<void> _showEditDialog(String driverId, Map<String, dynamic> data) async {
    final phoneController =
        TextEditingController(text: (data['phone'] ?? '').toString());
    final thirdController =
        TextEditingController(text: (data['thirdPartyCompany'] ?? '').toString());
    String type = data['driverType'] == 'third_party' ? 'third_party' : 'own';
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: Colors.grey[900],
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text((data['fullName'] ?? 'Motorista').toString(),
              style: GoogleFonts.orbitron(color: primaryColor, fontSize: 15)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _typeSelector(type, (v) => setDialogState(() => type = v)),
                const SizedBox(height: 8),
                if (type == 'third_party')
                  TextField(
                    controller: thirdController,
                    style: const TextStyle(color: Colors.white),
                    decoration: _dec('Empresa do terceiro'),
                  ),
                TextField(
                  controller: phoneController,
                  style: const TextStyle(color: Colors.white),
                  keyboardType: TextInputType.phone,
                  decoration: _dec('Telefone'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar', style: TextStyle(color: Colors.white70)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor, foregroundColor: Colors.black),
              onPressed: isSaving
                  ? null
                  : () async {
                      if (type == 'third_party' && thirdController.text.trim().isEmpty) {
                        _toast('Informe a empresa do terceiro.', error: true);
                        return;
                      }
                      setDialogState(() => isSaving = true);
                      try {
                        await _callUpdate({
                          'driverId': driverId,
                          'driverType': type,
                          'thirdPartyCompany':
                              type == 'third_party' ? thirdController.text.trim() : '',
                          'phone': phoneController.text.trim(),
                        });
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        _toast('Dados atualizados.');
                      } catch (e) {
                        setDialogState(() => isSaving = false);
                        _toast(_friendlyAuthError(e), error: true);
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                  : const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    phoneController.dispose();
    thirdController.dispose();
  }

  Future<void> _toggleActive(String driverId, Map<String, dynamic> data) async {
    final isActive = data['driverActive'] != false;
    final name = (data['fullName'] ?? 'motorista').toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: Text(isActive ? 'Desativar motorista?' : 'Reativar motorista?',
            style: const TextStyle(color: Colors.white)),
        content: Text(
          isActive
              ? '$name não conseguirá mais iniciar viagens. O histórico de viagens, fotos e emissões é mantido. Você pode reativar quando quiser.'
              : '$name voltará a poder iniciar viagens com os veículos da empresa.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Voltar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(isActive ? 'Desativar' : 'Reativar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _callUpdate({'driverId': driverId, 'active': !isActive});
      _toast(isActive ? 'Motorista desativado.' : 'Motorista reativado.');
    } catch (e) {
      _toast(_friendlyAuthError(e), error: true);
    }
  }

  // --------------------------------------------------------------- criação

  // O login é criado no servidor (Admin SDK): sem derrubar a sessão da empresa
  // e com mensagens claras (e-mail repetido, senha fraca...).
  Future<Map<String, dynamic>> _createDriver({
    required String name,
    required String email,
    required String password,
    required String driverType,
    required String thirdPartyCompany,
    required String phone,
    String? vehicleId,
  }) async {
    final res = await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
        .httpsCallable('createDriver')
        .call<dynamic>({
      'name': name,
      'email': email,
      'password': password,
      'driverType': driverType,
      'thirdPartyCompany': thirdPartyCompany,
      'phone': phone,
      if (vehicleId != null) 'vehicleId': vehicleId,
    });
    return Map<String, dynamic>.from(res.data as Map);
  }

  // ------------------------------------------------------------------ build

  Widget _filterBar(int all, int own, int third, int inactive) {
    Widget chip(String key, String label, int n) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            label: Text('$label ($n)'),
            selected: _filter == key,
            onSelected: (_) => setState(() => _filter = key),
            selectedColor: primaryColor.withAlpha(60),
            backgroundColor: Colors.white.withAlpha(12),
            labelStyle: TextStyle(
                color: _filter == key ? primaryColor : Colors.white70, fontSize: 12.5),
            side: BorderSide(color: _filter == key ? primaryColor : Colors.white24),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Row(children: [
        chip('all', 'Todos', all),
        chip('own', 'Próprios', own),
        chip('third_party', 'Terceiros', third),
        chip('inactive', 'Desativados', inactive),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Motoristas — ${widget.companyName}',
            style: GoogleFonts.orbitron(fontSize: 15)),
        backgroundColor: Colors.black.withAlpha(77),
        elevation: 0,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: primaryColor,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Adicionar Motorista'),
        onPressed: _showAddDriverDialog,
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _stream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(
                child: SpinKitFadingCircle(color: primaryColor, size: 40));
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Text('Erro ao carregar motoristas: ${snapshot.error}',
                    style: const TextStyle(color: Colors.redAccent),
                    textAlign: TextAlign.center),
              ),
            );
          }
          // A própria conta da empresa também tem companyId == uid: ela não é motorista.
          final all = (snapshot.data?.docs ?? [])
              .where((d) =>
                  d.id != widget.companyId && d.data()['accountType'] != 'PJ')
              .toList()
            ..sort((a, b) {
              final ta = a.data()['createdAt'];
              final tb = b.data()['createdAt'];
              final ma = ta is Timestamp ? ta.millisecondsSinceEpoch : 0;
              final mb = tb is Timestamp ? tb.millisecondsSinceEpoch : 0;
              return mb.compareTo(ma);
            });

          bool inactive(Map<String, dynamic> d) => d['driverActive'] == false;
          final own = all
              .where((d) =>
                  !inactive(d.data()) && d.data()['driverType'] != 'third_party')
              .length;
          final third = all
              .where((d) =>
                  !inactive(d.data()) && d.data()['driverType'] == 'third_party')
              .length;
          final off = all.where((d) => inactive(d.data())).length;

          final docs = all.where((d) {
            final x = d.data();
            switch (_filter) {
              case 'own':
                return !inactive(x) && x['driverType'] != 'third_party';
              case 'third_party':
                return !inactive(x) && x['driverType'] == 'third_party';
              case 'inactive':
                return inactive(x);
              default:
                return true;
            }
          }).toList();

          return Column(
            children: [
              _filterBar(all.length, own, third, off),
              Expanded(
                child: docs.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            all.isEmpty
                                ? 'Nenhum motorista cadastrado ainda.\nToque em "Adicionar Motorista".'
                                : 'Nenhum motorista neste filtro.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70, fontSize: 16),
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
                        itemCount: docs.length,
                        itemBuilder: (context, index) {
                          final id = docs[index].id;
                          final data = docs[index].data();
                          final active = data['driverActive'] != false;
                          final assigned =
                              _vehicleById(data['assignedVehicleId']?.toString());
                          return Opacity(
                            opacity: active ? 1 : 0.55,
                            child: Card(
                              color: Colors.grey[850]?.withAlpha(200),
                              margin: const EdgeInsets.symmetric(vertical: 6.0),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(color: Colors.grey[700]!, width: 0.8),
                              ),
                              child: ListTile(
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => FleetTripsScreen(
                                      initialRange: 'month',
                                      driverId: id,
                                      title: (data['fullName'] ?? 'Motorista').toString(),
                                    ),
                                  ),
                                ),
                                leading: const CircleAvatar(
                                    backgroundColor: Color(0xFF0D2A26),
                                    child: Icon(Icons.person, color: primaryColor)),
                                title: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                          (data['fullName'] ?? 'Sem nome').toString(),
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold)),
                                    ),
                                    const SizedBox(width: 6),
                                    DriverTypeChip(
                                      type: data['driverType']?.toString(),
                                      company: data['thirdPartyCompany']?.toString(),
                                    ),
                                  ],
                                ),
                                subtitle: Text(
                                  '${data['email'] ?? ''}'
                                  '${(data['phone'] ?? '').toString().isEmpty ? '' : '\n${data['phone']}'}'
                                  '\n${assigned == null ? 'Sem veículo fixo (escolhe ao iniciar)' : 'Veículo: ${assigned.labelWithPlate}'}'
                                  '${active ? '' : '\nDesativado'}',
                                  style: const TextStyle(color: Colors.white70),
                                ),
                                isThreeLine: true,
                                trailing: PopupMenuButton<String>(
                                  color: Colors.grey[850],
                                  iconColor: Colors.white70,
                                  onSelected: (v) {
                                    if (v == 'edit') _showEditDialog(id, data);
                                    if (v == 'assign') _showAssignDialog(id, data);
                                    if (v == 'toggle') _toggleActive(id, data);
                                    if (v == 'resend') _resendAccess(id, data);
                                    if (v == 'trips') {
                                      Navigator.of(context).push(MaterialPageRoute(
                                        builder: (_) => FleetTripsScreen(
                                          initialRange: 'month',
                                          driverId: id,
                                          title: (data['fullName'] ?? 'Motorista')
                                              .toString(),
                                        ),
                                      ));
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                        value: 'trips',
                                        child: Text('Ver viagens',
                                            style: TextStyle(color: Colors.white))),
                                    if (active)
                                      const PopupMenuItem(
                                          value: 'assign',
                                          child: Text('Atribuir veículo',
                                              style: TextStyle(color: Colors.white))),
                                    if (active)
                                      const PopupMenuItem(
                                          value: 'resend',
                                          child: Text('Reenviar acesso (nova senha)',
                                              style: TextStyle(color: Colors.white))),
                                    const PopupMenuItem(
                                        value: 'edit',
                                        child: Text('Editar dados',
                                            style: TextStyle(color: Colors.white))),
                                    PopupMenuItem(
                                        value: 'toggle',
                                        child: Text(active ? 'Desativar' : 'Reativar',
                                            style: TextStyle(
                                                color: active
                                                    ? Colors.redAccent
                                                    : Colors.greenAccent))),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Veículo da frota (só o que a tela de motoristas precisa).
class _FleetVehicle {
  final String id;
  final String label;
  final String plate;
  final String? assignedDriverId;
  final String? assignedDriverName;

  const _FleetVehicle({
    required this.id,
    required this.label,
    required this.plate,
    this.assignedDriverId,
    this.assignedDriverName,
  });

  String get labelWithPlate => plate.isEmpty ? label : '$label · $plate';

  factory _FleetVehicle.fromDoc(String id, Map<String, dynamic> d) {
    final plate = (d['licensePlate'] ?? '').toString();
    var label = '${d['make'] ?? ''} ${d['model'] ?? ''}'.trim();
    if (label.isEmpty) label = (d['nickname'] ?? '').toString();
    if (label.isEmpty) label = plate.isEmpty ? 'Veículo' : plate;
    final assigned = (d['assignedDriverId'] ?? '').toString();
    return _FleetVehicle(
      id: id,
      label: label,
      plate: plate,
      assignedDriverId: assigned.isEmpty ? null : assigned,
      assignedDriverName: d['assignedDriverName']?.toString(),
    );
  }
}
