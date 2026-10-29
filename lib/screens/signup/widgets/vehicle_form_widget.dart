// lib/screens/signup/widgets/vehicle_form_widget.dart

import 'package:carbon/services/fipe_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';

class VehicleFormWidget extends StatefulWidget {
  final String userId;
  final String accountType; // 'PF' ou 'PJ'
  final VoidCallback? onPreviousPage; // Para o fluxo PF

  /// Quando informado, mostra o botão "Cadastrar veículo depois" e o
  /// cadastro do veículo deixa de ser obrigatório para concluir a conta.
  final VoidCallback? onSkip;

  const VehicleFormWidget({
    super.key,
    required this.userId,
    required this.accountType,
    this.onPreviousPage,
    this.onSkip,
  });

  @override
  State<VehicleFormWidget> createState() => _VehicleFormWidgetState();
}

class _VehicleFormWidgetState extends State<VehicleFormWidget> {
  final _vehicleDataFormKey = GlobalKey<FormState>();
  bool _isLoading = false;
  final _fipeService = FipeService();

  String? _selectedCategory;
  final _plateController = TextEditingController();
  final _nicknameController = TextEditingController();

  // --- Caminho FIPE (Carro/Moto/Caminhao) ---
  bool _fipeManualOverride = false;
  List<FipeBrand> _fipeBrands = [];
  FipeBrand? _selectedFipeBrand;
  List<FipeVehicleOption> _fipeVehicles = [];
  FipeVehicleOption? _selectedFipeVehicle;
  FipeVehicleDetail? _fipeDetail;
  bool _isLoadingFipeDetail = false;
  String? _manualFuelOverride;

  int? _extractYearFromFipeName(String nome) {
    final matches = RegExp(r'(19|20)\d{2}').allMatches(nome);
    if (matches.isEmpty) return null;
    return int.tryParse(matches.last.group(0)!);
  }

  // --- Caminho manual (Onibus/Barco/Aviao, ou fallback se a FIPE falhar) ---
  String? _selectedFuel;
  String? _selectedMake;
  String? _selectedModelId;
  Map<String, dynamic>? _selectedModelData;
  List<String> _makes = [];
  List<Map<String, dynamic>> _models = [];
  // Marca/modelo/ano digitados quando não existem no catálogo.
  String? _customMake;
  String? _customModel;
  int? _customYear;
  bool get _hasCustom =>
      _customMake != null && _customModel != null && _customYear != null;
  bool _isFetchingMakes = false;
  bool _isFetchingModels = false;

  final List<String> _vehicleCategories = [
    'Carro',
    'Moto',
    'Onibus',
    'Caminhao',
    'Barco',
    'Aviao'
  ];
  final Map<String, String> _fuelTypes = {
    'gasoline': 'Gasolina',
    'alcohol': 'Etanol (Álcool)',
    'diesel': 'Diesel',
    'flex': 'Flex',
    'electric': 'Elétrico',
    'gnv': 'GNV',
    'hybrid': 'Híbrido',
    'kerosene': 'Querosene (Aviação)',
  };

  // Combustíveis que fazem sentido para cada categoria.
  Map<String, String> get _fuelOptions {
    const byCategory = <String, List<String>>{
      'Carro': ['gasoline', 'alcohol', 'flex', 'diesel', 'electric', 'hybrid', 'gnv'],
      'Moto': ['gasoline', 'alcohol', 'flex', 'electric'],
      'Caminhao': ['diesel', 'gnv', 'electric'],
      'Onibus': ['diesel', 'electric'],
      'Barco': ['gasoline', 'diesel'],
      'Aviao': ['kerosene', 'gasoline'],
    };
    final keys = byCategory[_selectedCategory] ?? _fuelTypes.keys.toList();
    return {for (final k in keys) k: _fuelTypes[k] ?? k};
  }

  static const Color primaryColor = Color(0xFF00BFFF);
  static const Color secondaryColor = Color(0xFF00FFFF);
  static final Color errorColor = Colors.redAccent[100]!;
  static final Color labelColor = Colors.grey[400]!;
  static const Color textColor = Colors.white;

  bool get _categorySupportsFipe =>
      _selectedCategory == 'Carro' ||
      _selectedCategory == 'Moto' ||
      _selectedCategory == 'Caminhao';
  bool get _usesFipe => _categorySupportsFipe && !_fipeManualOverride;

