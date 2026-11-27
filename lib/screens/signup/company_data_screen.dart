// lib/screens/signup/company_data_screen.dart
//
// Cadastro empresarial: a pessoa digita o CNPJ e a razão social, o ramo, o
// telefone e o endereço vêm preenchidos da Receita Federal (via BrasilAPI).

import 'package:carbon/screens/signup/journey_selection_screen.dart';
import 'package:carbon/screens/signup/widgets/signup_widgets.dart';
import 'package:carbon/screens/terms_acceptance_screen.dart';
import 'package:carbon/services/br_lookup_service.dart';
import 'package:carbon/services/email_verification.dart';
import 'package:carbon/services/signup_gate.dart';
import 'package:carbon/services/wallet_service.dart';
import 'package:carbon/utils/br_documents.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';

enum _CnpjLookup { idle, loading, found, notFound, error }

class CompanyDataScreen extends StatefulWidget {
  const CompanyDataScreen({super.key});
  @override
  State<CompanyDataScreen> createState() => _CompanyDataScreenState();
}

class _CompanyDataScreenState extends State<CompanyDataScreen> {
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  bool _acceptedTerms = false;
  bool _obscurePassword = true;
  bool _showAddress = false;

  final _cnpjController = TextEditingController();
  final _companyNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _contactNameController = TextEditingController();
  final _contactRoleController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final AddressControllers _address = AddressControllers();

  String? _selectedBusinessSector;
  String? _sectorSuggestionNote;
  String _tradeName = '';

  _CnpjLookup _lookup = _CnpjLookup.idle;
  CnpjInfo? _info;
  String _lastLookedUp = '';

  final Map<String, String> _businessSectors = {
    'concretagem': 'Concretagem / Construção Civil',
    'transporte_logistica': 'Transporte / Logística',
    'agronegocio': 'Agronegócio',
    'mineracao': 'Mineração',
    'florestal': 'Florestal / Papel e Celulose',
    'reciclagem': 'Reciclagem / Resíduos',
    'farmaceutica': 'Farmacêutica / Saúde',
    'quimica': 'Química / Fragrâncias / Cosméticos',
    'alimentos_bebidas': 'Alimentos e Bebidas',
    'industria_geral': 'Indústria em geral',
    'outro': 'Outro',
  };

  final _cnpjFormatter = CnpjInputFormatter();
  final _phoneFormatter = PhoneInputFormatter();

  @override
  void initState() {
    super.initState();
    _cnpjController.addListener(_onCnpjChanged);
  }

  @override
  void dispose() {
    _cnpjController.removeListener(_onCnpjChanged);
    _cnpjController.dispose();
    _companyNameController.dispose();
    _phoneController.dispose();
    _contactNameController.dispose();
    _contactRoleController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _address.dispose();
    super.dispose();
  }

  void _onCnpjChanged() {
    final value = onlyAlphanumeric(_cnpjController.text);
    if (value.length < 14) {
      if (_lookup != _CnpjLookup.idle) {
        setState(() {
          _lookup = _CnpjLookup.idle;
          _info = null;
        });
      }
      _lastLookedUp = '';
      return;
    }
    if (value == _lastLookedUp) return;
    _lastLookedUp = value;
    if (!isValidCnpj(value)) {
      setState(() => _lookup = _CnpjLookup.idle);
      return;
    }
    _fetchCnpj(value);
  }

  Future<void> _fetchCnpj(String cnpj) async {
    setState(() => _lookup = _CnpjLookup.loading);
    try {
      final info = await BrLookupService.fetchCnpj(cnpj);
      if (!mounted || cnpj != _lastLookedUp) return;
      if (info == null) {
        setState(() {
          _lookup = _CnpjLookup.notFound;
          _info = null;
          _showAddress = true;
        });
        return;
      }
      _applyCnpjInfo(info);
    } on BrLookupException {
      if (!mounted || cnpj != _lastLookedUp) return;
      setState(() {
        _lookup = _CnpjLookup.error;
        _info = null;
        _showAddress = true;
      });
    }
  }

