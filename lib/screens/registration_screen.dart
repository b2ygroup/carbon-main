// lib/screens/registration_screen.dart

import 'dart:async';

import 'package:carbon/services/fipe_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';

class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key});

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;

  final _plateController = TextEditingController();
  final _yearController = TextEditingController();

  String? _selectedCategory;

  // --- Caminho FIPE (Carro/Moto/Caminhao) ---
  final FipeService _fipeService = FipeService();
  List<FipeBrand> _fipeBrands = [];
  FipeBrand? _selectedFipeBrand;
  List<FipeVehicleOption> _fipeVehicles = [];
  FipeVehicleOption? _selectedFipeVehicle;
  String? _mappedFuelKey;
  bool _isFetchingFipeBrands = false;
  bool _isFetchingFipeVehicles = false;
  bool _isFetchingFipeDetail = false;
  bool _fipeManualOverride = false;

  // --- Placa digitada: a consulta traz os dados do veículo sozinha. A foto da
  // placa só é pedida na hora da viagem. Sem resultado, cai no fluxo manual/FIPE.
  Timer? _plateDebounce;
  bool _isVerifyingPlate = false;
  Map<Object?, Object?>? _plateVehicleInfo;
  bool _usingPlateAutoFill = false;
  String _lastLookedUpPlate = '';
  String? _plateNotice;
  bool _plateNoticeIsWarning = false;
  String? _resolvedMake;
  String? _resolvedModel;

  // --- Caminho manual (Onibus/Barco/Aviao, ou fallback se a FIPE falhar) ---
  String? _selectedFuel;
  String? _selectedMake;
  String? _selectedModelId;
  Map<String, dynamic>? _selectedModelData;
  // Modelo digitado pelo usuário quando não está no catálogo (criado no envio).
  String? _customMake;
  String? _customModel;
  List<String> _makes = [];
  List<Map<String, dynamic>> _models = [];
  bool _isFetchingMakes = false;
  bool _isFetchingModels = false;

  final List<String> _vehicleCategories = [
    'Carro',
    'Moto',
    'Onibus',
    'Caminhao',
    'Barco',
    'Aviao',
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
  static const Color textColor = Colors.white;
  static final Color labelColor = Colors.grey[400]!;
  static final Color errorColor = Colors.redAccent[100]!;
  static const Color iconColor = primaryColor;
  static const Color inputBorderColor = Colors.white24;
  static final Color inputFillColor = Colors.white.withValues(alpha: 0.05);

  bool get _usesFipe =>
      (_selectedCategory == 'Carro' ||
          _selectedCategory == 'Moto' ||
          _selectedCategory == 'Caminhao') &&
      !_fipeManualOverride;

  @override
  void dispose() {
    _plateDebounce?.cancel();
    _plateController.dispose();
    _yearController.dispose();
    super.dispose();
  }

  /// Converte o vehicle_type que a simples-api devolve pra uma das nossas
  /// 6 categorias. Se não reconhecer, devolve null de propósito — melhor
  /// deixar o campo vazio pro usuário confirmar do que adivinhar errado.
  String? _mapVehicleTypeToCategory(String? vehicleType) {
    final vt = (vehicleType ?? '').toUpperCase();
    if (vt.contains('AUTOM') ||
        vt.contains('CAMIONETA') ||
        vt.contains('CAMINHONETE') ||
        vt.contains('UTILIT') ||
        vt.contains('MISTO')) {
      return 'Carro';
    }
    if (vt.contains('MOTOCICLETA') ||
        vt.contains('MOTONETA') ||
        vt.contains('CICLOMOTOR')) {
      return 'Moto';
    }
    if (vt.contains('CAMINH') || vt.contains('TRATOR')) return 'Caminhao';
    if (vt.contains('ONIBUS') ||
        vt.contains('ÔNIBUS') ||
        vt.contains('MICRO')) {
      return 'Onibus';
    }
    return null;
  }

  String _mapFipeCombustivelToFuelKey(String combustivel) {
    final c = combustivel.toLowerCase();
    if (c.contains('elétr') || c.contains('eletr')) return 'electric';
    if (c.contains('híbrid') || c.contains('hibrid')) return 'hybrid';
    if (c.contains('diesel')) return 'diesel';
    if (c.contains('gnv') || c.contains('gás natural')) return 'gnv';
    final temAlcool =
        c.contains('álcool') || c.contains('alcool') || c.contains('etanol');
    // "ALCOOL/GASOLINA" é flex, não etanol puro.
    if (temAlcool && c.contains('gasolina')) return 'flex';
    if (temAlcool) return 'alcohol';
    if (c.contains('gasolina')) return 'gasoline';
    return 'flex';
  }

  static final RegExp _plateRe = RegExp(r'^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$');

  String get _typedPlate =>
      _plateController.text.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  /// Chamado a cada letra digitada. Quando a placa fica completa e válida,
  /// consulta o veículo sozinho (sem foto, sem botão). Se o usuário mexer na
  /// placa depois de um preenchimento automático, descarta o que veio dele.
  void _onPlateChanged(String _) {
    final plate = _typedPlate;
    _plateDebounce?.cancel();
    if (plate != _lastLookedUpPlate) {
      _lastLookedUpPlate = '';
      if (_usingPlateAutoFill) {
        _discardAutoFillAndGoManual();
      }
      if (_plateNotice != null) {
        setState(() => _plateNotice = null);
      }
    }
    if (_plateRe.hasMatch(plate) && plate != _lastLookedUpPlate) {
      _plateDebounce =
          Timer(const Duration(milliseconds: 450), () => _lookupPlate(plate));
    }
  }

  /// Consulta os dados do veículo pela placa digitada. A foto da placa só é
  /// pedida na hora da viagem. Se a consulta falhar ou não achar, o cadastro
  /// segue pelo caminho manual (FIPE/catálogo), com a placa já preenchida.
  Future<void> _lookupPlate(String plate) async {
    if (!mounted) return;
    setState(() {
      _isVerifyingPlate = true;
      _plateNotice = null;
      _plateNoticeIsWarning = false;
    });
    try {
      final response =
          await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('lookupPlate')
              .call<Map<Object?, Object?>>({'plate': plate});
      if (!mounted || _typedPlate != plate) return; // digitou outra placa
      final data = response.data;
      final vehicle = data['vehicle'] as Map<Object?, Object?>?;
      final already = data['alreadyRegistered'] == true;
      _lastLookedUpPlate = plate;

      if (data['found'] == true && vehicle != null) {
        final brand = vehicle['brand'] as String?;
        final model = vehicle['model'] as String?;
        final year = ((vehicle['modelYear'] ?? vehicle['year']) as num?)?.toInt();
        final fuel = vehicle['fuel'] as String?;
        setState(() {
          _isVerifyingPlate = false;
          _plateVehicleInfo = vehicle;
          _usingPlateAutoFill = brand != null && model != null;
          _resolvedMake = brand;
          _resolvedModel = model;
          _selectedCategory =
              _mapVehicleTypeToCategory(vehicle['vehicleType'] as String?);
          _mappedFuelKey =
              fuel != null ? _mapFipeCombustivelToFuelKey(fuel) : null;
          if (year != null) _yearController.text = year.toString();
          _plateNotice = already
              ? 'Essa placa já está cadastrada no sistema. Se for da sua frota, peça ao gestor para liberar o veículo.'
              : null;
          _plateNoticeIsWarning = already;
        });
      } else {
        setState(() {
          _isVerifyingPlate = false;
          _usingPlateAutoFill = false;
          _plateNotice = already
              ? 'Essa placa já está cadastrada no sistema.'
              : 'Não encontramos essa placa na base. Preencha os dados do veículo abaixo.';
          _plateNoticeIsWarning = true;
        });
      }
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      setState(() {
        _isVerifyingPlate = false;
        _usingPlateAutoFill = false;
        _plateNotice = e.code == 'invalid-argument'
            ? (e.message ?? 'Placa inválida.')
            : 'Consulta automática indisponível agora. Preencha os dados do veículo abaixo.';
        _plateNoticeIsWarning = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isVerifyingPlate = false;
        _usingPlateAutoFill = false;
        _plateNotice =
            'Sem conexão para consultar a placa. Preencha os dados do veículo abaixo.';
        _plateNoticeIsWarning = true;
      });
    }
  }

  void _discardAutoFillAndGoManual() {
    setState(() {
      _usingPlateAutoFill = false;
      _resolvedMake = null;
      _resolvedModel = null;
      _selectedCategory = null;
      _mappedFuelKey = null;
      _fipeManualOverride = false;
      _selectedFipeBrand = null;
      _fipeVehicles = [];
      _selectedFipeVehicle = null;
      _selectedFuel = null;
      _customMake = null;
      _customModel = null;
      _selectedMake = null;
      _selectedModelId = null;
      _selectedModelData = null;
      _makes = [];
      _models = [];
      _yearController.clear();
      _plateVehicleInfo = null;
      // Mantém a placa digitada — só o aproveitamento automático é descartado.
    });
  }

  Future<void> _selectCategory() async {
    final result = await _showSelectionDialog(
      title: 'Selecione a Categoria',
      items: _vehicleCategories,
      currentSelection: _selectedCategory,
    );
    if (result == null) return;

    setState(() {
      _selectedCategory = result;
      _fipeManualOverride = false;
      _selectedFipeBrand = null;
      _fipeVehicles = [];
      _selectedFipeVehicle = null;
      if (!_usingPlateAutoFill) _mappedFuelKey = null;
      _selectedFuel = null;
      _customMake = null;
      _customModel = null;
      _selectedMake = null;
      _selectedModelId = null;
      _selectedModelData = null;
      _makes = [];
      _models = [];
      if (!_usingPlateAutoFill) _yearController.clear();
    });

    if (!_usingPlateAutoFill && _usesFipe) {
      await _fetchFipeBrands();
    }
  }

  Future<void> _fetchFipeBrands() async {
    final tipo = _fipeTipoVeiculo;
    if (tipo == null) return;
    setState(() {
      _isFetchingFipeBrands = true;
      _fipeBrands = [];
    });
    try {
      final brands = await _fipeService.getBrands(tipo);
      if (mounted) setState(() => _fipeBrands = brands);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao buscar marcas na FIPE: $e'),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isFetchingFipeBrands = false);
    }
  }

  String? get _fipeTipoVeiculo {
    switch (_selectedCategory) {
      case 'Carro':
        return 'carros';
      case 'Moto':
        return 'motos';
      case 'Caminhao':
        return 'caminhoes';
      default:
        return null;
    }
  }

  Future<void> _selectFipeBrand() async {
    if (_selectedCategory == null) return;
    final result = await _showSelectionDialog(
      title: 'Selecione a Marca',
      items: _fipeBrands.map((b) => b.nome).toList(),
      currentSelection: _selectedFipeBrand?.nome,
      isLoading: _isFetchingFipeBrands,
    );
    if (result == null) return;

    final brand = _fipeBrands.firstWhere((b) => b.nome == result);
    if (brand.codigo != _selectedFipeBrand?.codigo) {
      setState(() {
        _selectedFipeBrand = brand;
        _fipeVehicles = [];
        _selectedFipeVehicle = null;
        _mappedFuelKey = null;
        _yearController.clear();
      });
      await _fetchFipeVehicles();
    }
  }

  Future<void> _fetchFipeVehicles() async {
    final tipo = _fipeTipoVeiculo;
    final brand = _selectedFipeBrand;
    if (tipo == null || brand == null) return;
    debugPrint(
        '[FIPE] Buscando veículos: tipo=$tipo, marca=${brand.nome}, codigo=${brand.codigo}');
    setState(() {
      _isFetchingFipeVehicles = true;
      _fipeVehicles = [];
    });
    try {
      final vehicles = await _fipeService.getVehicles(tipo, brand.codigo);
      debugPrint('[FIPE] Veículos recebidos: ${vehicles.length}');
      setState(() => _fipeVehicles = vehicles);
    } catch (e) {
      debugPrint('[FIPE] Erro ao buscar veículos: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao buscar modelos na FIPE: $e'),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isFetchingFipeVehicles = false);
    }
  }

  Future<void> _selectFipeVehicle() async {
    if (_selectedFipeBrand == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Selecione a marca primeiro.'),
          backgroundColor: Colors.orangeAccent));
      return;
    }
    FocusScope.of(context).unfocus();
    final String? vehicleName = await _showSelectionDialog(
      title: 'Selecione o Modelo/Ano',
      items: _fipeVehicles.map((v) => v.nome).toList(),
      currentSelection: _selectedFipeVehicle?.nome,
      isLoading: _isFetchingFipeVehicles,
    );
    if (vehicleName == null) return;

    final vehicle = _fipeVehicles.firstWhere((v) => v.nome == vehicleName);
    setState(() {
      _selectedFipeVehicle = vehicle;
      _mappedFuelKey = null;
      _yearController.clear();
    });
    await _fetchFipeDetail();
  }

  Future<void> _fetchFipeDetail() async {
    final vehicle = _selectedFipeVehicle;
    if (vehicle == null) return;
    setState(() => _isFetchingFipeDetail = true);
    try {
      final detail = await _fipeService.getPrice(vehicle.codigoFipe);
      if (detail == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'Não foi possível confirmar o combustível pela FIPE. Tente selecionar o modelo de novo.'),
              backgroundColor: Colors.orangeAccent));
        }
        return;
      }
      final fuelKey = detail.combustivel != null
          ? _mapFipeCombustivelToFuelKey(detail.combustivel!)
          : null;
      setState(() {
        _mappedFuelKey = fuelKey;
        if (detail.anoModelo != null) {
          _yearController.text = detail.anoModelo.toString();
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text("Erro ao buscar detalhe na FIPE: $e"),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isFetchingFipeDetail = false);
    }
  }

  Future<void> _selectFuel() async {
    if (_selectedCategory == null) return;
    final result = await _showSelectionDialog(
      title: 'Selecione o Combustível',
      items: _fuelOptions.values.toList(),
      currentSelection:
          _selectedFuel != null ? _fuelTypes[_selectedFuel] : null,
    );
    if (result == null) return;

    final fuelKey = _fuelOptions.entries.firstWhere((e) => e.value == result).key;
    if (fuelKey != _selectedFuel) {
      setState(() {
        _selectedFuel = fuelKey;
        _selectedMake = null;
        _selectedModelId = null;
        _selectedModelData = null;
        _customMake = null;
        _customModel = null;
        _makes = [];
        _models = [];
      });
      await _fetchMakesForCategoryAndFuel();
    }
  }

  Future<void> _fetchMakesForCategoryAndFuel() async {
    if (_selectedCategory == null || _selectedFuel == null) return;
    final category = _selectedCategory!;
    final fuel = _selectedFuel!;
    setState(() {
      _isFetchingMakes = true;
      _makes = [];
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

      // 2) consulta direta pelos combustíveis aceitos pelo modelo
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

      // 3) catálogo antigo (só campo "fuel")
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
      if (mounted) setState(() => _makes = makes);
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

  Future<void> _selectMake() async {
    if (_selectedFuel == null) return;
    final result = await _showSelectionDialog(
      title: 'Selecione a Marca',
      items: _makes,
      currentSelection: _selectedMake,
      isLoading: _isFetchingMakes,
    );
    if (result == null) return;

    if (result != _selectedMake) {
      setState(() {
        _selectedMake = result;
        _selectedModelId = null;
        _selectedModelData = null;
        _customMake = null;
        _customModel = null;
        _models = [];
      });
      await _fetchModelsForMake(result);
    }
  }

  Future<void> _fetchModelsForMake(String make) async {
    setState(() {
      _isFetchingModels = true;
      _models = [];
    });
    try {
      final db = FirebaseFirestore.instance;
      var docs = (await db
              .collection('vehicle_models')
              .where('category', isEqualTo: _selectedCategory)
              .where('fuels', arrayContains: _selectedFuel)
              .where('make', isEqualTo: make)
              .get())
          .docs;
      if (docs.isEmpty) {
        docs = (await db
                .collection('vehicle_models')
                .where('category', isEqualTo: _selectedCategory)
                .where('fuel', isEqualTo: _selectedFuel)
                .where('make', isEqualTo: make)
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

  Future<void> _selectModel() async {
    if (_selectedMake == null) return;
    final result = await _showSelectionDialog(
      title: 'Selecione o Modelo',
      items: _models.map((m) => "${m['model']} (${m['year']})").toList(),
      currentSelection: _selectedModelData != null
          ? "${_selectedModelData?['model']} (${_selectedModelData?['year']})"
          : null,
      isLoading: _isFetchingModels,
    );
    if (result == null) return;

    final model =
        _models.firstWhere((m) => "${m['model']} (${m['year']})" == result);
    setState(() {
      _selectedModelId = model['id'];
      _selectedModelData = model;
      _customMake = null;
      _customModel = null;
      final y = model['year'];
      if (y is num && _yearController.text.trim().isEmpty) {
        _yearController.text = y.toInt().toString();
      }
    });
  }

  // Quando a marca/modelo não está no catálogo: o usuário digita e o servidor
  // cria o modelo com o combustível escolhido (nunca bloqueia o cadastro).
  Future<void> _typeCustomModel() async {
    final makeController = TextEditingController(text: _selectedMake ?? '');
    final modelController = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: const Text('Informar marca e modelo',
            style: TextStyle(color: textColor)),
        content: Column(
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
          ],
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
    makeController.dispose();
    modelController.dispose();
    if (ok != true) return;
    if (mk.length < 2 || md.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Informe a marca e o modelo.'),
            backgroundColor: Colors.orangeAccent));
      }
      return;
    }
    setState(() {
      _customMake = mk;
      _customModel = md;
      _selectedModelId = null;
      _selectedModelData = null;
    });
  }

  // --- Submissão ---

  bool get _canSubmit {
    if (_usingPlateAutoFill) {
      return _resolvedMake != null &&
          _resolvedModel != null &&
          _selectedCategory != null &&
          _mappedFuelKey != null &&
          _yearController.text.trim().isNotEmpty;
    }
    if (_selectedCategory == null) return false;
    if (_usesFipe) {
      return _selectedFipeVehicle != null && _mappedFuelKey != null;
    }
    if (_customMake != null && _customModel != null && _selectedFuel != null) {
      return true;
    }
    return _selectedModelId != null && _selectedModelData != null;
  }

  Future<void> _submitForm() async {
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid || !_canSubmit) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Por favor, preencha todos os campos obrigatórios.'),
            backgroundColor: Colors.orangeAccent));
      }
      return;
    }

    setState(() => _isLoading = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('Usuário não autenticado.');

      final int enteredYear = int.tryParse(_yearController.text.trim()) ?? 0;
      if (enteredYear <= 0) throw Exception('Ano inválido.');

      String modelId;
      String makeForMessage;
      String modelForMessage;

      if (_usingPlateAutoFill) {
        final callable =
            FirebaseFunctions.instanceFor(region: 'southamerica-east1')
                .httpsCallable('ensureFipeVehicleModel');
        final response = await callable.call<Map<String, dynamic>>({
          'make': _resolvedMake,
          'model': _resolvedModel,
          'year': enteredYear,
          'category': _selectedCategory,
          'fuelKey': _mappedFuelKey,
        });
        modelId = response.data['modelId'] as String;
        makeForMessage = _resolvedMake!;
        modelForMessage = _resolvedModel!;
      } else if (_usesFipe) {
        final callable =
            FirebaseFunctions.instanceFor(region: 'southamerica-east1')
                .httpsCallable('ensureFipeVehicleModel');
        final response = await callable.call<Map<String, dynamic>>({
          'make': _selectedFipeBrand!.nome,
          'model': _selectedFipeVehicle!.nome,
          'year': enteredYear,
          'category': _selectedCategory,
          'fuelKey': _mappedFuelKey,
        });
        modelId = response.data['modelId'] as String;
        makeForMessage = _selectedFipeBrand!.nome;
        modelForMessage = _selectedFipeVehicle!.nome;
      } else if (_selectedModelId == null &&
          _customMake != null &&
          _customModel != null) {
        final callable =
            FirebaseFunctions.instanceFor(region: 'southamerica-east1')
                .httpsCallable('ensureFipeVehicleModel');
        final response = await callable.call<Map<String, dynamic>>({
          'make': _customMake,
          'model': _customModel,
          'year': enteredYear,
          'category': _selectedCategory,
          'fuelKey': _selectedFuel,
        });
        modelId = response.data['modelId'] as String;
        makeForMessage = _customMake!;
        modelForMessage = _customModel!;
      } else {
        modelId = _selectedModelId!;
        makeForMessage = _selectedModelData?['make'] ?? '';
        modelForMessage = _selectedModelData?['model'] ?? '';
      }

      final registerCallable =
          FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('registerVehicle');
      await registerCallable.call<Map<String, dynamic>>({
        'modelId': modelId,
        'licensePlate': _typedPlate,
        'year': enteredYear,
        'category': _selectedCategory,
        // combustível que o veículo realmente usa (define o fator de emissão)
        if ((_usingPlateAutoFill || _usesFipe ? _mappedFuelKey : _selectedFuel) != null)
          'fuel': (_usingPlateAutoFill || _usesFipe ? _mappedFuelKey : _selectedFuel),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                '$makeForMessage $modelForMessage registrado com sucesso!'),
            backgroundColor: Colors.green));
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        String message = error.toString();
        if (error is FirebaseFunctionsException &&
            error.code == 'already-exists') {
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

  Future<String?> _showSelectionDialog({
    required String title,
    required List<String> items,
    String? currentSelection,
    bool isLoading = false,
  }) async {
    return showDialog<String>(
      context: context,
      builder: (BuildContext context) {
        String searchQuery = '';
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final filteredItems = searchQuery.trim().isEmpty
                ? items
                : items
                    .where((item) => item
                        .toLowerCase()
                        .contains(searchQuery.trim().toLowerCase()))
                    .toList();
            return AlertDialog(
              backgroundColor: Colors.grey[900],
              title:
                  Text(title, style: GoogleFonts.orbitron(color: primaryColor)),
              content: isLoading
                  ? const SizedBox(
                      height: 100,
                      child: Center(
                          child: SpinKitFadingCircle(
                              color: secondaryColor, size: 40.0)))
                  : SizedBox(
                      width: double.maxFinite,
                      height: 420,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextField(
                            autofocus: true,
                            style: const TextStyle(color: textColor),
                            decoration: InputDecoration(
                              hintText: 'Digite para buscar...',
                              hintStyle: TextStyle(color: labelColor),
                              prefixIcon: Icon(Icons.search, color: labelColor),
                              filled: true,
                              fillColor: Colors.black.withValues(alpha: 0.25),
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none),
                            ),
                            onChanged: (value) =>
                                setDialogState(() => searchQuery = value),
                          ),
                          const SizedBox(height: 10),
                          Expanded(
                            child: filteredItems.isEmpty
                                ? Center(
                                    child: Text('Nenhum resultado encontrado',
                                        style: TextStyle(color: labelColor)))
                                : ListView.builder(
                                    shrinkWrap: true,
                                    itemCount: filteredItems.length,
                                    itemBuilder:
                                        (BuildContext context, int index) {
                                      final item = filteredItems[index];
                                      return RadioListTile<String>(
                                        title: Text(item,
                                            style: GoogleFonts.poppins(
                                                color: textColor)),
                                        value: item,
                                        groupValue: currentSelection,
                                        onChanged: (String? value) =>
                                            Navigator.of(context).pop(value),
                                        activeColor: secondaryColor,
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    ),
              actions: <Widget>[
                TextButton(
                  child: Text('Cancelar', style: TextStyle(color: labelColor)),
                  onPressed: () => Navigator.of(context).pop(null),
                ),
              ],
            );
          },
        );
      },
    );
  }

  InputDecoration _inputDecoration(
      {required String labelText, required IconData prefixIcon}) {
    return InputDecoration(
      labelText: labelText,
      labelStyle: GoogleFonts.poppins(
          textStyle: TextStyle(color: labelColor, fontSize: 14)),
      prefixIcon: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0),
          child: Icon(prefixIcon,
              color: iconColor.withValues(alpha: 0.8), size: 20)),
      filled: true,
      fillColor: inputFillColor,
      counterText: "",
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12.0),
          borderSide: const BorderSide(color: inputBorderColor)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12.0),
          borderSide: const BorderSide(color: inputBorderColor)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12.0),
          borderSide: const BorderSide(color: secondaryColor, width: 1.5)),
    );
  }

  Widget _buildSelectionRow({
    required String label,
    required IconData icon,
    String? value,
    VoidCallback? onPressed,
    String? placeholder,
    bool isLoadingIndicator = false,
  }) {
    return InputDecorator(
      decoration: _inputDecoration(labelText: label, prefixIcon: icon),
      child: GestureDetector(
        onTap: onPressed,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
                child: Text(
              value ?? placeholder ?? 'Não selecionado',
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                  textStyle: TextStyle(
                color: value != null
                    ? textColor
                    : labelColor.withValues(alpha: 0.7),
                fontSize: 16,
                fontWeight: value != null ? FontWeight.w500 : FontWeight.normal,
              )),
            )),
            isLoadingIndicator
                ? const SpinKitFadingCircle(color: secondaryColor, size: 18)
                : const Icon(Icons.search, size: 20, color: primaryColor)
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Registrar Novo Veículo',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF1A1A1A),
        elevation: 0,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20.0),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text('Digite a placa para começar',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.rajdhani(
                          color: Colors.white, fontSize: 20)),
                  const SizedBox(height: 6),
                  Text(
                      'Buscamos os dados do veículo automaticamente. A foto da placa só é pedida na hora da viagem.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: labelColor, fontSize: 12.5)),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _plateController,
                    enabled: !_isLoading,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    enableSuggestions: false,
                    maxLength: 8,
                    onChanged: _onPlateChanged,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\-]')),
                      TextInputFormatter.withFunction((o, n) =>
                          n.copyWith(text: n.text.toUpperCase())),
                    ],
                    style: const TextStyle(
                        color: textColor, fontSize: 18, letterSpacing: 2),
                    decoration: _inputDecoration(
                            labelText: 'Placa* (ex.: ABC1D23)',
                            prefixIcon: Icons.pin_outlined)
                        .copyWith(
                      counterText: '',
                      suffixIcon: _isVerifyingPlate
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SpinKitFadingCircle(
                                  color: secondaryColor, size: 18))
                          : (_usingPlateAutoFill
                              ? const Icon(Icons.check_circle,
                                  color: Colors.greenAccent)
                              : null),
                    ),
                    validator: (v) {
                      if (!_plateRe.hasMatch(
                          (v ?? '').toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), ''))) {
                        return 'Informe uma placa válida (ABC1D23 ou ABC1234)';
                      }
                      return null;
                    },
                  ).animate().fadeIn(),
                  if (_plateNotice != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                            _plateNoticeIsWarning
                                ? Icons.info_outline
                                : Icons.check_circle_outline,
                            size: 16,
                            color: _plateNoticeIsWarning
                                ? Colors.orangeAccent
                                : Colors.greenAccent),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(_plateNotice!,
                              style: TextStyle(
                                  color: _plateNoticeIsWarning
                                      ? Colors.orangeAccent
                                      : Colors.greenAccent,
                                  fontSize: 12.5)),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 15),
                  if (_usingPlateAutoFill) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.greenAccent.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: Colors.greenAccent.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.verified,
                                  color: Colors.greenAccent, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '$_resolvedMake $_resolvedModel',
                                  style: const TextStyle(
                                      color: textColor,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Ano ${_yearController.text} · ${_mappedFuelKey != null ? (_fuelTypes[_mappedFuelKey] ?? _mappedFuelKey) : "combustível não confirmado"} · ${_plateVehicleInfo?['color'] ?? ''} · ${_plateVehicleInfo?['city'] ?? ''}/${_plateVehicleInfo?['state'] ?? ''}',
                            style: TextStyle(color: labelColor, fontSize: 12.5),
                          ),
                          if (_mappedFuelKey == null) ...[
                            const SizedBox(height: 10),
                            DropdownButtonFormField<String>(
                              isDense: true,
                              isExpanded: true,
                              hint: const Text(
                                  'Combustível não confirmado — selecione manualmente',
                                  style: TextStyle(
                                      color: Colors.orangeAccent,
                                      fontSize: 12.5)),
                              dropdownColor: Colors.grey[850],
                              style: const TextStyle(
                                  color: textColor, fontSize: 13),
                              decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero),
                              items: _fuelTypes.entries
                                  .map((e) => DropdownMenuItem(
                                      value: e.key, child: Text(e.value)))
                                  .toList(),
                              onChanged: (value) =>
                                  setState(() => _mappedFuelKey = value),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed:
                            _isLoading ? null : _discardAutoFillAndGoManual,
                        icon: const Icon(Icons.edit_note, size: 18),
                        label: const Text(
                            'Não é esse veículo? Corrigir manualmente'),
                        style: TextButton.styleFrom(
                            foregroundColor: secondaryColor),
                      ),
                    ),
                    const SizedBox(height: 15),
                    _buildSelectionRow(
                      label: 'Categoria*',
                      icon: Icons.category_outlined,
                      value: _selectedCategory,
                      onPressed: _isLoading ? null : _selectCategory,
                      placeholder: 'Confirme a categoria',
                    ),
                  ] else ...[
                    _buildSelectionRow(
                      label: 'Categoria*',
                      icon: Icons.category_outlined,
                      value: _selectedCategory,
                      onPressed: _isLoading ? null : _selectCategory,
                      placeholder: 'Selecione a categoria',
                    ).animate().fadeIn(delay: 100.ms),
                    const SizedBox(height: 15),
                    if (_usesFipe) ...[
                      _buildSelectionRow(
                        label: 'Marca (FIPE)*',
                        icon: Icons.factory_outlined,
                        value: _selectedFipeBrand?.nome,
                        onPressed: _isLoading || _selectedCategory == null
                            ? null
                            : _selectFipeBrand,
                        placeholder: 'Selecione a marca',
                        isLoadingIndicator: _isFetchingFipeBrands,
                      ).animate().fadeIn(delay: 150.ms),
                      const SizedBox(height: 15),
                      _buildSelectionRow(
                        label: 'Modelo/Ano (FIPE)*',
                        icon: Icons.directions_car_filled_outlined,
                        value: _selectedFipeVehicle?.nome,
                        onPressed: _isLoading || _selectedFipeBrand == null
                            ? null
                            : _selectFipeVehicle,
                        placeholder: _selectedFipeBrand == null
                            ? 'Selecione a marca primeiro'
                            : 'Selecione o modelo',
                        isLoadingIndicator: _isFetchingFipeVehicles,
                      ).animate().fadeIn(delay: 200.ms),
                      const SizedBox(height: 15),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: inputFillColor,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: inputBorderColor),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.local_gas_station_outlined,
                                color: iconColor.withValues(alpha: 0.8),
                                size: 20),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _isFetchingFipeDetail
                                  ? const SpinKitFadingCircle(
                                      color: secondaryColor, size: 18)
                                  : (_mappedFuelKey != null
                                      ? Text(
                                          'Combustível confirmado: ${_fuelTypes[_mappedFuelKey] ?? _mappedFuelKey}',
                                          style: const TextStyle(
                                              color: textColor, fontSize: 14),
                                        )
                                      : (_selectedFipeVehicle != null
                                          ? DropdownButtonFormField<String>(
                                              isDense: true,
                                              isExpanded: true,
                                              hint: const Text(
                                                  'FIPE não retornou combustível — selecione manualmente',
                                                  style: TextStyle(
                                                      color:
                                                          Colors.orangeAccent,
                                                      fontSize: 12.5)),
                                              dropdownColor: Colors.grey[850],
                                              style: const TextStyle(
                                                  color: textColor,
                                                  fontSize: 14),
                                              decoration: const InputDecoration(
                                                  border: InputBorder.none,
                                                  isDense: true,
                                                  contentPadding:
                                                      EdgeInsets.zero),
                                              items: _fuelTypes.entries
                                                  .map((e) => DropdownMenuItem(
                                                      value: e.key,
                                                      child: Text(e.value)))
                                                  .toList(),
                                              onChanged: (value) => setState(
                                                  () => _mappedFuelKey = value),
                                            )
                                          : Text(
                                              'Combustível: selecione o modelo acima',
                                              style: TextStyle(
                                                  color: labelColor.withValues(
                                                      alpha: 0.7),
                                                  fontSize: 14),
                                            ))),
                            ),
                          ],
                        ),
                      ).animate().fadeIn(delay: 250.ms),
                    ] else ...[
                      _buildSelectionRow(
                        label: 'Combustível*',
                        icon: Icons.local_gas_station_outlined,
                        value: _selectedFuel != null
                            ? _fuelTypes[_selectedFuel]
                            : null,
                        onPressed: _isLoading || _selectedCategory == null
                            ? null
                            : _selectFuel,
                        placeholder: _selectedCategory == null
                            ? 'Selecione a categoria primeiro'
                            : 'Selecione o combustível',
                      ).animate().fadeIn(delay: 150.ms),
                      const SizedBox(height: 15),
                      _buildSelectionRow(
                        label: 'Marca*',
                        icon: Icons.factory_outlined,
                        value: _selectedMake,
                        onPressed: _isLoading || _selectedFuel == null
                            ? null
                            : _selectMake,
                        placeholder: _selectedFuel == null
                            ? 'Selecione o combustível primeiro'
                            : 'Selecione a marca',
                        isLoadingIndicator: _isFetchingMakes,
                      ).animate().fadeIn(delay: 200.ms),
                      const SizedBox(height: 15),
                      _buildSelectionRow(
                        label: 'Modelo*',
                        icon: Icons.directions_car_filled_outlined,
                        value: _selectedModelData != null
                            ? "${_selectedModelData?['model']} (${_selectedModelData?['year']})"
                            : (_customModel != null
                                ? '$_customMake $_customModel (informado)'
                                : null),
                        onPressed: _isLoading || _selectedMake == null
                            ? null
                            : _selectModel,
                        placeholder: _selectedMake == null
                            ? 'Selecione a marca primeiro'
                            : 'Selecione o modelo',
                        isLoadingIndicator: _isFetchingModels,
                      ).animate().fadeIn(delay: 250.ms),
                      if (_selectedFuel != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: TextButton.icon(
                              onPressed: _isLoading ? null : _typeCustomModel,
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              label: Text(
                                  _makes.isEmpty && !_isFetchingMakes
                                      ? 'Sem modelos para esse combustível — informar marca e modelo'
                                      : 'Não achei minha marca/modelo — informar'),
                              style: TextButton.styleFrom(
                                  foregroundColor: secondaryColor),
                            ),
                          ),
                        ),
                    ],
                    if (_selectedCategory == 'Carro' ||
                        _selectedCategory == 'Moto' ||
                        _selectedCategory == 'Caminhao')
                      Padding(
                        padding: const EdgeInsets.only(top: 15, bottom: 15),
                        child: Center(
                          child: TextButton.icon(
                            onPressed: _isLoading
                                ? null
                                : () {
                                    setState(() {
                                      _fipeManualOverride =
                                          !_fipeManualOverride;
                                      _selectedFipeBrand = null;
                                      _fipeVehicles = [];
                                      _selectedFipeVehicle = null;
                                      _mappedFuelKey = null;
                                      _selectedFuel = null;
      _customMake = null;
      _customModel = null;
                                      _selectedMake = null;
                                      _selectedModelId = null;
                                      _selectedModelData = null;
                                      _makes = [];
                                      _models = [];
                                      _yearController.clear();
                                    });
                                    if (!_fipeManualOverride) {
                                      _fetchFipeBrands();
                                    }
                                  },
                            icon: Icon(
                                _fipeManualOverride
                                    ? Icons.search
                                    : Icons.edit_note,
                                size: 18),
                            label: Text(_fipeManualOverride
                                ? 'Voltar a buscar na FIPE'
                                : 'Não encontrei meu veículo — cadastrar manualmente'),
                            style: TextButton.styleFrom(
                                foregroundColor: secondaryColor),
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 15),
                  TextFormField(
                    controller: _yearController,
                    enabled: !_isLoading,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => FocusScope.of(context).unfocus(),
                    style: const TextStyle(color: textColor),
                    decoration: _inputDecoration(
                        labelText: 'Ano de Fabricação*',
                        prefixIcon: Icons.calendar_today_outlined),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Ano é obrigatório';
                      }
                      final year = int.tryParse(v.trim());
                      if (year == null || year < 1980 || year > 2027) {
                        return 'Ano inválido';
                      }
                      return null;
                    },
                  ).animate().fadeIn(delay: 550.ms),
                  const SizedBox(height: 40),
                  _isLoading
                      ? const Center(
                          child: SpinKitWave(color: primaryColor, size: 30.0))
                      : ElevatedButton.icon(
                              onPressed: _canSubmit ? _submitForm : null,
                              icon: const Icon(Icons.save_alt_rounded),
                              label: const Text('Salvar Veículo'),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: _canSubmit
                                      ? primaryColor
                                      : Colors.grey[800],
                                  foregroundColor: _canSubmit
                                      ? Colors.black87
                                      : Colors.grey[500],
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 15),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                  textStyle: GoogleFonts.poppins(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold)))
                          .animate()
                          .fadeIn(delay: 600.ms)
                          .scale(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
