// lib/screens/signup/widgets/signup_widgets.dart
//
// Peças compartilhadas pelos cadastros PF e PJ: estilo dos campos, bloco de
// endereço com busca automática de CEP e aviso de "dados preenchidos".

import 'package:carbon/services/br_lookup_service.dart';
import 'package:carbon/utils/br_documents.dart';
import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';

const Color kSignupPrimary = Color(0xFF00BFFF);
const Color kSignupSecondary = Color(0xFF00FFFF);
const Color kSignupOk = Color(0xFF2ECC71);
const Color kSignupWarn = Color(0xFFFFB74D);

final Color kSignupError = Colors.redAccent[100]!;
final Color kSignupLabel = Colors.grey[400]!;

InputDecoration signupInputDecoration({
  required String label,
  required IconData icon,
  Widget? suffix,
  String? helper,
}) {
  return InputDecoration(
    labelText: label,
    helperText: helper,
    helperStyle: TextStyle(color: kSignupLabel, fontSize: 12),
    labelStyle: GoogleFonts.poppins(
        textStyle: TextStyle(color: kSignupLabel, fontSize: 14)),
    prefixIcon: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12.0),
      child: Icon(icon, color: kSignupPrimary.withAlpha(204), size: 20),
    ),
    suffixIcon: suffix,
    filled: true,
    fillColor: Colors.white.withAlpha(13),
    border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12.0),
        borderSide: BorderSide(color: Colors.grey[800]!)),
    enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12.0),
        borderSide: BorderSide(color: Colors.grey[800]!)),
    focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12.0),
        borderSide: const BorderSide(color: kSignupSecondary, width: 1.5)),
    errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12.0),
        borderSide: BorderSide(color: kSignupError)),
    focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12.0),
        borderSide: BorderSide(color: kSignupError, width: 1.5)),
    errorStyle: TextStyle(color: kSignupError.withAlpha(242), fontSize: 12),
  );
}

/// Ícone de status no fim do campo: carregando, válido ou nada.
Widget? signupStatusSuffix({required bool loading, required bool valid}) {
  if (loading) {
    return const Padding(
      padding: EdgeInsets.all(12.0),
      child: SpinKitFadingCircle(color: kSignupPrimary, size: 20),
    );
  }
  if (valid) {
    return const Icon(Icons.check_circle, color: kSignupOk, size: 22);
  }
  return null;
}

/// Faixa informativa (sucesso, aviso ou neutra).
class SignupNotice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const SignupNotice(
      {super.key, required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withAlpha(110)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ),
        ],
      ),
    );
  }
}

/// Todos os controladores de um endereço brasileiro.
class AddressControllers {
  final TextEditingController cep = TextEditingController();
  final TextEditingController street = TextEditingController();
  final TextEditingController number = TextEditingController();
  final TextEditingController complement = TextEditingController();
  final TextEditingController neighborhood = TextEditingController();
  final TextEditingController city = TextEditingController();
  final TextEditingController state = TextEditingController();

  /// Quando true, a busca automática de CEP ignora mudanças (preenchimento vindo de fora).
  bool suppressLookup = false;

  /// Preenche os campos a partir de uma consulta. Só sobrescreve campos vazios
  /// quando [overwrite] é false, para não apagar o que a pessoa já digitou.
  void fill(AddressInfo info, {bool overwrite = true}) {
    suppressLookup = true;
    void set(TextEditingController c, String value) {
      if (value.isEmpty) return;
      if (overwrite || c.text.trim().isEmpty) c.text = value;
    }

    if (info.cep.length == 8 && (overwrite || cep.text.trim().isEmpty)) {
      cep.text = '${info.cep.substring(0, 5)}-${info.cep.substring(5)}';
    }
    set(street, info.street);
    set(number, info.number);
    set(complement, info.complement);
    set(neighborhood, info.neighborhood);
    set(city, info.city);
    set(state, info.state);
    suppressLookup = false;
  }

  /// Endereço suficiente para contato e cobrança (só o complemento é opcional).
  bool get isComplete =>
      onlyDigits(cep.text).length == 8 &&
      street.text.trim().isNotEmpty &&
      number.text.trim().isNotEmpty &&
      neighborhood.text.trim().isNotEmpty &&
      city.text.trim().isNotEmpty &&
      state.text.trim().length == 2;

  bool get isEmpty =>
      onlyDigits(cep.text).isEmpty &&
      street.text.trim().isEmpty &&
      city.text.trim().isEmpty;

  /// Mapa pronto para salvar no Firestore.
  Map<String, dynamic> toMap() => {
        'cep': onlyDigits(cep.text),
        'street': street.text.trim(),
        'number': number.text.trim(),
        'complement': complement.text.trim(),
        'neighborhood': neighborhood.text.trim(),
        'city': city.text.trim(),
        'state': state.text.trim().toUpperCase(),
      };

  String get summary {
    final parts = <String>[];
    final line = [street.text.trim(), number.text.trim()]
        .where((e) => e.isNotEmpty)
        .join(', ');
    if (line.isNotEmpty) parts.add(line);
    final cityLine = [city.text.trim(), state.text.trim()]
        .where((e) => e.isNotEmpty)
        .join('/');
    if (cityLine.isNotEmpty) parts.add(cityLine);
    return parts.join(' · ');
  }

  void dispose() {
    cep.dispose();
    street.dispose();
    number.dispose();
    complement.dispose();
    neighborhood.dispose();
    city.dispose();
    state.dispose();
  }
}

/// Bloco de endereço: o CEP é buscado sozinho assim que o 8º dígito é digitado.
class AddressFormSection extends StatefulWidget {
  final AddressControllers controllers;
  final bool enabled;

