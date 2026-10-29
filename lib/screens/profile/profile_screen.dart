// lib/screens/profile/profile_screen.dart
//
// Perfil da pessoa ou da empresa: mostra os dados cadastrados e permite
// corrigir nome, telefone, endereço e responsável, além de trocar a foto.
// Documento (CPF/CNPJ) e e-mail de login ficam só para leitura.
// Telefone e endereço são obrigatórios.

import 'package:carbon/providers/user_provider.dart';
import 'package:carbon/screens/signup/widgets/signup_widgets.dart';
import 'package:carbon/utils/br_documents.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';
import 'package:provider/provider.dart';

/// True quando faltam dados de contato que a plataforma exige.
bool profileIsIncomplete(Map<String, dynamic>? d) {
  if (d == null) return false;
  final phone = onlyDigits((d['phone'] ?? '').toString());
  if (phone.length < 10) return true;
  final a = d['address'];
  if (a is! Map) return true;
  bool has(String k) => (a[k] ?? '').toString().trim().isNotEmpty;
  if (onlyDigits((a['cep'] ?? '').toString()).length != 8 ||
      !has('street') ||
      !has('number') ||
      !has('city') ||
      !has('state')) {
    return true;
  }
  if ((d['accountType'] ?? '') == 'PJ' &&
      ((d['contactName'] ?? '').toString().trim().isEmpty ||
          (d['contactRole'] ?? '').toString().trim().isEmpty)) {
    return true;
  }
  return false;
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _tradeNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _contactNameController = TextEditingController();
  final _contactRoleController = TextEditingController();
  final AddressControllers _address = AddressControllers();
  final MaskTextInputFormatter _phoneFormatter = MaskTextInputFormatter(
      mask: '(##) #####-####', filter: {'#': RegExp(r'[0-9]')});

  bool _loading = true;
  bool _saving = false;
  bool _uploadingPhoto = false;
  String? _error;
  bool _isCompany = false;
  String _document = '';
  String _email = '';
  String _photoUrl = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _tradeNameController.dispose();
    _phoneController.dispose();
    _contactNameController.dispose();
    _contactRoleController.dispose();
    _address.dispose();
    super.dispose();
  }

  String _maskPhone(String digits) {
    final d = onlyDigits(digits);
    if (d.isEmpty) return '';
    return _phoneFormatter.maskText(d.length > 11 ? d.substring(0, 11) : d);
  }

  Future<void> _load() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() {
        _loading = false;
        _error = 'Faça login para ver o perfil.';
      });
      return;
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      final d = snap.data() ?? <String, dynamic>{};
      _isCompany = (d['accountType'] ?? '') == 'PJ';
      _document = _isCompany
          ? (d['cnpj'] ?? '').toString()
          : (d['cpf'] ?? '').toString();
      _email = (d['email'] ?? user.email ?? '').toString();
      _photoUrl = (d['photoUrl'] ?? '').toString();
      _nameController.text = (d['fullName'] ?? d['companyName'] ?? '').toString();
      _tradeNameController.text = (d['tradeName'] ?? '').toString();
      _phoneController.text = _maskPhone((d['phone'] ?? '').toString());
      _contactNameController.text = (d['contactName'] ?? '').toString();
      _contactRoleController.text = (d['contactRole'] ?? '').toString();
      final a = d['address'];
      if (a is Map) {
        _address.suppressLookup = true;
        final cep = onlyDigits((a['cep'] ?? '').toString());
        _address.cep.text =
            cep.length == 8 ? '${cep.substring(0, 5)}-${cep.substring(5)}' : cep;
        _address.street.text = (a['street'] ?? '').toString();
        _address.number.text = (a['number'] ?? '').toString();
        _address.complement.text = (a['complement'] ?? '').toString();
        _address.neighborhood.text = (a['neighborhood'] ?? '').toString();
        _address.city.text = (a['city'] ?? '').toString();
        _address.state.text = (a['state'] ?? '').toString();
        _address.suppressLookup = false;
      }
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Não foi possível carregar o perfil. Tente de novo.';
      });
    }
  }

  void _snack(String msg, {Color color = Colors.orangeAccent}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg), backgroundColor: color));
  }

  Future<void> _changePhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.grey[900],
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined,
                  color: kSignupPrimary),
              title: const Text('Escolher da galeria',
                  style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
            ListTile(
              leading:
                  const Icon(Icons.photo_camera_outlined, color: kSignupPrimary),
              title: const Text('Tirar foto',
                  style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final picked = await ImagePicker().pickImage(
          source: source, maxWidth: 900, maxHeight: 900, imageQuality: 82);
      if (picked == null) return;
      setState(() => _uploadingPhoto = true);
      final bytes = await picked.readAsBytes();
      final ref = FirebaseStorage.instance
          .ref('profile_photos/${user.uid}/avatar.jpg');
      await ref.putData(bytes, SettableMetadata(contentType: 'image/jpeg'));
      final url = await ref.getDownloadURL();
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .update({'photoUrl': url, 'photoUpdatedAt': FieldValue.serverTimestamp()});
      if (!mounted) return;
      setState(() => _photoUrl = url);
      _snack('Foto atualizada.', color: Colors.green);
    } catch (e) {
      _snack('Não foi possível atualizar a foto: $e', color: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  Future<void> _save() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (!_address.isComplete) {
      _snack('Complete o endereço: CEP, rua, número, bairro, cidade e UF.');
      return;
    }
    setState(() => _saving = true);
    try {
      final addr = _address.toMap();
      final data = <String, dynamic>{
        'fullName': _nameController.text.trim(),
        'phone': onlyDigits(_phoneController.text),
        'address': addr,
        'profileUpdatedAt': FieldValue.serverTimestamp(),
      };
      if (_isCompany) {
        data['tradeName'] = _tradeNameController.text.trim();
        data['contactName'] = _contactNameController.text.trim();
        data['contactRole'] = _contactRoleController.text.trim();
      }
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .update(data);
      if (!mounted) return;
      context.read<UserProvider>().updateUserName(_nameController.text.trim());
      _snack('Perfil atualizado.', color: Colors.green);
      Navigator.of(context).pop(true);
    } catch (e) {
      _snack('Erro ao salvar: $e', color: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _formatDocument(String raw) {
    final d = onlyAlphanumeric(raw);
    if (_isCompany && d.length == 14) {
      return '${d.substring(0, 2)}.${d.substring(2, 5)}.${d.substring(5, 8)}/${d.substring(8, 12)}-${d.substring(12)}';
    }
    if (!_isCompany && d.length == 11) {
      return '${d.substring(0, 3)}.${d.substring(3, 6)}.${d.substring(6, 9)}-${d.substring(9)}';
    }
    return raw;
  }

  Widget _readOnly(String label, String value, IconData icon) {
    return TextFormField(
      key: ValueKey('ro_$label$value'),
      initialValue: value,
      enabled: false,
      style: const TextStyle(color: Colors.white70),
      decoration: signupInputDecoration(label: label, icon: icon),
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 10),
        child: Text(title,
            style: GoogleFonts.rajdhani(
                color: kSignupPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700)),
      );

  String? _req(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Obrigatório' : null;

  @override
  Widget build(BuildContext context) {
    final initial = _nameController.text.trim().isNotEmpty
        ? _nameController.text.trim()[0].toUpperCase()
        : '?';
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Meu perfil',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.grey[900],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: kSignupPrimary))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70)),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Form(
                    key: _formKey,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Stack(
                            children: [
                              CircleAvatar(
                                radius: 52,
                                backgroundColor: kSignupPrimary.withAlpha(46),
                                backgroundImage: _photoUrl.isNotEmpty
                                    ? NetworkImage(_photoUrl)
                                    : null,
                                child: _photoUrl.isEmpty
                                    ? Text(initial,
                                        style: const TextStyle(
                                            color: kSignupPrimary,
                                            fontSize: 38,
                                            fontWeight: FontWeight.bold))
                                    : null,
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Material(
                                  color: kSignupPrimary,
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: _uploadingPhoto ? null : _changePhoto,
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: _uploadingPhoto
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Colors.black))
                                          : const Icon(Icons.photo_camera,
                                              size: 18, color: Colors.black),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Center(
                          child: Text(
                              _isCompany ? 'Logo ou foto da empresa' : 'Sua foto',
                              style: const TextStyle(
                                  color: Colors.white38, fontSize: 12)),
                        ),
                        _section(_isCompany ? 'Dados da empresa' : 'Dados pessoais'),
                        TextFormField(
                          controller: _nameController,
                          style: const TextStyle(color: Colors.white),
                          textCapitalization: TextCapitalization.words,
                          decoration: signupInputDecoration(
                              label: _isCompany ? 'Razão social*' : 'Nome completo*',
                              icon: _isCompany
                                  ? Icons.business_outlined
                                  : Icons.person_outline),
                          validator: _req,
                        ),
                        if (_isCompany) ...[
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _tradeNameController,
                            style: const TextStyle(color: Colors.white),
                            textCapitalization: TextCapitalization.words,
                            decoration: signupInputDecoration(
                                label: 'Nome fantasia',
                                icon: Icons.storefront_outlined),
                          ),
                        ],
                        const SizedBox(height: 14),
                        _readOnly(_isCompany ? 'CNPJ' : 'CPF',
                            _formatDocument(_document), Icons.badge_outlined),
                        const SizedBox(height: 14),
                        _readOnly('E-mail de acesso', _email,
                            Icons.alternate_email),
                        _section('Contato'),
                        TextFormField(
                          controller: _phoneController,
                          style: const TextStyle(color: Colors.white),
                          keyboardType: TextInputType.phone,
                          inputFormatters: [_phoneFormatter],
                          decoration: signupInputDecoration(
                              label: _isCompany
                                  ? 'Telefone comercial*'
                                  : 'Telefone/Celular*',
                              icon: Icons.phone_outlined),
                          validator: (v) => onlyDigits(v ?? '').length >= 10
                              ? null
                              : 'Telefone inválido',
                        ),
                        if (_isCompany) ...[
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _contactNameController,
                            style: const TextStyle(color: Colors.white),
                            textCapitalization: TextCapitalization.words,
                            decoration: signupInputDecoration(
                                label: 'Nome do responsável*',
                                icon: Icons.person_outline),
                            validator: _req,
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _contactRoleController,
                            style: const TextStyle(color: Colors.white),
                            textCapitalization: TextCapitalization.words,
                            decoration: signupInputDecoration(
                                label: 'Cargo do responsável*',
                                icon: Icons.work_outline),
                            validator: _req,
                          ),
                        ],
                        _section('Endereço'),
                        AddressFormSection(
                            controllers: _address, enabled: !_saving, isRequired: true),
                        const SizedBox(height: 26),
                        _saving
                            ? const Center(
                                child: CircularProgressIndicator(
                                    color: kSignupPrimary))
                            : ElevatedButton.icon(
                                icon: const Icon(Icons.save_outlined),
                                label: const Text('Salvar alterações'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: kSignupPrimary,
                                  foregroundColor: Colors.black87,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 15),
                                  textStyle: GoogleFonts.poppins(
                                      fontSize: 16, fontWeight: FontWeight.bold),
                                ),
                                onPressed: _save,
                              ),
                        const SizedBox(height: 10),
                        const Text(
                          'Para trocar o e-mail de acesso ou corrigir o CPF/CNPJ, fale com o suporte.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white38, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
    );
  }
}
