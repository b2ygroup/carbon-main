// lib/screens/inventory/sector_guide_screen.dart
//
// Guia por setor: para o setor escolhido, mostra quais categorias do inventário
// costumam pesar, o que levantar, quais documentos guardar e de onde vem o fator.
// É orientação. Nenhum fator é inventado aqui: o fator entra pela biblioteca de
// referência ou pelo dado do fornecedor/laudo, sempre com a fonte registrada.

import 'package:carbon/screens/inventory/audit_service.dart';
import 'package:carbon/screens/inventory/company_context.dart';
import 'package:carbon/screens/inventory/inventory_entry_screen.dart';
import 'package:carbon/screens/inventory/inventory_models.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

const Color _kPrimary = Color(0xFF00BFFF);
const Color _kCard = Color(0xFF1E1C27);

class _GuideItem {
  final String category;
  final int scope;
  final String relevance;
  final String collect;
  final String documents;
  final String factorFrom;

  const _GuideItem({
    required this.category,
    required this.scope,
    required this.relevance,
    required this.collect,
    required this.documents,
    required this.factorFrom,
  });

  factory _GuideItem.fromMap(Map<dynamic, dynamic> m) => _GuideItem(
        category: (m['category'] ?? '').toString(),
        scope: (m['scope'] as num?)?.toInt() ?? 0,
        relevance: (m['relevance'] ?? 'check').toString(),
        collect: (m['collect'] ?? '').toString(),
        documents: (m['documents'] ?? '').toString(),
        factorFrom: (m['factorFrom'] ?? '').toString(),
      );
}

class _Sector {
  final String id;
  final String name;
  final String summary;
  final List<_GuideItem> items;

  const _Sector(this.id, this.name, this.summary, this.items);

  factory _Sector.fromMap(Map<dynamic, dynamic> m) => _Sector(
        (m['id'] ?? '').toString(),
        (m['name'] ?? '').toString(),
        (m['summary'] ?? '').toString(),
        (m['items'] is List ? m['items'] as List : [])
            .whereType<Map>()
            .map(_GuideItem.fromMap)
            .toList(),
      );
}

class SectorGuideScreen extends StatefulWidget {
  final int year;
  final List<String> knownFacilities;
  const SectorGuideScreen(
      {super.key, required this.year, this.knownFacilities = const []});

  @override
  State<SectorGuideScreen> createState() => _SectorGuideScreenState();
}

class _SectorGuideScreenState extends State<SectorGuideScreen> {
  bool _loading = true;
  String? _error;
  List<_Sector> _sectors = [];
  String? _selected;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await AuditService.call('getInventoryReferences', {});
      final list = res['sectorGuides'] is List ? res['sectorGuides'] as List : [];
      if (!mounted) return;
      setState(() {
        _sectors = list.whereType<Map>().map(_Sector.fromMap).toList();
        _selected ??= _sectors.isEmpty ? null : _sectors.first.id;
      });
    } catch (e) {
      if (mounted) setState(() => _error = AuditService.errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Color _relevanceColor(String r) => r == 'core'
      ? Colors.greenAccent
      : r == 'common'
          ? Colors.lightBlueAccent
          : Colors.white54;

  String _relevanceLabel(String r) => r == 'core'
      ? 'Costuma pesar'
      : r == 'common'
          ? 'Comum no setor'
          : 'Verificar se se aplica';

  Widget _line(IconData icon, String label, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.white38),
          const SizedBox(width: 8),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: const TextStyle(
                    color: Colors.white70, fontSize: 12.5, height: 1.35),
                children: [
                  TextSpan(
                      text: '$label: ',
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w600)),
                  TextSpan(text: text),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemCard(_GuideItem i, bool canWrite) {
    final color = _relevanceColor(i.relevance);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration:
          BoxDecoration(color: _kCard, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                  color: _kPrimary.withAlpha(30),
                  borderRadius: BorderRadius.circular(8)),
              child: Text('Escopo ${i.scope}',
                  style: const TextStyle(
                      color: _kPrimary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 8),
            Text(_relevanceLabel(i.relevance),
                style: TextStyle(
                    color: color, fontSize: 11.5, fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 8),
          Text(InventoryCatalog.labelOf(i.category),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600)),
          _line(Icons.inventory_2_outlined, 'Levantar', i.collect),
          _line(Icons.description_outlined, 'Guardar', i.documents),
          _line(Icons.functions, 'Fator', i.factorFrom),
          if (canWrite)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => InventoryEntryScreen(
                        defaultYear: widget.year,
                        knownFacilities: widget.knownFacilities,
                        initialCategory: i.category))),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Lançar esta fonte'),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canWrite = CompanyContext.current.canWrite;
    _Sector? sector;
    for (final s in _sectors) {
      if (s.id == _selected) sector = s;
    }
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Guia do seu setor',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.grey[900],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _kPrimary))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70)),
                        const SizedBox(height: 12),
                        OutlinedButton(
                            onPressed: _load,
                            child: const Text('Tentar de novo')),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                  children: [
                    const Text(
                      'Escolha o setor para ver o que levantar em cada escopo, quais documentos guardar e de onde vem o fator de emissão. É um roteiro de coleta: o fator só entra com a fonte registrada.',
                      style: TextStyle(
                          color: Colors.white60, fontSize: 12.5, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _selected,
                      isExpanded: true,
                      dropdownColor: Colors.grey[850],
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                      decoration: const InputDecoration(
                        labelText: 'Setor',
                        labelStyle: TextStyle(color: Colors.white60),
                        enabledBorder: OutlineInputBorder(
                            borderSide: BorderSide(color: Colors.white24)),
                        focusedBorder: OutlineInputBorder(
                            borderSide: BorderSide(color: _kPrimary)),
                      ),
                      items: _sectors
                          .map((s) => DropdownMenuItem(
                              value: s.id,
                              child: Text(s.name,
                                  overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) => setState(() => _selected = v),
                    ),
                    if (sector != null) ...[
                      const SizedBox(height: 10),
                      Text(sector.summary,
                          style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              height: 1.4)),
                      ...sector.items.map((i) => _itemCard(i, canWrite)),
                    ],
                  ],
                ),
    );
  }
}
