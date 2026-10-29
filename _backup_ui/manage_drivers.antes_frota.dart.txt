// lib/screens/company/manage_drivers_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:carbon/services/wallet_service.dart';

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

  Future<void> _showAddDriverDialog() async {
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController();
    final emailController = TextEditingController();
    final passwordController = TextEditingController();
    bool isSaving = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.grey[900],
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: Text('Adicionar Motorista',
                  style: GoogleFonts.orbitron(color: primaryColor)),
              content: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: nameController,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                            labelText: 'Nome completo',
                            labelStyle: TextStyle(color: Colors.grey)),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Obrigatório'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: emailController,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                            labelText: 'Email de login',
                            labelStyle: TextStyle(color: Colors.grey)),
                        keyboardType: TextInputType.emailAddress,
                        validator: (v) => (v == null || !v.contains('@'))
                            ? 'Email inválido'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: passwordController,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                            labelText: 'Senha temporária (mín. 6 caracteres)',
                            labelStyle: TextStyle(color: Colors.grey)),
                        obscureText: true,
                        validator: (v) => (v == null || v.length < 6)
                            ? 'Mínimo 6 caracteres'
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('Cancelar',
                      style: TextStyle(color: Colors.white70)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Colors.black),
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (!(formKey.currentState?.validate() ?? false)) {
                            return;
                          }
                          setDialogState(() => isSaving = true);
                          try {
                            await _createDriver(
                              name: nameController.text.trim(),
                              email: emailController.text.trim(),
                              password: passwordController.text.trim(),
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                  content: Text(
                                      'Motorista ${nameController.text.trim()} cadastrado!'),
                                  backgroundColor: Colors.green));
                            }
                          } catch (e) {
                            setDialogState(() => isSaving = false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          'Erro ao cadastrar motorista: $e'),
                                      backgroundColor: errorColor));
                            }
                          }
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
  }

  Future<void> _createDriver({
    required String name,
    required String email,
    required String password,
  }) async {
    // Cria o login do motorista num app secundário do Firebase, para não
    // derrubar a sessão da empresa (que continua logada no app principal).
    final secondaryApp = await Firebase.initializeApp(
      name: 'driverCreation_${DateTime.now().millisecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);

    String newUid;
    try {
      final cred = await secondaryAuth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      newUid = cred.user!.uid;
    } finally {
      await secondaryAuth.signOut();
      await secondaryApp.delete();
    }

    // Grava o documento do motorista usando a sessão principal (a empresa),
    // permitido pela regra que libera criar um usuário cujo companyId
    // aponte para o próprio criador.
    await FirebaseFirestore.instance.collection('users').doc(newUid).set({
      'uid': newUid,
      'email': email,
      'fullName': name,
      'accountType': 'PF',
      'companyId': widget.companyId,
      'createdAt': FieldValue.serverTimestamp(),
    });

    await WalletService().initializeWallet(newUid);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Motoristas — ${widget.companyName}',
            style: GoogleFonts.orbitron()),
        backgroundColor: Colors.black.withValues(alpha: 0.3),
        elevation: 0,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: primaryColor,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Adicionar Motorista'),
        onPressed: _showAddDriverDialog,
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .where('companyId', isEqualTo: widget.companyId)
            .orderBy('createdAt', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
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
          final docs = snapshot.data?.docs ?? [];
          if (docs.isEmpty) {
            return const Center(
              child: Text('Nenhum motorista cadastrado ainda.',
                  style: TextStyle(color: Colors.white70, fontSize: 16)),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data() as Map<String, dynamic>;
              return Card(
                color: Colors.grey[850]?.withAlpha(200),
                margin: const EdgeInsets.symmetric(vertical: 6.0),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: Colors.grey[700]!, width: 0.8),
                ),
                child: ListTile(
                  leading: const CircleAvatar(
                      backgroundColor: Color(0xFF0D2A26),
                      child: Icon(Icons.person, color: primaryColor)),
                  title: Text(data['fullName'] ?? 'Sem nome',
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
                  subtitle: Text(data['email'] ?? '',
                      style: const TextStyle(color: Colors.white70)),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
