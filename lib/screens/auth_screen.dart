// lib/screens/auth_screen.dart
//
// Tela de entrada do B2Y Carbon.
//  - Fundo "aurora" animado (luzes que se movem + partículas subindo), que
//    para sozinho quando o aparelho está com "reduzir movimento".
//  - Cartão de vidro com e-mail/senha, botão com brilho e estado de carregando.
//  - Entrada com Google (e Apple no iPhone, quando ligada) e com biometria
//    (Face ID / digital), sempre na conta do e-mail digitado.
//  - Esqueci minha senha, criar conta e contato.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:carbon/screens/onboarding_screen.dart';
import 'package:carbon/services/biometric_login_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform, debugPrint;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show AutofillHints, HapticFeedback, PlatformException, TextInput;
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:url_launcher/url_launcher.dart';

/// Liga o botão "Entrar com Apple" (só iPhone/Mac). Deixe `true` depois de:
/// 1) ativar o provedor Apple no Firebase (Authentication > Sign-in method) e
/// 2) adicionar a capability "Sign in with Apple" no Xcode (Runner > Signing &
/// Capabilities). A Apple exige esse botão quando o app oferece Google.
const bool kAppleSignInEnabled = true;

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _bioReady = false;
  bool _bioAvailable = false;
  String _bioLabel = 'Biometria';

  // Frases que se alternam sob o título.
  static const List<String> _phrases = [
    'Cada quilômetro vira impacto.',
    'Compense, negocie e inspire.',
    'Sua frota, sob controle.',
  ];
  int _phraseIndex = 0;
  Timer? _phraseTimer;

  // Cores
  static const Color primaryColor = Color(0xFF00FFFF);
  static const Color secondaryColor = Color(0xFF00BFFF);
  static const Color mintColor = Color(0xFF00F5D4);
  static const Color backgroundColorEnd = Color(0xFF000D14);
  static const Color cardBackgroundColor = Color(0xFF0A1F2C);
  static const Color cardBorderColor = Color(0xFF005662);
  static const Color labelColor = Color(0xFF88C0D0);
  static const Color textColor = Color(0xFFECEFF4);
  static final Color errorColor = Colors.redAccent[100]!;

  @override
  void initState() {
    super.initState();
    _phraseTimer = Timer.periodic(const Duration(milliseconds: 3600), (_) {
      if (mounted) {
        setState(() => _phraseIndex = (_phraseIndex + 1) % _phrases.length);
      }
    });
    _initBiometric();
  }

  @override
  void dispose() {
    _phraseTimer?.cancel();
    _emailController.removeListener(_refreshBioForEmail);
    _emailController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ biometria

  Future<void> _initBiometric() async {
    final last = await BiometricLoginService.lastEmail();
    if (mounted && last != null && _emailController.text.isEmpty) {
      _emailController.text = last;
    }
    final available = await BiometricLoginService.isAvailable();
    if (!mounted || !available) return;
    final label = await BiometricLoginService.label();
    if (!mounted) return;
    _bioAvailable = true;
    _bioLabel = label;
    // O botão de biometria acompanha o e-mail digitado: só aparece para uma
    // conta que ativou a biometria, e entra exatamente nessa conta.
    _emailController.addListener(_refreshBioForEmail);
    await _refreshBioForEmail();
    if (!_bioReady) return;
    if (BiometricLoginService.autoPromptDone) return;
    BiometricLoginService.autoPromptDone = true;
    final promptedFor = _emailController.text.trim();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    // Se a pessoa já trocou o e-mail digitado, não abre a biometria sozinha.
    if (mounted && _emailController.text.trim() == promptedFor) {
      _loginWithBiometrics();
    }
  }

  Future<void> _refreshBioForEmail() async {
    if (!_bioAvailable) return;
    final on =
        await BiometricLoginService.isEnabledFor(_emailController.text);
    if (!mounted || on == _bioReady) return;
    setState(() => _bioReady = on);
  }

  IconData get _bioIcon =>
      _bioLabel == 'Face ID' ? Icons.face_unlock_outlined : Icons.fingerprint;

  Future<void> _loginWithBiometrics() async {
    if (_isLoading) return;
    final typed = _emailController.text.trim();
    if (typed.isEmpty) {
      _snack('Digite o e-mail da conta que você quer abrir.');
      return;
    }
    if (!await BiometricLoginService.isEnabledFor(typed)) {
      if (!mounted) return;
      setState(() => _bioReady = false);
      _snack(
          'A biometria não está ativada para $typed. Entre com a senha uma vez para ativar.');
      return;
    }
    // Só devolve a senha da conta digitada, nunca a de outra conta.
    final creds = await BiometricLoginService.authenticateAndRead(email: typed);
    if (creds == null || !mounted) return;
    setState(() => _isLoading = true);
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: creds.email,
        password: creds.password,
      );
      HapticFeedback.lightImpact();
    } on FirebaseAuthException catch (err) {
      if (err.code == 'wrong-password' ||
          err.code == 'invalid-credential' ||
          err.code == 'user-not-found' ||
          err.code == 'user-disabled') {
        await BiometricLoginService.disable(creds.email);
        if (mounted) {
          setState(() => _bioReady = false);
          _emailController.text = creds.email;
          _snack(
              'Sua senha mudou. Entre com a senha nova para reativar a biometria.');
        }
      } else {
        _snack(_authMessage(err));
      }
    } catch (_) {
      _snack('Não foi possível entrar agora. Tente de novo.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ------------------------------------------------------------ e-mail e senha

  String _authMessage(FirebaseAuthException err) {
    switch (err.code) {
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'E-mail ou senha incorretos.';
      case 'invalid-email':
        return 'O formato do e-mail é inválido.';
      case 'user-disabled':
        return 'Esta conta está desativada. Fale com o suporte.';
      case 'too-many-requests':
        return 'Muitas tentativas. Aguarde alguns minutos e tente de novo.';
      case 'network-request-failed':
        return 'Sem conexão. Verifique a internet e tente de novo.';
      default:
        return err.message ?? 'Erro de autenticação.';
    }
  }

  Future<void> _submitLoginForm() async {
    if (_isLoading) return;
    final isValid = _formKey.currentState?.validate() ?? false;
    FocusScope.of(context).unfocus();
    if (!isValid) {
      HapticFeedback.mediumImpact();
      return;
    }
    setState(() => _isLoading = true);

    try {
      final email = _emailController.text.trim();
      final password = _passwordController.text.trim();
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      TextInput.finishAutofillContext();
      BiometricLoginService.pending = SavedCredentials(email, password);
      BiometricLoginService.saveLastEmail(email);
      HapticFeedback.lightImpact();
    } on FirebaseAuthException catch (err) {
      HapticFeedback.mediumImpact();
      _snack(_authMessage(err));
    } catch (_) {
      _snack('Ocorreu um erro inesperado.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ------------------------------------------------------------ redes sociais

  /// O perfil de quem entra pela primeira vez com Google/Apple é criado pelo
  /// UserProvider (loadUserData), logo depois do login.
  Future<void> _googleSignIn() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      if (kIsWeb) {
        // Na web usamos o redirecionamento; o AuthGate cuida do retorno.
        await FirebaseAuth.instance.signInWithRedirect(GoogleAuthProvider());
        return;
      }
      final account = await GoogleSignIn(scopes: const ['email']).signIn();
      if (account == null) return; // a pessoa fechou a janela do Google
      final tokens = await account.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: tokens.accessToken,
        idToken: tokens.idToken,
      );
      final cred = await FirebaseAuth.instance.signInWithCredential(credential);
      final mail = cred.user?.email ?? account.email;
      if (mail.isNotEmpty) BiometricLoginService.saveLastEmail(mail);
      HapticFeedback.lightImpact();
    } catch (e) {
      _socialFailure(e, 'Google');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _appleSignIn() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final provider = AppleAuthProvider()
        ..addScope('email')
        ..addScope('name');
      final cred = await FirebaseAuth.instance.signInWithProvider(provider);
      final mail = cred.user?.email;
      if (mail != null && mail.isNotEmpty) {
        BiometricLoginService.saveLastEmail(mail);
      }
      HapticFeedback.lightImpact();
    } catch (e) {
      _socialFailure(e, 'Apple');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _socialFailure(Object e, String network) {
    debugPrint('[login $network] $e');
    var msg = 'Não foi possível entrar com $network agora. Tente de novo.';
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'web-context-canceled':
        case 'canceled':
        case 'cancelled-popup-request':
        case 'popup-closed-by-user':
          return; // a pessoa desistiu: sem mensagem de erro
        case 'account-exists-with-different-credential':
          msg =
              'Este e-mail já tem cadastro com outra forma de entrada. Entre com e-mail e senha.';
          break;
        case 'network-request-failed':
          msg = 'Sem conexão. Verifique a internet e tente de novo.';
          break;
        case 'user-disabled':
          msg = 'Esta conta está desativada. Fale com o suporte.';
          break;
      }
    } else if (e is PlatformException) {
      if (e.code == 'sign_in_canceled') return;
      if (e.code == 'network_error') {
        msg = 'Sem conexão. Verifique a internet e tente de novo.';
      } else if (e.code == 'sign_in_failed') {
        msg =
            'O login com $network não está liberado neste aparelho. Entre com e-mail e senha e avise o suporte.';
      }
    }
    HapticFeedback.mediumImpact();
    _snack(msg);
  }

  bool get _showApple =>
      kAppleSignInEnabled &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  // ------------------------------------------------------------ navegação e apoio

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF7A1F2B),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ));
  }

  Future<void> _forgotPassword() async {
    FocusScope.of(context).unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: cardBackgroundColor,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => _ForgotPasswordSheet(
        initialEmail: _emailController.text.trim(),
      ),
    );
  }

  void _goToRegisterFlow() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (ctx) => const OnboardingScreen()),
    );
  }

  void _showContactDialog() {
    showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
              backgroundColor: cardBackgroundColor.withValues(alpha: 0.97),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: const BorderSide(color: cardBorderColor)),
              title: Row(
                children: [
                  const Icon(Icons.support_agent, color: primaryColor),
                  const SizedBox(width: 10),
                  Text("Entre em Contato",
                      style: GoogleFonts.poppins(
                          color: textColor, fontWeight: FontWeight.bold)),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildContactRow(Icons.public, "Website",
                      "group-tau.vercel.app", "https://group-tau.vercel.app/"),
                  _buildContactRow(Icons.email_outlined, "Email",
                      "leonardo.alves@appcarbon.com.br", "mailto:leonardo.alves@appcarbon.com.br"),
                  _buildContactRow(Icons.phone_iphone_rounded, "Celular",
                      "+55 11 98232-3459", "https://wa.me/5511982323459"),
                ],
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text("Fechar",
                        style: TextStyle(color: secondaryColor)))
              ],
            ));
  }

  Widget _buildContactRow(
      IconData icon, String label, String value, String url) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: InkWell(
        onTap: () async {
          final Uri uri = Uri.parse(url);
          if (!await launchUrl(uri)) {
            _snack('Não foi possível abrir o link.');
          }
        },
        borderRadius: BorderRadius.circular(8),
        child: Row(
          children: [
            Icon(icon, color: labelColor, size: 20),
            const SizedBox(width: 15),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style:
                        GoogleFonts.poppins(color: labelColor, fontSize: 12)),
                Text(value,
                    style: GoogleFonts.poppins(
                        color: textColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w500)),
              ],
            )
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ visual

  InputDecoration _decoration({
    required String label,
    required IconData icon,
    Widget? suffix,
  }) {
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: c, width: w),
        );
    return InputDecoration(
      labelText: label,
      labelStyle: GoogleFonts.poppins(color: labelColor, fontSize: 14),
      floatingLabelStyle: GoogleFonts.poppins(color: primaryColor, fontSize: 13),
      prefixIcon: Icon(icon, color: primaryColor.withValues(alpha: 0.9), size: 22),
      suffixIcon: suffix,
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.06),
      contentPadding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
      enabledBorder: border(Colors.white.withValues(alpha: 0.12)),
      disabledBorder: border(Colors.white.withValues(alpha: 0.06)),
      focusedBorder: border(primaryColor, 1.6),
      errorBorder: border(errorColor),
      focusedErrorBorder: border(errorColor, 1.6),
      errorStyle: TextStyle(color: errorColor, fontSize: 12),
    );
  }

  Widget _logo(bool reduce) {
    Widget glow = Container(
      width: 150,
      height: 150,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [
          primaryColor.withValues(alpha: 0.32),
          primaryColor.withValues(alpha: 0.0),
        ]),
      ),
    );
    if (!reduce) {
      glow = glow
          .animate(onPlay: (c) => c.repeat(reverse: true))
          .scaleXY(begin: 0.88, end: 1.12, duration: 2600.ms, curve: Curves.easeInOut);
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        glow,
        Container(
          width: 96,
          height: 96,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.06),
            border: Border.all(color: primaryColor.withValues(alpha: 0.55), width: 1.4),
            boxShadow: [
              BoxShadow(
                color: primaryColor.withValues(alpha: 0.35),
                blurRadius: 30,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Image.asset('assets/images/logo_carbon.png', fit: BoxFit.contain),
        ),
      ],
    )
        .animate()
        .fadeIn(duration: 600.ms)
        .scale(begin: const Offset(0.7, 0.7), curve: Curves.easeOutBack, duration: 700.ms);
  }

  Widget _headline(bool reduce) {
    final phrase = reduce ? _phrases.first : _phrases[_phraseIndex];
    return Column(
      children: [
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => const LinearGradient(
            colors: [Colors.white, primaryColor],
          ).createShader(r),
          child: Text(
            'Bem-vindo de volta',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 30,
              height: 1.15,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ).animate().fadeIn(delay: 150.ms, duration: 600.ms).slideY(begin: 0.25, curve: Curves.easeOut),
        const SizedBox(height: 8),
        SizedBox(
          height: 24,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 500),
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                        begin: const Offset(0, 0.4), end: Offset.zero)
                    .animate(anim),
                child: child,
              ),
            ),
            child: Text(
              phrase,
              key: ValueKey(phrase),
              style: GoogleFonts.poppins(color: labelColor, fontSize: 15),
            ),
          ),
        ).animate().fadeIn(delay: 350.ms),
      ],
    );
  }

  Widget _card(bool reduce) {
    final divider = Row(
      children: [
        Expanded(child: Divider(color: Colors.white.withValues(alpha: 0.12))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text('ou continue com',
              style: GoogleFonts.poppins(color: labelColor, fontSize: 12)),
        ),
        Expanded(child: Divider(color: Colors.white.withValues(alpha: 0.12))),
      ],
    );

    Widget bio = _GlassButton(
      label: 'Entrar com $_bioLabel',
      icon: Icon(_bioIcon, color: primaryColor, size: 24),
      onPressed: _isLoading ? null : _loginWithBiometrics,
      highlight: true,
    );
    if (!reduce) {
      bio = bio
          .animate(onPlay: (c) => c.repeat())
          .shimmer(duration: 2400.ms, delay: 800.ms, color: primaryColor.withValues(alpha: 0.28));
    }

    final google = _GlassButton(
      label: 'Google',
      icon: const _GoogleG(),
      onPressed: _isLoading ? null : _googleSignIn,
    );
    final apple = _GlassButton(
      label: 'Apple',
      icon: const Icon(Icons.apple, color: Colors.white, size: 26),
      onPressed: _isLoading ? null : _appleSignIn,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: 0.10),
                Colors.white.withValues(alpha: 0.03),
              ],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Form(
            key: _formKey,
            child: AutofillGroup(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _emailController,
                    enabled: !_isLoading,
                    style: const TextStyle(color: textColor, letterSpacing: 0.3),
                    cursorColor: primaryColor,
                    decoration:
                        _decoration(label: 'E-mail', icon: Icons.alternate_email),
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                    validator: (v) {
                      final t = (v ?? '').trim();
                      if (t.isEmpty) return 'Digite seu e-mail.';
                      if (!t.contains('@') || !t.contains('.')) {
                        return 'Confira o e-mail: falta o @ ou o domínio.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _passwordController,
                    focusNode: _passwordFocus,
                    enabled: !_isLoading,
                    obscureText: _obscurePassword,
                    style: const TextStyle(color: textColor, letterSpacing: 0.3),
                    cursorColor: primaryColor,
                    decoration: _decoration(
                      label: 'Senha',
                      icon: Icons.lock_outline_rounded,
                      suffix: IconButton(
                        tooltip:
                            _obscurePassword ? 'Mostrar senha' : 'Ocultar senha',
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          color: labelColor,
                        ),
                        onPressed: () =>
                            setState(() => _obscurePassword = !_obscurePassword),
                      ),
                    ),
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.password],
                    onFieldSubmitted: (_) => _submitLoginForm(),
                    validator: (v) => (v == null || v.isEmpty)
                        ? 'Digite sua senha.'
                        : (v.length < 6 ? 'A senha tem pelo menos 6 caracteres.' : null),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _isLoading ? null : _forgotPassword,
                      style: TextButton.styleFrom(
                          foregroundColor: primaryColor,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 8)),
                      child: Text('Esqueci minha senha',
                          style: GoogleFonts.poppins(fontSize: 13)),
                    ),
                  ),
                  const SizedBox(height: 6),
                  _GradientButton(
                    label: 'ENTRAR',
                    icon: Icons.arrow_forward_rounded,
                    loading: _isLoading,
                    onPressed: _submitLoginForm,
                  ),
                  if (_bioReady) ...[
                    const SizedBox(height: 12),
                    bio,
                  ],
                  const SizedBox(height: 20),
                  divider,
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(child: google),
                      if (_showApple) ...[
                        const SizedBox(width: 12),
                        Expanded(child: apple),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ).animate().fadeIn(delay: 450.ms, duration: 600.ms).slideY(begin: 0.12, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    return Scaffold(
      backgroundColor: backgroundColorEnd,
      body: Stack(
        children: [
          Positioned.fill(child: _AuroraBackground(animate: !reduce)),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _logo(reduce),
                      const SizedBox(height: 6),
                      _headline(reduce),
                      const SizedBox(height: 26),
                      _card(reduce),
                      const SizedBox(height: 22),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('Novo por aqui?',
                              style: GoogleFonts.poppins(
                                  color: labelColor, fontSize: 14)),
                          TextButton(
                            onPressed: _isLoading ? null : _goToRegisterFlow,
                            style: TextButton.styleFrom(
                                foregroundColor: mintColor,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8)),
                            child: Text('Criar conta grátis',
                                style: GoogleFonts.poppins(
                                    fontSize: 14, fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ).animate().fadeIn(delay: 700.ms),
                      const SizedBox(height: 4),
                      TextButton.icon(
                        onPressed: _showContactDialog,
                        icon: const Icon(Icons.support_agent_rounded, size: 18),
                        label: Text('Fale com a gente',
                            style: GoogleFonts.poppins(fontSize: 12.5)),
                        style: TextButton.styleFrom(foregroundColor: labelColor),
                      ).animate().fadeIn(delay: 800.ms),
                      Text(
                        'Desenvolvido por B2Y Group',
                        style: GoogleFonts.poppins(
                            color: labelColor.withValues(alpha: 0.55),
                            fontSize: 11.5),
                      ).animate().fadeIn(delay: 900.ms),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================== componentes

/// Botão principal: gradiente com brilho, afunda ao tocar e vira um
/// carregando enquanto a ação roda.
class _GradientButton extends StatefulWidget {
  final String label;
  final IconData icon;
  final bool loading;
  final VoidCallback? onPressed;
  const _GradientButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.loading = false,
  });

  @override
  State<_GradientButton> createState() => _GradientButtonState();
}

class _GradientButtonState extends State<_GradientButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.loading;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTapCancel: enabled ? () => setState(() => _down = false) : null,
        onTap: enabled ? widget.onPressed : null,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                colors: [_AuthScreenState.mintColor, Color(0xFF00B4FF)],
              ),
              boxShadow: [
                BoxShadow(
                  color: _AuthScreenState.primaryColor
                      .withValues(alpha: widget.loading ? 0.12 : 0.38),
                  blurRadius: 26,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: widget.loading
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.6, color: Colors.black87),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(widget.label,
                          style: GoogleFonts.poppins(
                              color: Colors.black87,
                              fontSize: 16,
                              letterSpacing: 1.2,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(width: 8),
                      Icon(widget.icon, color: Colors.black87, size: 22),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Botão de vidro (Google, Apple, biometria).
class _GlassButton extends StatelessWidget {
  final String label;
  final Widget icon;
  final VoidCallback? onPressed;
  final bool highlight;
  const _GlassButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final border = highlight
        ? _AuthScreenState.primaryColor.withValues(alpha: 0.6)
        : Colors.white.withValues(alpha: 0.16);
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      child: Material(
        color: Colors.white.withValues(alpha: highlight ? 0.05 : 0.07),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onPressed == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onPressed!();
                },
          child: Container(
            height: 54,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                icon,
                const SizedBox(width: 10),
                Flexible(
                  child: Text(label,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                          color: _AuthScreenState.textColor,
                          fontSize: 15,
                          fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "G" do Google nas quatro cores da marca.
class _GoogleG extends StatelessWidget {
  const _GoogleG();

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (r) => const SweepGradient(
        colors: [
          Color(0xFF4285F4),
          Color(0xFF34A853),
          Color(0xFFFBBC05),
          Color(0xFFEA4335),
          Color(0xFF4285F4),
        ],
        stops: [0.0, 0.3, 0.5, 0.75, 1.0],
      ).createShader(r),
      child: Text('G',
          style: GoogleFonts.poppins(
              fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
    );
  }
}

// ================================================================ fundo aurora

class _Particle {
  final double x, y, size, phase;
  final int rise, twinkle;
  const _Particle(this.x, this.y, this.size, this.phase, this.rise, this.twinkle);
}

/// Fundo animado: três luzes grandes que se movem devagar e partículas
/// subindo, em laço contínuo de 40 s. Quando [animate] é falso (aparelho com
/// "reduzir movimento"), fica parado num quadro bonito.
class _AuroraBackground extends StatefulWidget {
  final bool animate;
  const _AuroraBackground({required this.animate});

  @override
  State<_AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<_AuroraBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final List<_Particle> _particles;

  @override
  void initState() {
    super.initState();
    final rnd = math.Random(7);
    _particles = List.generate(
      34,
      (_) => _Particle(
        rnd.nextDouble(),
        rnd.nextDouble(),
        0.8 + rnd.nextDouble() * 2.0,
        rnd.nextDouble(),
        1 + rnd.nextInt(3),
        2 + rnd.nextInt(3),
      ),
    );
    _c = AnimationController(vsync: this, duration: const Duration(seconds: 40));
    if (widget.animate) {
      _c.repeat();
    } else {
      _c.value = 0.18;
    }
  }

  @override
  void didUpdateWidget(covariant _AuroraBackground old) {
    super.didUpdateWidget(old);
    if (widget.animate && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.animate && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(painter: _AuroraPainter(_c, _particles)),
    );
  }
}

class _Orb {
  final Color color;
  final double bx, by, ax, ay, radius;
  final int kx, ky;
  final double px, py;
  const _Orb(this.color, this.bx, this.by, this.ax, this.ay, this.kx, this.ky,
      this.px, this.py, this.radius);
}

class _AuroraPainter extends CustomPainter {
  final Animation<double> t;
  final List<_Particle> particles;
  _AuroraPainter(this.t, this.particles) : super(repaint: t);

  static const List<_Orb> _orbs = [
    _Orb(Color(0xFF00E5FF), 0.20, 0.16, 0.26, 0.10, 1, 2, 0.0, 0.25, 0.80),
    _Orb(Color(0xFF00E676), 0.86, 0.55, 0.18, 0.16, 2, 1, 0.3, 0.0, 0.70),
    _Orb(Color(0xFF2979FF), 0.30, 0.92, 0.30, 0.09, 1, 1, 0.6, 0.5, 0.85),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF03202F), Color(0xFF011520), Color(0xFF000A10)],
        ).createShader(rect),
    );

    final v = t.value;
    const twoPi = math.pi * 2;
    for (final o in _orbs) {
      final c = Offset(
        size.width * (o.bx + o.ax * math.sin(twoPi * (v * o.kx + o.px))),
        size.height * (o.by + o.ay * math.cos(twoPi * (v * o.ky + o.py))),
      );
      final r = size.width * o.radius;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: [
            o.color.withValues(alpha: 0.24),
            o.color.withValues(alpha: 0.0),
          ]).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    for (final p in particles) {
      final y = ((p.y - v * p.rise) % 1.0 + 1.0) % 1.0;
      final a = 0.14 + 0.36 * (0.5 + 0.5 * math.sin(twoPi * (v * p.twinkle + p.phase)));
      final center = Offset(
        size.width * (p.x + 0.015 * math.sin(twoPi * (v * 2 + p.phase))),
        size.height * y,
      );
      canvas.drawCircle(
        center,
        p.size,
        Paint()
          ..color = const Color(0xFFB2FFF5).withValues(alpha: a)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
      );
    }

    // Escurece as bordas para dar foco ao conteúdo.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 1.15,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.35)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _AuroraPainter old) => false;
}

/// Folha "Esqueci minha senha": manda o link de redefinição por e-mail.
/// Não revela se o e-mail tem conta (proteção contra descoberta de contas) e
/// bloqueia o reenvio por 60 segundos.
class _ForgotPasswordSheet extends StatefulWidget {
  final String initialEmail;
  const _ForgotPasswordSheet({required this.initialEmail});

  @override
  State<_ForgotPasswordSheet> createState() => _ForgotPasswordSheetState();
}

class _ForgotPasswordSheetState extends State<_ForgotPasswordSheet> {
  late final TextEditingController _email;
  final _formKey = GlobalKey<FormState>();
  bool _sending = false;
  bool _sent = false;
  String? _error;
  int _cooldown = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _email = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _cooldown = 60;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() {
        _cooldown--;
        if (_cooldown <= 0) t.cancel();
      });
    });
  }

  Future<void> _send() async {
    if (_sending || _cooldown > 0) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await FirebaseAuth.instance
          .sendPasswordResetEmail(email: _email.text.trim());
      if (!mounted) return;
      setState(() => _sent = true);
      _startCooldown();
    } on FirebaseAuthException catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.code == 'too-many-requests'
            ? 'Muitas tentativas. Aguarde alguns minutos e tente de novo.'
            : err.code == 'network-request-failed'
                ? 'Sem conexão. Verifique a internet e tente de novo.'
                : 'Não foi possível enviar agora. Tente de novo em instantes.';
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(24, 4, 24, 20 + bottom),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Redefinir senha',
                  style: GoogleFonts.poppins(
                      color: _AuthScreenState.textColor,
                      fontSize: 20,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(
                _sent
                    ? 'Se existir uma conta com ${_email.text.trim()}, enviamos um link para criar uma senha nova. Confira também a caixa de spam e promoções. O link vale por pouco tempo.'
                    : 'Digite o e-mail da sua conta. Enviamos um link seguro para você criar uma senha nova.',
                style: GoogleFonts.poppins(
                    color: _AuthScreenState.labelColor,
                    fontSize: 13.5,
                    height: 1.4),
              ),
              const SizedBox(height: 16),
              if (!_sent)
                TextFormField(
                  controller: _email,
                  autofocus: widget.initialEmail.isEmpty,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.email],
                  style: const TextStyle(color: _AuthScreenState.textColor),
                  onFieldSubmitted: (_) => _send(),
                  validator: (v) {
                    final t = (v ?? '').trim();
                    return (t.isEmpty || !t.contains('@') || !t.contains('.'))
                        ? 'Digite um e-mail válido.'
                        : null;
                  },
                  decoration: InputDecoration(
                    labelText: 'E-mail',
                    labelStyle:
                        const TextStyle(color: _AuthScreenState.labelColor),
                    prefixIcon: const Icon(Icons.alternate_email,
                        color: _AuthScreenState.primaryColor),
                    filled: true,
                    fillColor: Colors.black.withValues(alpha: 0.15),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    style: TextStyle(color: _AuthScreenState.errorColor)),
              ],
              const SizedBox(height: 16),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: (_sending || _cooldown > 0) ? null : _send,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _AuthScreenState.primaryColor,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  child: _sending
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.5, color: Colors.black))
                      : Text(
                          _cooldown > 0
                              ? 'Reenviar em ${_cooldown}s'
                              : (_sent ? 'Reenviar link' : 'Enviar link'),
                          style: GoogleFonts.poppins(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(_sent ? 'Voltar para o login' : 'Cancelar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