  @override
  void dispose() {
    _plateController.dispose();
    _nicknameController.dispose();
    super.dispose();
  }

  String _tipoVeiculoForFipe(String category) {
    switch (category) {
      case 'Carro':
        return 'carros';
      case 'Moto':
        return 'motos';
      case 'Caminhao':
        return 'caminhoes';
      default:
        return 'carros';
    }
  }

  /// A FIPE já traz o combustível — nunca deixamos o usuário escolher
  /// manualmente aqui quando a FIPE responde, evita declarar elétrico num
  /// carro que não é. Só entra a seleção manual quando a FIPE genuinamente
  /// não tem esse dado (ver _manualFuelOverride).
  String _mapFipeFuelToFuelKey(String? combustivel) {
    final c = (combustivel ?? '').toLowerCase();
    if (c.contains('elétr') || c.contains('eletr')) return 'electric';
    if (c.contains('híbrid') || c.contains('hibrid')) return 'hybrid';
    if (c.contains('diesel')) return 'diesel';
    if (c.contains('gnv') || c.contains('gás natural')) return 'gnv';
    if (c.contains('álcool') || c.contains('alcool') || c.contains('etanol')) {
      return 'alcohol';
    }
    if (c.contains('gasolina')) return 'gasoline';
    if (c.contains('flex')) return 'flex';
    return 'flex';
  }

  Future<void> _fetchFipeBrands() async {
    setState(() {
      _isFetchingMakes = true;
      _fipeBrands = [];
      _selectedFipeBrand = null;
      _fipeVehicles = [];
      _selectedFipeVehicle = null;
      _fipeDetail = null;
      _manualFuelOverride = null;
    });
    try {
      final brands =
          await _fipeService.getBrands(_tipoVeiculoForFipe(_selectedCategory!));
      if (mounted) setState(() => _fipeBrands = brands);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao buscar marcas na FIPE: $e'),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isFetchingMakes = false);
    }
  }

  Future<void> _fetchFipeVehicles(FipeBrand brand) async {
    setState(() {
      _isFetchingModels = true;
      _fipeVehicles = [];
      _selectedFipeVehicle = null;
      _fipeDetail = null;
      _manualFuelOverride = null;
    });
    try {
      final vehicles = await _fipeService.getVehicles(
          _tipoVeiculoForFipe(_selectedCategory!), brand.codigo);
      if (mounted) setState(() => _fipeVehicles = vehicles);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao buscar modelos na FIPE: $e'),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isFetchingModels = false);
    }
  }