  void _applyCnpjInfo(CnpjInfo info) {
    if (info.legalName.isNotEmpty) _companyNameController.text = info.legalName;
    if (info.phoneDigits.length >= 10) {
      _phoneController.text = formatPhoneDigits(info.phoneDigits);
    }
    _address.fill(info.address);

    final suggested = BrLookupService.suggestSectorFromCnae(info.cnaeCode);
    setState(() {
      _info = info;
      _tradeName = info.tradeName;
      _lookup = _CnpjLookup.found;
      _showAddress = false;
      if (suggested != null) {
        _selectedBusinessSector = suggested;
        _sectorSuggestionNote = info.cnaeDescription.isNotEmpty
            ? 'Sugerido pela atividade principal: ${info.cnaeDescription}'
            : null;
      } else {
        _sectorSuggestionNote = null;
      }
    });
  }

  Future<void> _openTerms() async {
    if (_isLoading) return;
    final accepted = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (ctx) => const TermsAcceptanceScreen()));
    if (accepted == true && mounted) setState(() => _acceptedTerms = true);
  }

  String _authErrorMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return 'Este e-mail já está cadastrado para outra conta.';
      case 'weak-password':
        return 'Senha fraca. Use pelo menos 6 caracteres.';
      case 'invalid-email':
        return 'O formato do e-mail é inválido.';
      case 'network-request-failed':
        return 'Sem conexão. Verifique a internet e tente de novo.';
      default:
        return e.message ?? 'Erro durante o cadastro da autenticação.';
    }
  }

  Future<void> _submit() async {
    final isValid = _formKey.currentState?.validate() ?? false;
    FocusScope.of(context).unfocus();
    if (!isValid) return;
    if (!_address.isComplete) {
      setState(() => _showAddress = true);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Complete o endereço da empresa: CEP, rua, número, bairro, cidade e UF.'),
          backgroundColor: Colors.orangeAccent));
      return;
    }
    if (!_acceptedTerms) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('Você precisa aceitar os Termos de Uso para continuar.'),
          backgroundColor: Colors.orangeAccent));
      return;
    }

    setState(() => _isLoading = true);
    User? createdUser;

    try {
      signupInProgress.value = true;
      final userCredential =
          await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
      );
      createdUser = userCredential.user;
      if (createdUser == null) {
        throw Exception('Falha ao criar conta de autenticação empresarial.');
      }
      final userId = createdUser.uid;
      final phoneDigits = onlyDigits(_phoneController.text);

      final Map<String, dynamic> companyData = {
        'uid': userId,
        'email': _emailController.text.trim(),
        'fullName': _companyNameController.text.trim(),
        'cnpj': onlyAlphanumeric(_cnpjController.text),
        'accountType': 'PJ',
        'companyId': userId,
        'businessSector': _selectedBusinessSector,
        'phone': phoneDigits,
        'address': _address.toMap(),
        'contactName': _contactNameController.text.trim(),
        'contactRole': _contactRoleController.text.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      };
      if (_tradeName.isNotEmpty) companyData['tradeName'] = _tradeName;
      if (_lookup == _CnpjLookup.found) {
        // Registra que os dados vieram da consulta pública, para auditoria.
        companyData['cnpjLookup'] = {
          'source': 'brasilapi',
          'status': _info?.status ?? '',
          'checkedAt': FieldValue.serverTimestamp(),
        };
      }

      await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .set(companyData);
      await WalletService().initializeWallet(userId);
      await sendVerificationEmail(createdUser);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Conta empresarial para ${_companyNameController.text.trim()} criada!'),
          backgroundColor: Colors.green));
      Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) =>
                JourneySelectionScreen(user: createdUser!, isCompany: true),
          ));
    } on FirebaseAuthException catch (err) {
      signupInProgress.value = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_authErrorMessage(err)),
            backgroundColor: kSignupError));
      }
    } catch (err) {
      signupInProgress.value = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro inesperado ao salvar dados da empresa: $err'),
            backgroundColor: kSignupError));
      }
      if (createdUser != null) {
        try {
          await createdUser.delete();
        } catch (e) {
          debugPrint("Falha ao reverter usuário de autenticação: $e");
        }
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget? _cnpjNotice() {
    switch (_lookup) {
      case _CnpjLookup.found:
        final info = _info;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SignupNotice(
                icon: Icons.verified_outlined,
                color: kSignupOk,
                text:
                    'Dados da Receita Federal preenchidos. Confira e ajuste o que precisar.'),
            if (info != null && !info.isActive) ...[
              const SizedBox(height: 8),
              SignupNotice(
                  icon: Icons.warning_amber_rounded,
                  color: kSignupWarn,
                  text:
                      'Situação cadastral deste CNPJ: ${info.status}. Confira se o número está correto.'),
            ],
          ],
        );
      case _CnpjLookup.notFound:
        return const SignupNotice(
            icon: Icons.info_outline,
            color: kSignupWarn,
            text:
                'Não encontrei este CNPJ na consulta pública. Preencha os dados manualmente.');
      case _CnpjLookup.error:
        return const SignupNotice(
            icon: Icons.cloud_off_outlined,
            color: kSignupWarn,
            text:
                'Não consegui consultar o CNPJ agora. Preencha os dados manualmente.');
      case _CnpjLookup.idle:
      case _CnpjLookup.loading:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final notice = _cnpjNotice();
    return Scaffold(
      appBar: AppBar(
        title: Text('Cadastro Empresarial',
            style: GoogleFonts.rajdhani(
                fontWeight: FontWeight.w600, color: Colors.white)),
        backgroundColor: Colors.grey[900],
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 15.0),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('Dados da Empresa',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.rajdhani(
                        color: kSignupPrimary,
                        fontSize: 26,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                const Text('Digite o CNPJ e a gente preenche o resto.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white60)),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _cnpjController,
                  enabled: !_isLoading,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white),
                  keyboardType: TextInputType.text,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [_cnpjFormatter],
                  textInputAction: TextInputAction.next,
                  decoration: signupInputDecoration(
                    label: 'CNPJ*',
                    icon: Icons.badge_outlined,
                    suffix: signupStatusSuffix(
                        loading: _lookup == _CnpjLookup.loading,
                        valid: isValidCnpj(_cnpjController.text)),
                  ),
                  validator: (v) {
                    final value = onlyAlphanumeric(v ?? '');
                    if (value.isEmpty) return 'Obrigatório';
                    if (value.length < 14) return 'CNPJ incompleto';
                    return isValidCnpj(value) ? null : 'CNPJ inválido';
                  },
                ),
                if (notice != null) ...[
                  const SizedBox(height: 10),
                  notice.animate().fadeIn(duration: 250.ms),
                ],
                const SizedBox(height: 15),
                TextFormField(
                  controller: _companyNameController,
                  enabled: !_isLoading,
                  style: const TextStyle(color: Colors.white),
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.organizationName],
                  decoration: signupInputDecoration(
                      label: 'Razão Social*', icon: Icons.business_outlined),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                ),
                const SizedBox(height: 15),
                DropdownButtonFormField<String>(
                  key: ValueKey<String?>(_selectedBusinessSector),
                  initialValue: _selectedBusinessSector,
                  hint: const Text('Selecione o Ramo de Atividade'),
                  style: const TextStyle(color: Colors.white),
                  dropdownColor: Colors.grey[850],
                  isExpanded: true,
                  decoration: signupInputDecoration(
                      label: 'Ramo de Atividade*',
                      icon: Icons.corporate_fare_outlined,
                      helper: _sectorSuggestionNote),
                  items: _businessSectors.entries
                      .map((entry) => DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value,
                              overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: _isLoading
                      ? null
                      : (value) => setState(() {
                            _selectedBusinessSector = value;
                            _sectorSuggestionNote = null;
                          }),
                  validator: (v) => v == null ? 'Obrigatório' : null,
                ),
                const SizedBox(height: 15),
                TextFormField(
                  controller: _phoneController,
                  enabled: !_isLoading,
                  style: const TextStyle(color: Colors.white),
                  keyboardType: TextInputType.phone,
                  inputFormatters: [_phoneFormatter],
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  decoration: signupInputDecoration(
                      label: 'Telefone comercial*',
                      icon: Icons.phone_outlined),
                  validator: (v) {
                    final digits = onlyDigits(v ?? '');
                    if (digits.isEmpty) return 'Obrigatório';
                    return digits.length >= 10 ? null : 'Telefone incompleto';
                  },
                ),
                const SizedBox(height: 15),
                TextFormField(
                  controller: _contactNameController,
                  enabled: !_isLoading,
                  style: const TextStyle(color: Colors.white),
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.name],
                  decoration: signupInputDecoration(
                      label: 'Nome do responsável*',
                      icon: Icons.person_outline),
                  validator: (v) => (v == null || v.trim().length < 3)
                      ? 'Informe o nome do responsável'
                      : null,
                ),
                const SizedBox(height: 15),
                TextFormField(
                  controller: _contactRoleController,
                  enabled: !_isLoading,
                  style: const TextStyle(color: Colors.white),
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.jobTitle],
                  decoration: signupInputDecoration(
                      label: 'Cargo do responsável*',
                      icon: Icons.work_outline),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                ),
                const SizedBox(height: 18),
                _buildAddressCard(),
                const SizedBox(height: 22),
                Text('Crie o acesso da empresa',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.rajdhani(
                        color: kSignupPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _emailController,
                  enabled: !_isLoading,
                  style: const TextStyle(color: Colors.white),
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.email],
                  decoration: signupInputDecoration(
                      label: 'E-mail de contato e login*',
                      icon: Icons.alternate_email),
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.isEmpty) return 'Obrigatório';
                    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)
                        ? null
                        : 'E-mail inválido';
                  },
                ),
                const SizedBox(height: 15),
                TextFormField(
                  controller: _passwordController,
                  enabled: !_isLoading,
                  style: const TextStyle(color: Colors.white),
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration: signupInputDecoration(
                    label: 'Senha*',
                    icon: Icons.lock_outline,
                    helper: 'Mínimo de 6 caracteres',
                    suffix: IconButton(
                      tooltip:
                          _obscurePassword ? 'Mostrar senha' : 'Ocultar senha',
                      icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          color: kSignupLabel),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                  validator: (v) => (v == null || v.trim().length < 6)
                      ? 'Mínimo 6 caracteres'
                      : null,
                ),
                const SizedBox(height: 22),
                _buildTermsRow(),
                const SizedBox(height: 16),
                _isLoading
                    ? const Center(
                        child:
                            SpinKitFadingCube(color: kSignupPrimary, size: 40.0))
                    : ElevatedButton.icon(
                        icon: const Icon(Icons.app_registration_rounded),
                        label: const Text('Criar Conta e Avançar'),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: kSignupPrimary,
                            foregroundColor: Colors.black87,
                            disabledBackgroundColor: Colors.grey[800],
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            textStyle: GoogleFonts.poppins(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        onPressed: _acceptedTerms ? _submit : null,
                      ),
                if (!_acceptedTerms && !_isLoading) ...[
                  const SizedBox(height: 8),
                  const Text('Aceite os Termos de Uso para continuar.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white38, fontSize: 12)),
                ],
                const SizedBox(height: 20),
              ],
            ).animate().fadeIn(duration: 300.ms),
          ),
        ),
      ),
    );
  }

  Widget _buildAddressCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(8),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey[800]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _isLoading
                ? null
                : () => setState(() => _showAddress = !_showAddress),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  const Icon(Icons.location_on_outlined,
                      color: kSignupPrimary, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Endereço da empresa*',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600)),
                        Text(
                            !_address.isEmpty && _address.summary.isNotEmpty
                                ? _address.summary
                                : 'Preenchido pelo CNPJ ou pelo CEP',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white54, fontSize: 12)),
                      ],
                    ),
                  ),
                  Text(_showAddress ? 'Fechar' : 'Editar',
                      style: const TextStyle(
                          color: kSignupPrimary, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: _showAddress
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                    child: AddressFormSection(
                        controllers: _address,
                        enabled: !_isLoading,
                        isRequired: true),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _buildTermsRow() {
    return Row(
      children: [
        Checkbox(
          value: _acceptedTerms,
          activeColor: kSignupPrimary,
          onChanged: _isLoading
              ? null
              : (value) {
                  if (_acceptedTerms) {
                    setState(() => _acceptedTerms = false);
                  } else {
                    _openTerms();
                  }
                },
        ),
        Expanded(
          child: GestureDetector(
            onTap: _isLoading ? null : _openTerms,
            child: Text.rich(
              TextSpan(
                text: 'Li e aceito os ',
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85), fontSize: 13),
                children: const [
                  TextSpan(
                    text: 'Termos de Uso',
                    style: TextStyle(
                        color: kSignupPrimary,
                        fontWeight: FontWeight.bold,
                        decoration: TextDecoration.underline,
                        decorationColor: kSignupPrimary),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
