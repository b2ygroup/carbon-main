// lib/screens/admin_products_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AdminProductsScreen extends StatefulWidget {
  const AdminProductsScreen({super.key});

  @override
  State<AdminProductsScreen> createState() => _AdminProductsScreenState();
}

class _AdminProductsScreenState extends State<AdminProductsScreen> {
  static const Color accentColor = Color(0xFFFFC107);

  final List<String> _categories = [
    'plantio',
    'compensacao_co2',
    'preservacao',
    'queimada',
    'reciclagem',
    'outro'
  ];

  Future<void> _toggleActive(String productId, bool current) async {
    await FirebaseFirestore.instance
        .collection('products')
        .doc(productId)
        .update({'isActive': !current});
  }

  Future<void> _showProductForm(
      {String? productId, Map<String, dynamic>? existing}) async {
    final nameController = TextEditingController(text: existing?['name'] ?? '');
    final descController =
        TextEditingController(text: existing?['description'] ?? '');
    final priceController =
        TextEditingController(text: existing?['priceCoins']?.toString() ?? '');
    final imageController =
        TextEditingController(text: existing?['imageUrl'] ?? '');
    String selectedCategory = existing?['category'] ?? _categories.first;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: Colors.grey[900],
          title: Text(productId == null ? 'Novo Produto' : 'Editar Produto',
              style: GoogleFonts.orbitron(color: accentColor, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'Nome',
                      labelStyle: TextStyle(color: Colors.white54)),
                ),
                TextField(
                  controller: descController,
                  style: const TextStyle(color: Colors.white),
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: 'Descrição',
                      labelStyle: TextStyle(color: Colors.white54)),
                ),
                TextField(
                  controller: priceController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'Preço em B2Y Coins',
                      labelStyle: TextStyle(color: Colors.white54)),
                ),
                TextField(
                  controller: imageController,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'URL da imagem',
                      labelStyle: TextStyle(color: Colors.white54)),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selectedCategory,
                  dropdownColor: Colors.grey[850],
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'Categoria',
                      labelStyle: TextStyle(color: Colors.white54)),
                  items: _categories
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) => setDialogState(
                      () => selectedCategory = v ?? selectedCategory),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child:
                  const Text('Cancelar', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: accentColor, foregroundColor: Colors.black),
              onPressed: () async {
                final name = nameController.text.trim();
                final price = int.tryParse(priceController.text.trim());
                if (name.isEmpty || price == null || price <= 0) {
                  ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                      content: Text('Preencha nome e um preço válido.'),
                      backgroundColor: Colors.orangeAccent));
                  return;
                }
                final data = {
                  'name': name,
                  'description': descController.text.trim(),
                  'priceCoins': price,
                  'imageUrl': imageController.text.trim().isNotEmpty
                      ? imageController.text.trim()
                      : 'https://placehold.co/400x300/1a3d33/00e6a8?text=B2Y+Carbon',
                  'category': selectedCategory,
                  'isActive': existing?['isActive'] ?? true,
                };
                if (productId == null) {
                  data['createdAt'] = FieldValue.serverTimestamp();
                  await FirebaseFirestore.instance
                      .collection('products')
                      .add(data);
                } else {
                  await FirebaseFirestore.instance
                      .collection('products')
                      .doc(productId)
                      .update(data);
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      appBar: AppBar(
        title: Text('Produtos da Loja',
            style: GoogleFonts.orbitron(color: accentColor)),
        backgroundColor: Colors.black,
        elevation: 0,
        iconTheme: const IconThemeData(color: accentColor),
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: accentColor,
        foregroundColor: Colors.black,
        onPressed: () => _showProductForm(),
        child: const Icon(Icons.add),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('products')
            .orderBy('name')
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
                child: CircularProgressIndicator(color: accentColor));
          }
          final docs = snapshot.data?.docs ?? [];
          if (docs.isEmpty) {
            return const Center(
                child: Text('Nenhum produto cadastrado.',
                    style: TextStyle(color: Colors.white54)));
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 80),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data() as Map<String, dynamic>;
              final productId = docs[index].id;
              final isActive = data['isActive'] != false;
              return Card(
                color: Colors.grey[900],
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(Icons.local_offer_outlined,
                      color: isActive ? accentColor : Colors.white24),
                  title: Text(data['name'] ?? '',
                      style: TextStyle(
                          color: isActive ? Colors.white : Colors.white38)),
                  subtitle: Text(
                      '${data['priceCoins'] ?? 0} coins • ${data['category'] ?? '-'}',
                      style:
                          const TextStyle(color: Colors.white54, fontSize: 12)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch(
                        value: isActive,
                        activeThumbColor: accentColor,
                        onChanged: (_) => _toggleActive(productId, isActive),
                      ),
                      IconButton(
                        icon: const Icon(Icons.edit_outlined,
                            color: Colors.white54, size: 20),
                        onPressed: () => _showProductForm(
                            productId: productId, existing: data),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
