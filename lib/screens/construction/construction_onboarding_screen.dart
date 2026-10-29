// lib/screens/construction/construction_onboarding_screen.dart
import 'package:carbon/services/construction_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';

class _InfoPage {
  final String icon;
  final String title;
  final String text;
  const _InfoPage(this.icon, this.title, this.text);
}

class ConstructionOnboardingScreen extends StatefulWidget {
  const ConstructionOnboardingScreen({super.key});

  @override
  State<ConstructionOnboardingScreen> createState() =>
      _ConstructionOnboardingScreenState();
}

class _ConstructionOnboardingScreenState
    extends State<ConstructionOnboardingScreen> {
  final PageController _pageController = PageController();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _razaoCtrl = TextEditingController();
  final TextEditingController _cnpjCtrl = TextEditingController();
  final TextEditingController _respCtrl = TextEditingController();
  final TextEditingController _regCtrl = TextEditingController();
  final MaskTextInputFormatter _cnpjMask = MaskTextInputFormatter(
      mask: '##.###.###/####-##', filter: {'#': RegExp(r'[0-9]')});

  String _tipo = 'construtora';
  int _page = 0;
  bool _saving = false;

  static const List<_InfoPage> _pages = [
    _InfoPage('🏗️', 'Sua obra tem uma pegada. Agora ela tem prova.',
        'Importe as notas fiscais dos materiais, registre áreas verdes e acompanhe o carbono da obra com dados que dá para auditar.'),
    _InfoPage('🧾', 'Nota fiscal vira carbono medido',
        'Lemos o XML da NF-e, conferimos o destinatário e calculamos a emissão dos materiais com fatores documentados. Cada nota só conta uma vez.'),
    _InfoPage('🌱', 'Redução só vira coin depois de validada',
        'Trocou por um material de menor emissão ou preservou área verde? Registre a redução. Nossa equipe valida contra uma linha de base antes de qualquer coin ou crédito.'),
  ];

  static const Map<String, String> _tipos = {
    'construtora': 'Construtora',
    'incorporadora': 'Incorporadora',
    'empreiteira': 'Empreiteira',
    'concreteira': 'Concreteira',
    'outra': 'Outra',
  };

  int get _totalPages => _pages.length + 1;

  @override
  void initState() {
    super.initState();
    _prefillFromAccount();
  }

  /// Conta empresarial (PJ): reaproveita razão social e CNPJ do cadastro,
  /// para a construtora não digitar duas vezes.
  Future<void> _prefillFromAccount() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;
      final snap =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final data = snap.data();
      if (data == null || data['accountType'] != 'PJ' || !mounted) return;
      final name = (data['fullName'] ?? '').toString().trim();
      final cnpj = (data['cnpj'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
      if (_razaoCtrl.text.isEmpty && name.isNotEmpty) {
        _razaoCtrl.text = name;
      }
      if (_cnpjCtrl.text.isEmpty && cnpj.length == 14) {
        _cnpjCtrl.value = _cnpjMask.formatEditUpdate(
          TextEditingValue.empty,
          TextEditingValue(text: cnpj),
        );
      }
    } catch (e) {
      debugPrint('Não foi possível preencher com os dados da conta: $e');
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _razaoCtrl.dispose();
    _cnpjCtrl.dispose();
    _respCtrl.dispose();
    _regCtrl.dispose();
    super.dispose();
  }

  void _next() {
    if (_page < _totalPages - 1) {
      _pageController.nextPage(
          duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    } else {
      _submit();
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ConstructionService.registerCompany({
        'razaoSocial': _razaoCtrl.text.trim(),
        'cnpj': _cnpjMask.getUnmaskedText(),
        'tipo': _tipo,
        'responsavel': _respCtrl.text.trim(),
        'registroProfissional': _regCtrl.text.trim(),
      });
      if (mounted) Navigator.of(context).pop(true);
    } on ConstructionException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _infoPage(_InfoPage p, Color primary) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white12),
            ),
            child: Center(
                child: Text(p.icon, style: const TextStyle(fontSize: 42))),
          ),
          const SizedBox(height: 28),
          Text(p.title,
              textAlign: TextAlign.center,
              style: GoogleFonts.rajdhani(
                  color: Colors.white,
                  fontSize: 27,
                  fontWeight: FontWeight.bold,
                  height: 1.2)),
          const SizedBox(height: 14),
          Text(p.text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white60, fontSize: 15.5, height: 1.5)),
        ],
      ),
    );
  }

  Widget _formPage(Color primary) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Cadastre a construtora',
                style: GoogleFonts.rajdhani(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text(
                'Usamos o CNPJ para conferir se as notas fiscais são mesmo da sua empresa.',
                style: TextStyle(color: Colors.white54, fontSize: 13)),
            const SizedBox(height: 20),
            TextFormField(
              controller: _razaoCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Razão social'),
              validator: (v) => (v == null || v.trim().length < 3)
                  ? 'Informe a razão social'
                  : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _cnpjCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [_cnpjMask],
              decoration: const InputDecoration(labelText: 'CNPJ'),
              validator: (v) => _cnpjMask.getUnmaskedText().length != 14
                  ? 'CNPJ incompleto'
                  : null,
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _tipo,
              decoration: const InputDecoration(labelText: 'Tipo de empresa'),
              items: _tipos.entries
                  .map((e) =>
                      DropdownMenuItem(value: e.key, child: Text(e.value)))
                  .toList(),
              onChanged: (v) => setState(() => _tipo = v ?? 'construtora'),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _respCtrl,
              textCapitalization: TextCapitalization.words,
              decoration:
                  const InputDecoration(labelText: 'Responsável pela conta'),
              validator: (v) => (v == null || v.trim().length < 3)
                  ? 'Informe o responsável'
                  : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _regCtrl,
              decoration: const InputDecoration(
                  labelText: 'CREA ou CAU do responsável técnico (opcional)'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final last = _page == _totalPages - 1;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          if (!last)
            TextButton(
              onPressed: () => _pageController.jumpToPage(_totalPages - 1),
              child:
                  const Text('pular', style: TextStyle(color: Colors.white54)),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView(
                controller: _pageController,
                onPageChanged: (i) => setState(() => _page = i),
                children: [
                  ..._pages.map((p) => _infoPage(p, primary)),
                  _formPage(primary),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_totalPages, (i) {
                final active = i == _page;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: active ? 24 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: active ? primary : Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                );
              }),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _saving ? null : _next,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(last ? 'Cadastrar construtora' : 'Continuar',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
