// lib/screens/signup/signup_flow_screen.dart
//
// Cadastro pessoal enxuto: nome, CPF (validado na hora), e-mail e senha.
// Celular e endereço são opcionais; o CEP preenche o endereço sozinho.

import 'package:carbon/screens/signup/widgets/signup_widgets.dart';
import 'package:carbon/screens/signup/widgets/vehicle_form_widget.dart';
import 'package:carbon/screens/terms_acceptance_screen.dart';
import 'package:carbon/services/wallet_service.dart';
import 'package:carbon/utils/br_documents.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SignupFlowScreen extends StatefulWidget {
  const SignupFlowScreen({super.key});

  @override
  State<SignupFlowScreen> createState() => _SignupFlowScreenState();
}

class _SignupFlowScreenState extends State<SignupFlowScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;
  User? _createdUser;

  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  bool _acceptedTerms = false;
  bool _obscurePassword = true;
  bool _showAddress = false;
  bool _cpfValid = false;

  // Jornadas escolhidas antes do cadastro (tela "O que você quer fazer primeiro?").
  // O passo de veículo só existe para quem escolheu uma jornada com veículo.
  static const List<String> _vehicleJourneys = [
    'dirigir_ganhar',
    'empresas_frota',
  ];
  List<String> _pendingJourneys = const <String>[];
  bool get _needsVehicleStep =>
      _pendingJourneys.any((journey) => _vehicleJourneys.contains(journey));

  final _nameController = TextEditingController();
  final _cpfController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final AddressControllers _address = AddressControllers();

  final _cpfFormatter = MaskTextInputFormatter(
      mask: '###.###.###-##', filter: {"#": RegExp(r'[0-9]')});
  final _phoneFormatter = PhoneInputFormatter();

  @override
  void initState() {
    super.initState();
    _cpfController.addListener(_onCpfChanged);
    _loadPendingJourneys();
  }

  @override
  void dispose() {
    _cpfController.removeListener(_onCpfChanged);
    _pageController.dispose();
    _nameController.dispose();
    _cpfController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _address.dispose();
    super.dispose();
  }

  void _onCpfChanged() {
    final valid = isValidCpf(_cpfController.text);
    if (valid != _cpfValid) setState(() => _cpfValid = valid);
  }

  Future<void> _loadPendingJourneys() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final pending = prefs.getStringList('pendingJourneySelection') ?? [];
      if (mounted) setState(() => _pendingJourneys = pending);
    } catch (e) {
      debugPrint('Erro ao ler jornadas escolhidas: $e');
    }
  }

  /// Grava a escolha de jornadas no cadastro do usuário. Nunca lança erro:
  /// falhar aqui não pode derrubar a criação da conta.
  Future<void> _saveJourneySelection(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final pending = prefs.getStringList('pendingJourneySelection') ?? [];
      await FirebaseFirestore.instance.collection('users').doc(userId).set({
        'discoveryData': {
          'initialJourneySelection': pending,
          'answeredAt': FieldValue.serverTimestamp(),
        },
      }, SetOptions(merge: true));
      await prefs.remove('pendingJourneySelection');
    } catch (e) {
      debugPrint('Erro ao salvar a escolha de jornadas: $e');
    }
  }

  /// Termina o cadastro e volta à raiz: o AuthGate abre a casca de segmentos.
  void _finishSignup() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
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
        return 'Este e-mail já tem cadastro. Tente entrar ou recuperar a senha.';
      case 'weak-password':
        return 'Senha fraca. Use pelo menos 6 caracteres.';
      case 'invalid-email':
        return 'O formato do e-mail é inválido.';
      case 'network-request-failed':
        return 'Sem conexão. Verifique a internet e tente de novo.';
      default:
        return e.message ?? 'Não foi possível criar a conta.';
    }
  }

  Future<void> _submit() async {
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) {
      // Se o erro está no endereço (escondido), abre o bloco.
      if (!_showAddress && !_address.isEmpty) setState(() => _showAddress = true);
      return;
    }
    if (!_acceptedTerms) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('Você precisa aceitar os Termos de Uso para continuar.'),
          backgroundColor: Colors.orangeAccent));
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _isLoading = true);

    try {
      final userCredential =
          await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
      );
      _createdUser = userCredential.user;
      if (_createdUser == null) {
        throw Exception('Falha ao criar usuário na autenticação.');
      }

      final userId = _createdUser!.uid;
      final phoneDigits = onlyDigits(_phoneController.text);

      final Map<String, dynamic> userData = {
        'uid': userId,
        'fullName': _nameController.text.trim(),
        'cpf': onlyDigits(_cpfController.text),
        'email': _createdUser!.email,
        'createdAt': FieldValue.serverTimestamp(),
        'accountType': 'PF',
        'isAdmin': false,
      };
      if (phoneDigits.isNotEmpty) userData['phone'] = phoneDigits;
      if (!_address.isEmpty) userData['address'] = _address.toMap();

      await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .set(userData);
      await WalletService().initializeWallet(userId);

      // Conta criada. A partir daqui nada pode apagar o usuário.
      final needsVehicle = _needsVehicleStep;
      await _saveJourneySelection(userId);

      if (needsVehicle) {
        _pageController.nextPage(
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeInOut);
      } else {
        // Voos, obras, mata ou reciclagem: não pede veículo.
        _finishSignup();
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_authErrorMessage(e)),
            backgroundColor: kSignupError));
      }
    } catch (e) {
      if (_createdUser != null) {
        await _createdUser!.delete().catchError(
            (err) => debugPrint("Falha crítica ao reverter usuário: $err"));
        _createdUser = null;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro no cadastro: ${e.toString()}'),
            backgroundColor: kSignupError));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _goToPreviousPage() {
    _pageController.previousPage(
        duration: const Duration(milliseconds: 400), curve: Curves.easeInOut);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
            _needsVehicleStep
                ? 'Criar conta - Passo ${_currentPage + 1} de 2'
                : 'Criar conta',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.grey[900],
        leading: _currentPage == 0
            ? BackButton(onPressed: () => Navigator.of(context).pop())
            : IconButton(
                icon: const Icon(Icons.arrow_back_ios_new),
                onPressed: _goToPreviousPage),
      ),
      body: PageView(
        controller: _pageController,
        physics: const NeverScrollableScrollPhysics(),
        onPageChanged: (page) => setState(() => _currentPage = page),
        children: [
          _buildFormPage(),
          if (_createdUser != null)
            VehicleFormWidget(
                userId: _createdUser!.uid,
                accountType: 'PF',
                // O veículo pode ser cadastrado depois, na aba Veículos.
                onSkip: _finishSignup)
          else
            const Center(child: Text("Erro: usuário não criado."))
        ],
      ),
    );
  }

  Widget _buildFormPage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Vamos começar',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.rajdhani(
                      color: kSignupPrimary,
                      fontSize: 26,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              const Text('Só o essencial. Leva menos de um minuto.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white60)),
              const SizedBox(height: 24),
              TextFormField(
                controller: _nameController,
                enabled: !_isLoading,
                style: const TextStyle(color: Colors.white),
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                decoration: signupInputDecoration(
                    label: 'Nome completo*', icon: Icons.person_outline),
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (t.isEmpty) return 'Obrigatório';
                  if (!t.contains(' ')) return 'Informe nome e sobrenome';
                  return null;
                },
              ),
              const SizedBox(height: 15),
              TextFormField(
                controller: _cpfController,
                enabled: !_isLoading,
                style: const TextStyle(color: Colors.white),
                keyboardType: TextInputType.number,
                inputFormatters: [_cpfFormatter],
                textInputAction: TextInputAction.next,
                decoration: signupInputDecoration(
                    label: 'CPF*',
                    icon: Icons.badge_outlined,
                    suffix: signupStatusSuffix(loading: false, valid: _cpfValid)),
                validator: (v) {
                  final digits = onlyDigits(v ?? '');
                  if (digits.isEmpty) return 'Obrigatório';
                  if (digits.length < 11) return 'CPF incompleto';
                  return isValidCpf(digits) ? null : 'CPF inválido';
                },
              ),
              const SizedBox(height: 15),
              TextFormField(
                controller: _emailController,
                enabled: !_isLoading,
                style: const TextStyle(color: Colors.white),
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                decoration: signupInputDecoration(
                    label: 'E-mail*', icon: Icons.alternate_email),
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
                textInputAction: TextInputAction.next,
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
              const SizedBox(height: 15),
              TextFormField(
                controller: _phoneController,
                enabled: !_isLoading,
                style: const TextStyle(color: Colors.white),
                keyboardType: TextInputType.phone,
                inputFormatters: [_phoneFormatter],
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.telephoneNumber],
                decoration: signupInputDecoration(
                    label: 'Celular (opcional)',
                    icon: Icons.phone_android_outlined),
                validator: (v) {
                  final digits = onlyDigits(v ?? '');
                  if (digits.isEmpty) return null;
                  return digits.length >= 10 ? null : 'Telefone incompleto';
                },
              ),
              const SizedBox(height: 18),
              _buildAddressCard(),
              const SizedBox(height: 22),
              _buildTermsRow(),
              const SizedBox(height: 16),
              if (_isLoading)
                const Center(
                    child: SpinKitWave(color: kSignupPrimary, size: 30.0))
              else
                ElevatedButton.icon(
                  icon: Icon(_needsVehicleStep
                      ? Icons.arrow_forward_ios_rounded
                      : Icons.check_circle_outline),
                  label: Text(_needsVehicleStep
                      ? 'Criar conta e cadastrar veículo'
                      : 'Criar conta'),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: kSignupPrimary,
                      foregroundColor: Colors.black87,
                      disabledBackgroundColor: Colors.grey[800],
                      padding: const EdgeInsets.symmetric(vertical: 15)),
                  onPressed: _acceptedTerms ? _submit : null,
                ),
              if (!_acceptedTerms && !_isLoading) ...[
                const SizedBox(height: 8),
                const Text('Aceite os Termos de Uso para continuar.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white38, fontSize: 12)),
              ],
            ],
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
                  const Icon(Icons.home_outlined,
                      color: kSignupPrimary, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Endereço (opcional)',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600)),
                        Text(
                            !_address.isEmpty && _address.summary.isNotEmpty
                                ? _address.summary
                                : 'Digite o CEP e o endereço é preenchido sozinho',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white54, fontSize: 12)),
                      ],
                    ),
                  ),
                  Icon(_showAddress ? Icons.expand_less : Icons.expand_more,
                      color: Colors.white54),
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
                        controllers: _address, enabled: !_isLoading),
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