  /// Quando true, os campos viram obrigatórios.
  final bool isRequired;

  const AddressFormSection({
    super.key,
    required this.controllers,
    this.enabled = true,
    this.isRequired = false,
  });

  @override
  State<AddressFormSection> createState() => _AddressFormSectionState();
}

class _AddressFormSectionState extends State<AddressFormSection> {
  final MaskTextInputFormatter _cepFormatter = MaskTextInputFormatter(
      mask: '#####-###', filter: {'#': RegExp(r'[0-9]')});
  final FocusNode _numberFocus = FocusNode();

  bool _loading = false;
  bool _found = false;
  String? _message;
  String _lastFetched = '';

  @override
  void initState() {
    super.initState();
    widget.controllers.cep.addListener(_onCepChanged);
  }

  @override
  void dispose() {
    widget.controllers.cep.removeListener(_onCepChanged);
    _numberFocus.dispose();
    super.dispose();
  }

  void _onCepChanged() {
    final digits = onlyDigits(widget.controllers.cep.text);
    if (widget.controllers.suppressLookup) {
      _lastFetched = digits;
      return;
    }
    if (digits.length < 8) {
      if (_found || _message != null) {
        setState(() {
          _found = false;
          _message = null;
        });
      }
      _lastFetched = '';
      return;
    }
    if (digits.length == 8 && digits != _lastFetched) {
      _lastFetched = digits;
      _fetch(digits);
    }
  }

  Future<void> _fetch(String digits) async {
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final info = await BrLookupService.fetchCep(digits);
      if (!mounted) return;
      if (info == null) {
        setState(() {
          _found = false;
          _message = 'CEP não encontrado. Preencha o endereço manualmente.';
        });
      } else {
        widget.controllers.fill(info, overwrite: false);
        // O número é a única coisa que falta: leva o foco direto para ele.
        setState(() => _found = true);
        FocusScope.of(context).requestFocus(_numberFocus);
      }
    } on BrLookupException catch (e) {
      if (!mounted) return;
      setState(() {
        _found = false;
        _message = '${e.message} Preencha manualmente.';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String? _req(String? v) {
    if (!widget.isRequired) return null;
    return (v == null || v.trim().isEmpty) ? 'Obrigatório' : null;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controllers;
    final enabled = widget.enabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: c.cep,
          enabled: enabled,
          style: const TextStyle(color: Colors.white),
          keyboardType: TextInputType.number,
          inputFormatters: [_cepFormatter],
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.postalCode],
          decoration: signupInputDecoration(
            label: 'CEP${widget.isRequired ? '*' : ''}',
            icon: Icons.pin_drop_outlined,
            helper: _found ? 'Endereço encontrado. Falta só o número.' : null,
            suffix: signupStatusSuffix(loading: _loading, valid: _found),
          ),
          validator: (v) {
            final digits = onlyDigits(v ?? '');
            if (digits.isEmpty) return widget.isRequired ? 'CEP obrigatório' : null;
            return digits.length == 8 ? null : 'CEP incompleto';
          },
        ),
        if (_message != null) ...[
          const SizedBox(height: 8),
          SignupNotice(
              icon: Icons.info_outline, color: kSignupWarn, text: _message!),
        ],
        const SizedBox(height: 15),
        TextFormField(
          controller: c.street,
          enabled: enabled,
          style: const TextStyle(color: Colors.white),
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.streetAddressLine1],
          decoration: signupInputDecoration(
              label: 'Rua / Avenida${widget.isRequired ? '*' : ''}',
              icon: Icons.signpost_outlined),
          validator: _req,
        ),
        const SizedBox(height: 15),
        Row(children: [
          Expanded(
            flex: 2,
            child: TextFormField(
              controller: c.number,
              focusNode: _numberFocus,
              enabled: enabled,
              style: const TextStyle(color: Colors.white),
              textInputAction: TextInputAction.next,
              decoration: signupInputDecoration(
                  label: 'Número${widget.isRequired ? '*' : ''}',
                  icon: Icons.onetwothree),
              validator: _req,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: TextFormField(
              controller: c.complement,
              enabled: enabled,
              style: const TextStyle(color: Colors.white),
              textInputAction: TextInputAction.next,
              decoration: signupInputDecoration(
                  label: 'Complemento', icon: Icons.add_home_outlined),
            ),
          ),
        ]),
        const SizedBox(height: 15),
        TextFormField(
          controller: c.neighborhood,
          enabled: enabled,
          style: const TextStyle(color: Colors.white),
          textInputAction: TextInputAction.next,
          decoration: signupInputDecoration(
              label: 'Bairro${widget.isRequired ? '*' : ''}',
              icon: Icons.holiday_village_outlined),
          validator: _req,
        ),
        const SizedBox(height: 15),
        Row(children: [
          Expanded(
            flex: 3,
            child: TextFormField(
              controller: c.city,
              enabled: enabled,
              style: const TextStyle(color: Colors.white),
              textInputAction: TextInputAction.next,
              decoration: signupInputDecoration(
                  label: 'Cidade${widget.isRequired ? '*' : ''}',
                  icon: Icons.location_city_rounded),
              validator: _req,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 1,
            child: TextFormField(
              controller: c.state,
              enabled: enabled,
              maxLength: 2,
              style: const TextStyle(color: Colors.white),
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.done,
              decoration: signupInputDecoration(
                      label: 'UF${widget.isRequired ? '*' : ''}',
                      icon: Icons.map_outlined)
                  .copyWith(counterText: ''),
              validator: _req,
            ),
          ),
        ]),
      ],
    );
  }
}
