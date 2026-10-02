// lib/screens/admin_ads_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

const List<Color> _adColorPalette = [
  Color(0xFF0F6E56),
  Color(0xFF00E6A8),
  Color(0xFF0C447C),
  Color(0xFF378ADD),
  Color(0xFF534AB7),
  Color(0xFF7F77DD),
  Color(0xFF993C1D),
  Color(0xFFD85A30),
  Color(0xFFB91C4C),
  Color(0xFF1A1A1A),
  Color(0xFF4A4A4A),
  Color(0xFFFFFFFF),
];

String _colorToHex(Color color) =>
    '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';

Color _hexToColor(String? hex, {Color fallback = const Color(0xFF0F6E56)}) {
  if (hex == null || hex.isEmpty) return fallback;
  final cleaned = hex.replaceFirst('#', '');
  final value = int.tryParse(cleaned, radix: 16);
  if (value == null) return fallback;
  return Color(0xFF000000 | value);
}

Color _darken(Color color, [double amount = 0.25]) {
  final hsl = HSLColor.fromColor(color);
  final darkened = hsl.withLightness((hsl.lightness - amount).clamp(0.0, 1.0));
  return darkened.toColor();
}

class AdminAdsScreen extends StatefulWidget {
  const AdminAdsScreen({super.key});

  @override
  State<AdminAdsScreen> createState() => _AdminAdsScreenState();
}

class _AdminAdsScreenState extends State<AdminAdsScreen> {
  static const Color accentColor = Color(0xFFFFC107);

  Future<void> _toggleActive(String adId, bool current) async {
    await FirebaseFirestore.instance
        .collection('ads')
        .doc(adId)
        .update({'isActive': !current});
  }

  Future<void> _deleteAd(String adId) async {
    await FirebaseFirestore.instance.collection('ads').doc(adId).delete();
  }