  Future<void> _fetchFipeDetail(FipeVehicleOption vehicle) async {
    setState(() {
      _isLoadingFipeDetail = true;
      _fipeDetail = null;
      _manualFuelOverride = null;
    });
    final detail = await _fipeService.getPrice(vehicle.codigoFipe);
    if (mounted) {
      setState(() {
        _fipeDetail = detail;
        _isLoadingFipeDetail = false;
      });
      if (detail == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Não conseguimos confirmar o combustível na FIPE. Selecione manualmente abaixo, ou tente outro veículo.'),
            backgroundColor: Colors.orangeAccent));
      }
    }
  }

  Future<void> _fetchMakes() async {
    if (_selectedCategory == null || _selectedFuel == null) return;
    final category = _selectedCategory!;
    final fuel = _selectedFuel!;
    setState(() {
      _isFetchingMakes = true;
      _makes = [];
      _selectedMake = null;
      _models = [];
      _selectedModelId = null;
      _selectedModelData = null;
      _customMake = null;
      _customModel = null;
      _customYear = null;
    });
    try {
      final db = FirebaseFirestore.instance;
      var makes = <String>[];

      // 1) lista pronta (1 leitura) gerada pelo script de catálogo
      try {
        final meta =
            await db.collection('vehicle_catalog_makes').doc('${category}__$fuel').get();
        final list = meta.data()?['makes'];
        if (list is List) makes = list.map((e) => e.toString()).toList();
      } catch (_) {}

      // 2) consulta pelos combustíveis aceitos pelo modelo
      if (makes.isEmpty) {
        final snap = await db
            .collection('vehicle_models')
            .where('category', isEqualTo: category)
            .where('fuels', arrayContains: fuel)
            .get();
        makes = snap.docs
            .map((d) => (d.data()['make'] ?? '').toString())
            .where((m) => m.isNotEmpty)
            .toSet()
            .toList();
      }

      // 3) catálogo antigo (campo "fuel")
      if (makes.isEmpty) {
        final snap = await db
            .collection('vehicle_models')
            .where('category', isEqualTo: category)
            .where('fuel', isEqualTo: fuel)
            .get();
        makes = snap.docs
            .map((d) => (d.data()['make'] ?? '').toString())
            .where((m) => m.isNotEmpty)
            .toSet()
            .toList();
      }
      makes.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

      if (mounted) {
        setState(() => _makes = makes);
        if (makes.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text(
                    'Ainda não temos marcas para este combustível. Use "informar marca e modelo" abaixo.'),
                backgroundColor: Colors.orangeAccent),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text("Erro ao buscar marcas: $e"),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isFetchingMakes = false);
    }
  }

  Future<void> _fetchModels() async {
    if (_selectedCategory == null ||
        _selectedFuel == null ||
        _selectedMake == null) {
      return;
    }
    setState(() {
      _isFetchingModels = true;
      _models = [];
      _selectedModelId = null;
    });
    try {
      final db = FirebaseFirestore.instance;
      var docs = (await db
              .collection('vehicle_models')
              .where('category', isEqualTo: _selectedCategory)
              .where('fuels', arrayContains: _selectedFuel)
              .where('make', isEqualTo: _selectedMake)
              .get())
          .docs;
      if (docs.isEmpty) {
        docs = (await db
                .collection('vehicle_models')
                .where('category', isEqualTo: _selectedCategory)
                .where('fuel', isEqualTo: _selectedFuel)
                .where('make', isEqualTo: _selectedMake)
                .get())
            .docs;
      }
      final models = docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;
        return data;
      }).toList()
        ..sort((a, b) {
          final byModel = (a['model'] ?? '')
              .toString()
              .toLowerCase()
              .compareTo((b['model'] ?? '').toString().toLowerCase());
          if (byModel != 0) return byModel;
          return ((b['year'] as num?) ?? 0).compareTo((a['year'] as num?) ?? 0);
        });
      if (mounted) setState(() => _models = models);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text("Erro ao buscar modelos: $e"),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isFetchingModels = false);
    }
  }

  void _toggleManualOverride() {
    setState(() {
      _fipeManualOverride = !_fipeManualOverride;
      _selectedFipeBrand = null;
      _fipeVehicles = [];
      _selectedFipeVehicle = null;
      _fipeDetail = null;
      _manualFuelOverride = null;
      _selectedFuel = null;
      _selectedMake = null;
      _models = [];
      _selectedModelId = null;
      _selectedModelData = null;
      _customMake = null;
      _customModel = null;
      _customYear = null;
      _makes = [];
    });
    if (!_fipeManualOverride) {
      _fetchFipeBrands();
    }
  }

  Future<void> _submitVehicleForm() async {
    final isVehicleDataValid =
        _vehicleDataFormKey.currentState?.validate() ?? false;
    if (!isVehicleDataValid) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('Verifique os dados do veículo.'),
          backgroundColor: errorColor));
      return;
    }

    if (_usesFipe) {
      if (_selectedFipeVehicle == null ||
          (_fipeDetail == null && _manualFuelOverride == null)) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Selecione um veículo e o combustível para continuar.'),
            backgroundColor: Colors.orangeAccent));
        return;
      }
    } else {
      if (!_hasCustom && (_selectedModelId == null || _selectedModelData == null)) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: const Text('Verifique os dados do veículo.'),
            backgroundColor: errorColor));
        return;
      }
    }

    setState(() => _isLoading = true);
    try {
      String modelId;
      int year;

      if (_usesFipe) {
        final fuelKey = _manualFuelOverride ??
            _mapFipeFuelToFuelKey(_fipeDetail?.combustivel);
        final fallbackYear =
            _extractYearFromFipeName(_selectedFipeVehicle!.nome) ??
                DateTime.now().year;
        final callable =
            FirebaseFunctions.instanceFor(region: 'southamerica-east1')
                .httpsCallable('ensureFipeVehicleModel');
        final response = await callable.call<Map<Object?, Object?>>({
          'make': _fipeDetail?.marca ?? _selectedFipeBrand!.nome,
          'model': _fipeDetail?.modelo ?? _selectedFipeVehicle!.nome,
          'year': _fipeDetail?.anoModelo ?? fallbackYear,
          'category': _selectedCategory,
          'fuelKey': fuelKey,
        });
        modelId = response.data['modelId'] as String;
        year = _fipeDetail?.anoModelo ?? fallbackYear;
      } else if (_hasCustom && _selectedModelId == null) {
        final callable =
            FirebaseFunctions.instanceFor(region: 'southamerica-east1')
                .httpsCallable('ensureFipeVehicleModel');
        final response = await callable.call<Map<Object?, Object?>>({
          'make': _customMake,
          'model': _customModel,
          'year': _customYear,
          'category': _selectedCategory,
          'fuelKey': _selectedFuel,
        });
        modelId = response.data['modelId'] as String;
        year = _customYear!;
      } else {
        modelId = _selectedModelId!;
        year = (_selectedModelData!['year'] as num).toInt();
      }

      final registerCallable =
          FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('registerVehicle');
      await registerCallable.call<Map<Object?, Object?>>({
        'modelId': modelId,
        'licensePlate': _plateController.text.trim().toUpperCase(),
        'year': year,
        'category': _selectedCategory,
        'nickname': _nicknameController.text.trim().isNotEmpty
            ? _nicknameController.text.trim()
            : null,
        // combustível que o veículo realmente usa (define o fator de emissão)
        if ((_usesFipe
                ? (_manualFuelOverride ??
                    _mapFipeFuelToFuelKey(_fipeDetail?.combustivel))
                : _selectedFuel) !=
            null)
          'fuel': _usesFipe
              ? (_manualFuelOverride ??
                  _mapFipeFuelToFuelKey(_fipeDetail?.combustivel))
              : _selectedFuel,
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Veículo cadastrado com sucesso! Bem-vindo(a)!'),
            backgroundColor: Colors.green));
        // Volta ao AuthGate, que abre a casca de segmentos.
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      if (mounted) {
        String message = e.toString();
        if (e is FirebaseFunctionsException && e.code == 'already-exists') {
          message = 'Essa placa já está cadastrada no sistema.';
        }
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao salvar veículo: $message'),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  InputDecoration _inputDecoration(
      {required String labelText,
      required IconData prefixIcon,
      Widget? suffixIconWidget}) {
    return InputDecoration(
      labelText: labelText,
      labelStyle: GoogleFonts.poppins(
          textStyle: TextStyle(color: labelColor, fontSize: 14)),
      prefixIcon: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0),
          child:
              Icon(prefixIcon, color: primaryColor.withAlpha(204), size: 20)),
      suffixIcon: suffixIconWidget,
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
          borderSide: const BorderSide(color: secondaryColor, width: 1.5)),
      errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12.0),
          borderSide: BorderSide(color: errorColor)),
      focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12.0),
          borderSide: BorderSide(color: errorColor, width: 1.5)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Form(
        key: _vehicleDataFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
                widget.accountType == 'PJ'
                    ? 'Agora, cadastre o primeiro veículo da frota'
                    : 'Informe os dados do seu veículo principal',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: primaryColor,
                    fontSize: 20,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 30),
            DropdownButtonFormField<String>(
              initialValue: _selectedCategory,
              hint: const Text('Selecione a Categoria *'),
              style: const TextStyle(color: textColor),
              dropdownColor: Colors.grey[850],
              decoration: _inputDecoration(
                  labelText: 'Categoria*', prefixIcon: Icons.category),
              items: _vehicleCategories
                  .map((cat) => DropdownMenuItem(value: cat, child: Text(cat)))
                  .toList(),
              onChanged: (value) {
                setState(() {
                  _selectedCategory = value;
                  _fipeManualOverride = false;
                  _selectedFipeBrand = null;
                  _fipeVehicles = [];
                  _selectedFipeVehicle = null;
                  _fipeDetail = null;
                  _manualFuelOverride = null;
                  _selectedFuel = null;
                  _selectedMake = null;
                  _selectedModelId = null;
                  _selectedModelData = null;
                  _customMake = null;
                  _customModel = null;
                  _customYear = null;
                  _makes = [];
                  _models = [];
                });
                if (value != null && _categorySupportsFipe) {
                  _fetchFipeBrands();
                }
              },
              validator: (v) => v == null ? 'Obrigatório' : null,
            ),
            const SizedBox(height: 15),
            if (_usesFipe) ..._buildFipeFields() else ..._buildManualFields(),
            if (_categorySupportsFipe)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed:
                        (_isFetchingMakes || _isFetchingModels || _isLoading)
                            ? null
                            : _toggleManualOverride,
                    icon: Icon(
                        _fipeManualOverride ? Icons.search : Icons.edit_note,
                        size: 18),
                    label: Text(_fipeManualOverride
                        ? 'Voltar a buscar na FIPE'
                        : 'Não encontrei meu veículo — cadastrar manualmente'),
                    style:
                        TextButton.styleFrom(foregroundColor: secondaryColor),
                  ),
                ),
              ),
            const SizedBox(height: 15),
            TextFormField(
                controller: _plateController,
                style: const TextStyle(color: textColor),
                decoration: _inputDecoration(
                    labelText: 'Placa*', prefixIcon: Icons.badge_outlined),
                textCapitalization: TextCapitalization.characters,
                maxLength: 7,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'Placa é obrigatória';
                  }
                  return null;
                }),
            const SizedBox(height: 15),
            TextFormField(
                controller: _nicknameController,
                style: const TextStyle(color: textColor),
                decoration: _inputDecoration(
                    labelText: 'Apelido do Veículo (Opcional)',
                    prefixIcon: Icons.label_important_outline)),
            const SizedBox(height: 40),
            _isLoading
                ? const Center(
                    child: SpinKitWave(color: primaryColor, size: 30.0))
                : ElevatedButton.icon(
                    onPressed: _submitVehicleForm,
                    icon: const Icon(Icons.app_registration),
                    label: const Text('Concluir Cadastro'),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        foregroundColor: Colors.black87,
                        padding: const EdgeInsets.symmetric(vertical: 15)),
                  ),
            if (widget.onSkip != null && !_isLoading) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: widget.onSkip,
                child: const Text('Cadastrar veículo depois',
                    style: TextStyle(color: Colors.white70)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _buildFipeFields() {
    return [
      Autocomplete<FipeBrand>(
        key: ValueKey('brand_${_selectedCategory ?? ''}'),
        optionsBuilder: (TextEditingValue value) {
          if (value.text.isEmpty) return _fipeBrands;
          return _fipeBrands.where(
              (b) => b.nome.toLowerCase().contains(value.text.toLowerCase()));
        },
        displayStringForOption: (FipeBrand b) => b.nome,
        onSelected: (FipeBrand value) {
          setState(() => _selectedFipeBrand = value);
          _fetchFipeVehicles(value);
        },
        fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
          return TextFormField(
            controller: controller,
            focusNode: focusNode,
            style: const TextStyle(color: textColor),
            decoration: _inputDecoration(
                labelText: 'Marca*',
                prefixIcon: Icons.factory,
                suffixIconWidget: _isFetchingMakes
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child:
                            SpinKitFadingCircle(color: primaryColor, size: 18))
                    : null),
            validator: (v) => _selectedFipeBrand == null ? 'Obrigatório' : null,
          );
        },
        optionsViewBuilder: (context, onSelected, options) {
          return Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 4,
              color: Colors.grey[850],
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: 260,
                    maxWidth: MediaQuery.of(context).size.width - 60),
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  itemCount: options.length,
                  itemBuilder: (context, index) {
                    final option = options.elementAt(index);
                    return InkWell(
                      onTap: () => onSelected(option),
                      child: Padding(
                        padding: const EdgeInsets.all(14.0),
                        child: Text(option.nome,
                            style: const TextStyle(color: Colors.white)),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
      const SizedBox(height: 15),
      Autocomplete<FipeVehicleOption>(
        key: ValueKey('vehicle_${_selectedFipeBrand?.codigo ?? ''}'),
        optionsBuilder: (TextEditingValue value) {
          if (value.text.isEmpty) return _fipeVehicles;
          return _fipeVehicles.where(
              (v) => v.nome.toLowerCase().contains(value.text.toLowerCase()));
        },
        displayStringForOption: (FipeVehicleOption v) => v.nome,
        onSelected: (FipeVehicleOption value) {
          setState(() => _selectedFipeVehicle = value);
          _fetchFipeDetail(value);
        },
        fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
          return TextFormField(
            controller: controller,
            focusNode: focusNode,
            enabled: _selectedFipeBrand != null,
            style: const TextStyle(color: textColor),
            decoration: _inputDecoration(
                labelText: 'Veículo*',
                prefixIcon: Icons.directions_car,
                suffixIconWidget: _isFetchingModels
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child:
                            SpinKitFadingCircle(color: primaryColor, size: 18))
                    : null),
            validator: (v) =>
                _selectedFipeVehicle == null ? 'Obrigatório' : null,
          );
        },
        optionsViewBuilder: (context, onSelected, options) {
          return Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 4,
              color: Colors.grey[850],
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: 260,
                    maxWidth: MediaQuery.of(context).size.width - 60),
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  itemCount: options.length,
                  itemBuilder: (context, index) {
                    final option = options.elementAt(index);
                    return InkWell(
                      onTap: () => onSelected(option),
                      child: Padding(
                        padding: const EdgeInsets.all(14.0),
                        child: Text(option.nome,
                            style: const TextStyle(color: Colors.white),
                            overflow: TextOverflow.ellipsis),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
      if (_isLoadingFipeDetail)
        const Padding(
          padding: EdgeInsets.only(top: 12, bottom: 4),
          child:
              Center(child: SpinKitFadingCircle(color: primaryColor, size: 22)),
        ),
      if (_fipeDetail != null && !_isLoadingFipeDetail)
        Container(
          margin: const EdgeInsets.only(top: 12, bottom: 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: primaryColor.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: primaryColor.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              const Icon(Icons.local_gas_station,
                  color: primaryColor, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Combustível confirmado pela FIPE: ${_fipeDetail!.combustivel ?? "não informado"}',
                  style: const TextStyle(color: textColor, fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
      if (_fipeDetail == null &&
          !_isLoadingFipeDetail &&
          _selectedFipeVehicle != null)
        Container(
          margin: const EdgeInsets.only(top: 12, bottom: 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.orangeAccent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
            border:
                Border.all(color: Colors.orangeAccent.withValues(alpha: 0.3)),
          ),
          child: DropdownButtonFormField<String>(
            initialValue: _manualFuelOverride,
            isDense: true,
            hint: const Text(
                'FIPE não retornou combustível — selecione manualmente',
                style: TextStyle(color: Colors.orangeAccent, fontSize: 12.5)),
            dropdownColor: Colors.grey[850],
            style: const TextStyle(color: textColor, fontSize: 13),
            decoration: const InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero),
            items: _fuelTypes.entries
                .map(
                    (e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                .toList(),
            onChanged: (value) => setState(() => _manualFuelOverride = value),
          ),
        ),
    ];
  }

  List<Widget> _buildManualFields() {
    return [
      DropdownButtonFormField<String>(
        key: ValueKey('fuel_${_selectedCategory}_$_fipeManualOverride'),
        initialValue: _selectedFuel,
        hint: const Text('Selecione o Combustível *'),
        style: const TextStyle(color: textColor),
        dropdownColor: Colors.grey[850],
        decoration: _inputDecoration(
            labelText: 'Combustível*', prefixIcon: Icons.local_gas_station),
        items: _fuelOptions.entries
            .map((entry) =>
                DropdownMenuItem(value: entry.key, child: Text(entry.value)))
            .toList(),
        onChanged: _selectedCategory == null
            ? null
            : (value) {
                setState(() => _selectedFuel = value);
                if (value != null) _fetchMakes();
              },
        validator: (v) => v == null ? 'Obrigatório' : null,
      ),
      const SizedBox(height: 15),
      DropdownButtonFormField<String>(
        key: ValueKey('make_${_selectedCategory}_$_selectedFuel'),
        initialValue: _selectedMake,
        hint: Text(_isFetchingMakes
            ? 'A carregar...'
            : (_selectedFuel == null
                ? 'Selecione o combustível'
                : (_makes.isEmpty
                    ? 'Nenhuma marca encontrada — use "informar" abaixo'
                    : 'Selecione a Marca *'))),
        style: const TextStyle(color: textColor),
        dropdownColor: Colors.grey[850],
        decoration:
            _inputDecoration(labelText: 'Marca*', prefixIcon: Icons.factory),
        items: _makes
            .map((make) => DropdownMenuItem(value: make, child: Text(make)))
            .toList(),
        onChanged: _makes.isEmpty
            ? null
            : (value) {
                setState(() {
                  _selectedMake = value;
                  _selectedModelId = null;
                  _selectedModelData = null;
                  _customMake = null;
                  _customModel = null;
                  _customYear = null;
                  _models = [];
                });
                if (value != null) _fetchModels();
              },
        validator: (v) => (v == null && !_hasCustom) ? 'Obrigatório' : null,
      ),
      const SizedBox(height: 15),
      DropdownButtonFormField<String>(
        key: ValueKey('model_${_selectedCategory}_${_selectedFuel}_$_selectedMake'),
        initialValue: _selectedModelId,
        hint: _isFetchingModels
            ? const Text('A carregar...')
            : (_selectedMake == null
                ? const Text('Selecione a marca primeiro')
                : const Text('Selecione o Modelo *')),
        style: const TextStyle(color: textColor),
        dropdownColor: Colors.grey[850],
        isExpanded: true,
        decoration: _inputDecoration(
            labelText: 'Modelo*', prefixIcon: Icons.directions_car),
        items: _models.map<DropdownMenuItem<String>>((model) {
          return DropdownMenuItem<String>(
            value: model['id'],
            child: Text("${model['model']} (${model['year']})",
                overflow: TextOverflow.ellipsis),
          );
        }).toList(),
        onChanged: _models.isEmpty
            ? null
            : (value) {
                final selectedModel = _models
                    .firstWhere((m) => m['id'] == value, orElse: () => {});
                if (selectedModel.isNotEmpty) {
                  setState(() {
                    _selectedModelId = value;
                    _selectedModelData = selectedModel;
                  });
                }
              },
        validator: (v) => (v == null && !_hasCustom) ? 'Obrigatório' : null,
      ),
      if (_selectedFuel != null) ...[
        if (_hasCustom)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.greenAccent, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Informado: $_customMake $_customModel ($_customYear)',
                      style: const TextStyle(color: textColor, fontSize: 13.5)),
                ),
                IconButton(
                  tooltip: 'Remover',
                  icon: const Icon(Icons.close, size: 18, color: Colors.white54),
                  onPressed: () => setState(() {
                    _customMake = null;
                    _customModel = null;
                    _customYear = null;
                  }),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _isLoading ? null : _typeCustomModel,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(_makes.isEmpty && !_isFetchingMakes
                ? 'Informar marca e modelo'
                : 'Não achei minha marca/modelo — informar'),
            style: TextButton.styleFrom(foregroundColor: secondaryColor),
          ),
        ),
      ],
    ];
  }

  // Quando a marca/modelo não está no catálogo: o usuário digita e o servidor
  // cria o modelo com o combustível escolhido (nunca bloqueia o cadastro).
  Future<void> _typeCustomModel() async {
    final makeController = TextEditingController(text: _selectedMake ?? '');
    final modelController = TextEditingController();
    final yearController = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: const Text('Informar marca e modelo',
            style: TextStyle(color: textColor)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: makeController,
                style: const TextStyle(color: textColor),
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                    labelText: 'Marca', labelStyle: TextStyle(color: labelColor)),
              ),
              TextField(
                controller: modelController,
                style: const TextStyle(color: textColor),
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                    labelText: 'Modelo (ex.: Uno Mille 1.0)',
                    labelStyle: TextStyle(color: labelColor)),
              ),
              TextField(
                controller: yearController,
                keyboardType: TextInputType.number,
                maxLength: 4,
                style: const TextStyle(color: textColor),
                decoration: InputDecoration(
                    labelText: 'Ano',
                    counterText: '',
                    labelStyle: TextStyle(color: labelColor)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Cancelar', style: TextStyle(color: labelColor))),
          ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Usar')),
        ],
      ),
    );
    final mk = makeController.text.trim();
    final md = modelController.text.trim();
    final yr = int.tryParse(yearController.text.trim());
    makeController.dispose();
    modelController.dispose();
    yearController.dispose();
    if (ok != true) return;
    if (mk.length < 2 || md.isEmpty || yr == null || yr < 1950 || yr > 2030) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Informe marca, modelo e um ano válido.'),
            backgroundColor: Colors.orangeAccent));
      }
      return;
    }
    setState(() {
      _customMake = mk;
      _customModel = md;
      _customYear = yr;
      _selectedModelId = null;
      _selectedModelData = null;
    });
  }
}
