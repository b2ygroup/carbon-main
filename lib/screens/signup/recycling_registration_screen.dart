// lib/screens/signup/recycling_registration_screen.dart
//
// Cadastro de reciclagem — PRIMEIRA VERSÃO, spec baseada no que uma empresa
// real de crédito de reciclagem descreveu (MTR, CDF, notas fiscais). Ainda
// não confirmado com o Leonardo — ajustar assim que a spec real vier.
//
// Fluxo: usuário sobe foto/PDF do documento de destinação (fica como
// comprovante), informa tipo e quantidade aproximada de material, e o
// pedido vai pra fila de revisão humana no Admin — mesmo padrão já usado
// pro PIX e pra escritura da área de mata.

import 'package:carbon/screens/dashboard_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

class RecyclingRegistrationScreen extends StatefulWidget {
  final User user;
  const RecyclingRegistrationScreen({super.key, required this.user});

  @override
  State<RecyclingRegistrationScreen> createState() =>
      _RecyclingRegistrationScreenState();
}

class _RecyclingRegistrationScreenState
    extends State<RecyclingRegistrationScreen> {
  static const Color primaryColor =
      Color(0xFFFFC107); // âmbar, mesma cor do ícone de reciclagem na Jornada

  final _materialController = TextEditingController();
  final _quantityController = TextEditingController();
  String _materialType = 'plastico';
  XFile? _documentFile;
  bool _isSaving = false;

  final Map<String, String> _materialTypes = {
    'plastico': 'Plástico',
    'papel': 'Papel / Papelão',
    'metal': 'Metal',
    'vidro': 'Vidro',
    'organico': 'Orgânico / Compostável',
    'eletronico': 'Eletrônico',
    'misto': 'Misto',
  };

  Future<void> _pickDocument() async {
    final picker = ImagePicker();
    final file =
        await picker.pickImage(source: ImageSource.gallery, imageQuality: 70);
    if (file != null) setState(() => _documentFile = file);
  }

  bool get _canSubmit =>
      _documentFile != null &&
      _quantityController.text.trim().isNotEmpty &&
      !_isSaving;

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() => _isSaving = true);

    try {
      final fileName =
          '${widget.user.uid}/${DateTime.now().millisecondsSinceEpoch}_destinacao.jpg';
      final ref = FirebaseStorage.instance
          .ref()
          .child('recycling_documents')
          .child(fileName);
      final bytes = await _documentFile!.readAsBytes();
      final task = await ref.putData(bytes);
      final documentUrl = await task.ref.getDownloadURL();

      await FirebaseFirestore.instance
          .collection('recycling_registrations')
          .add({
        'userId': widget.user.uid,
        'materialType': _materialType,
        'materialDescription': _materialController.text.trim(),
        'quantityApprox': _quantityController.text.trim(),
        'documentUrl': documentUrl,
        'status': 'pending_review', // aprovado manualmente no Admin
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Colors.grey[900],
            title: const Text('Enviado para análise',
                style: TextStyle(color: Colors.white)),
            content: const Text(
              'Seu registro de reciclagem foi enviado. Nossa equipe confirma o documento de destinação e libera o crédito em até alguns dias úteis.',
              style: TextStyle(color: Colors.white70),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('OK', style: TextStyle(color: primaryColor)),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao enviar: $e'),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }

    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const DashboardScreen()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Cadastro de Reciclagem',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.grey[900],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Suba o comprovante de destinação (MTR, CDF ou nota fiscal) do material encaminhado para reciclagem.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 20),
            DropdownButtonFormField<String>(
              initialValue: _materialType,
              dropdownColor: Colors.grey[850],
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Tipo de material',
                labelStyle: TextStyle(color: Colors.white54),
              ),
              items: _materialTypes.entries
                  .map((e) =>
                      DropdownMenuItem(value: e.key, child: Text(e.value)))
                  .toList(),
              onChanged: (v) => setState(() => _materialType = v!),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _quantityController,
              style: const TextStyle(color: Colors.white),
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Quantidade aproximada (kg)',
                labelStyle: TextStyle(color: Colors.white54),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _materialController,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Descrição (opcional)',
                labelStyle: TextStyle(color: Colors.white54),
              ),
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              onPressed: _pickDocument,
              icon: const Icon(Icons.upload_file, color: primaryColor),
              label: Text(
                  _documentFile == null
                      ? 'Anexar documento'
                      : 'Documento anexado ✓',
                  style: const TextStyle(color: primaryColor)),
              style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: primaryColor),
                  padding: const EdgeInsets.symmetric(vertical: 14)),
            ),
            const SizedBox(height: 32),
            _isSaving
                ? const Center(
                    child: CircularProgressIndicator(color: primaryColor))
                : ElevatedButton(
                    onPressed: _canSubmit ? _submit : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          _canSubmit ? primaryColor : Colors.grey[800],
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: const Text('Enviar para análise',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, color: Colors.black)),
                  ),
          ],
        ),
      ),
    );
  }
}