  Future<void> _showAdForm(
      {String? adId, Map<String, dynamic>? existing}) async {
    final titleController =
        TextEditingController(text: existing?['title'] ?? '');
    final subtitleController =
        TextEditingController(text: existing?['subtitle'] ?? '');
    final badgeController =
        TextEditingController(text: existing?['badge'] ?? 'OFERTA');
    final linkController =
        TextEditingController(text: existing?['linkUrl'] ?? '');
    final orderController =
        TextEditingController(text: (existing?['order'] ?? 0).toString());
    final imageController =
        TextEditingController(text: existing?['backgroundImageUrl'] ?? '');
    Color selectedBg = _hexToColor(existing?['backgroundColorHex'] as String?);
    bool useWhiteText = (existing?['textColorHex'] as String?) != '#000000';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final hasImage = imageController.text.trim().isNotEmpty;
          final textColor = useWhiteText ? Colors.white : Colors.black;

          return AlertDialog(
            backgroundColor: Colors.grey[900],
            title: Text(adId == null ? 'Novo Anúncio' : 'Editar Anúncio',
                style: GoogleFonts.orbitron(color: accentColor, fontSize: 16)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Prévia ao vivo — mostra exatamente como vai ficar no banner.
                  Container(
                    height: 100,
                    width: double.infinity,
                    clipBehavior: Clip.antiAlias,
                    decoration:
                        BoxDecoration(borderRadius: BorderRadius.circular(12)),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (hasImage)
                          Image.network(
                            imageController.text.trim(),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                Container(color: selectedBg),
                          )
                        else
                          Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [selectedBg, _darken(selectedBg)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                            ),
                          ),
                        if (hasImage)
                          Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  selectedBg.withValues(alpha: 0.35),
                                  selectedBg.withValues(alpha: 0.85)
                                ],
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: Text(
                              titleController.text.trim().isEmpty
                                  ? 'Título do anúncio'
                                  : titleController.text.trim(),
                              style: TextStyle(
                                  color: textColor,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: titleController,
                    onChanged: (_) => setDialogState(() {}),
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                        labelText: 'Título',
                        labelStyle: TextStyle(color: Colors.white54)),
                  ),
                  TextField(
                    controller: subtitleController,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                        labelText: 'Subtítulo',
                        labelStyle: TextStyle(color: Colors.white54)),
                  ),
                  TextField(
                    controller: badgeController,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                        labelText: 'Selo (ex: OFERTA)',
                        labelStyle: TextStyle(color: Colors.white54)),
                  ),
                  TextField(
                    controller: linkController,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                        labelText: 'Link (opcional)',
                        labelStyle: TextStyle(color: Colors.white54)),
                  ),
                  TextField(
                    controller: orderController,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                        labelText: 'Ordem de exibição',
                        labelStyle: TextStyle(color: Colors.white54)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: imageController,
                    onChanged: (_) => setDialogState(() {}),
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                        labelText: 'URL da imagem de fundo (opcional)',
                        labelStyle: TextStyle(color: Colors.white54)),
                  ),
                  const SizedBox(height: 14),
                  Text('Cor de fundo',
                      style: GoogleFonts.rajdhani(
                          color: Colors.white70, fontSize: 13)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _adColorPalette.map((color) {
                      final isSelected =
                          color.toARGB32() == selectedBg.toARGB32();
                      return GestureDetector(
                        onTap: () => setDialogState(() => selectedBg = color),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                                color:
                                    isSelected ? accentColor : Colors.white24,
                                width: isSelected ? 3 : 1),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Text('Cor do texto',
                      style: GoogleFonts.rajdhani(
                          color: Colors.white70, fontSize: 13)),
                  const SizedBox(height: 8),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('Branco')),
                      ButtonSegment(value: false, label: Text('Preto')),
                    ],
                    selected: {useWhiteText},
                    onSelectionChanged: (s) =>
                        setDialogState(() => useWhiteText = s.first),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancelar',
                      style: TextStyle(color: Colors.grey))),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: accentColor,
                    foregroundColor: Colors.black),
                onPressed: () async {
                  final title = titleController.text.trim();
                  if (title.isEmpty) {
                    ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                        content: Text('O título é obrigatório.'),
                        backgroundColor: Colors.orangeAccent));
                    return;
                  }
                  final data = {
                    'title': title,
                    'subtitle': subtitleController.text.trim(),
                    'badge': badgeController.text.trim().isEmpty
                        ? 'OFERTA'
                        : badgeController.text.trim(),
                    'linkUrl': linkController.text.trim(),
                    'order': int.tryParse(orderController.text.trim()) ?? 0,
                    'backgroundImageUrl': imageController.text.trim(),
                    'backgroundColorHex': _colorToHex(selectedBg),
                    'textColorHex': useWhiteText ? '#FFFFFF' : '#000000',
                    'isActive': existing?['isActive'] ?? true,
                  };
                  if (adId == null) {
                    data['createdAt'] = FieldValue.serverTimestamp();
                    await FirebaseFirestore.instance
                        .collection('ads')
                        .add(data);
                  } else {
                    await FirebaseFirestore.instance
                        .collection('ads')
                        .doc(adId)
                        .update(data);
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Salvar'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      appBar: AppBar(
        title:
            Text('Anúncios', style: GoogleFonts.orbitron(color: accentColor)),
        backgroundColor: Colors.black,
        elevation: 0,
        iconTheme: const IconThemeData(color: accentColor),
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: accentColor,
        foregroundColor: Colors.black,
        onPressed: () => _showAdForm(),
        child: const Icon(Icons.add),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('ads')
            .orderBy('order')
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
                child: CircularProgressIndicator(color: accentColor));
          }
          final docs = snapshot.data?.docs ?? [];
          if (docs.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Nenhum anúncio cadastrado ainda.\nO app mostra os anúncios padrão até você criar o primeiro aqui.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54),
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 80),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data() as Map<String, dynamic>;
              final adId = docs[index].id;
              final isActive = data['isActive'] != false;
              final bgColor =
                  _hexToColor(data['backgroundColorHex'] as String?);
              return Card(
                color: Colors.grey[900],
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(backgroundColor: bgColor, radius: 14),
                  title: Text(data['title'] ?? '',
                      style: TextStyle(
                          color: isActive ? Colors.white : Colors.white38)),
                  subtitle: Text(
                      '${data['badge'] ?? ''} • ${data['subtitle'] ?? ''}',
                      style:
                          const TextStyle(color: Colors.white54, fontSize: 12)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch(
                          value: isActive,
                          activeThumbColor: accentColor,
                          onChanged: (_) => _toggleActive(adId, isActive)),
                      IconButton(
                        icon: const Icon(Icons.edit_outlined,
                            color: Colors.white54, size: 20),
                        onPressed: () =>
                            _showAdForm(adId: adId, existing: data),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: Colors.redAccent, size: 20),
                        onPressed: () => _deleteAd(adId),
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
