// lib/screens/signup/vehicle_registration_signup_screen.dart
import 'package:carbon/services/fipe_service.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';

enum RegistrationStep { categorySelection, detailsForm }

class VehicleRegistrationScreenForSignup extends StatefulWidget {
  final User user;

  const VehicleRegistrationScreenForSignup({super.key, required this.user});

  @override
  State<VehicleRegistrationScreenForSignup> createState() =>
      _VehicleRegistrationScreenForSignupState();
}

class _VehicleRegistrationScreenForSignupState
    extends State<VehicleRegistrationScreenForSignup> {
  RegistrationStep _currentStep = RegistrationStep.categorySelection;
  String? _selectedCategory; // Ex: 'car'
  bool _isLoading = false;
  final _formKey = GlobalKey<FormState>();
  final _plateController = TextEditingController();
  final _nicknameController = TextEditingController();
  final _fipeService = FipeService();

  // --- Caminho FIPE (Carro/Moto/Caminhao) ---
  bool _fipeManualOverride = false;
  List<FipeBrand> _fipeBrands = [];
  FipeBrand? _selectedFipeBrand;
  List<FipeVehicleOption> _fipeVehicles = [];
  FipeVehicleOption? _selectedFipeVehicle;
  FipeVehicleDetail? _fipeDetail;
  bool _isLoadingFipeDetail = false;

  // --- Caminho manual (Onibus, ou fallback se a FIPE não achar o veículo) ---
  String? _selectedMake;
  String? _selectedModelId;
  Map<String, dynamic>? _selectedModelData;
  List<String> _makes = [];
  List<Map<String, dynamic>> _models = [];

  static const Color primaryColor = Color(0xFF00BFFF);
  static const Color secondaryColor = Color(0xFF00FFFF);
  static final Color errorColor = Colors.redAccent[100]!;
  static final Color inputFillColor = Colors.white.withAlpha(13);
  static final Color labelColor = Colors.grey[400]!;
  static const Color textColor = Colors.white;

  bool get _categorySupportsFipe =>
      _selectedCategory != null && _selectedCategory != 'bus';
  bool get _usesFipe => _categorySupportsFipe && !_fipeManualOverride;

  @override
  void dispose() {
    _plateController.dispose();
    _nicknameController.dispose();
    super.dispose();
  }

  // Função auxiliar para mapear a categoria da UI para o valor do DB
  String _mapCategoryForQuery(String uiCategory) {
    switch (uiCategory.toLowerCase()) {
      case 'car':
        return 'Carro';
      case 'motorcycle':
        return 'Moto';
      case 'bus':
        return 'Onibus';
      case 'truck':
        return 'Caminhao';
      default:
        return uiCategory;
    }
  }

  String _tipoVeiculoForFipe(String uiCategory) {
    switch (uiCategory) {
      case 'car':
        return 'carros';
      case 'motorcycle':
        return 'motos';
      case 'truck':
        return 'caminhoes';
      default:
        return 'carros';
    }
  }

  /// A FIPE já traz o combustível — é ele que decide o fator de emissão,
  /// então nunca deixamos o usuário escolher manualmente aqui (evita
  /// declarar elétrico pra ganhar mais crédito num carro que não é).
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
    return 'flex'; // fallback razoável — maioria da frota no Brasil é flex.
  }

  Future<void> _fetchFipeBrands() async {
    setState(() {
      _isLoading = true;
      _fipeBrands = [];
      _selectedFipeBrand = null;
      _fipeVehicles = [];
      _selectedFipeVehicle = null;
      _fipeDetail = null;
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
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchFipeVehicles(FipeBrand brand) async {
    setState(() {
      _isLoading = true;
      _fipeVehicles = [];
      _selectedFipeVehicle = null;
      _fipeDetail = null;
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
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchFipeDetail(FipeVehicleOption vehicle) async {
    setState(() {
      _isLoadingFipeDetail = true;
      _fipeDetail = null;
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
                'Não conseguimos confirmar o combustível desse veículo na FIPE. Tente outro, ou cadastre manualmente.'),
            backgroundColor: Colors.orangeAccent));
      }
    }
  }

  Future<void> _fetchMakes(String category) async {
    setState(() {
      _isLoading = true;
      _makes = [];
      _selectedMake = null;
      _models = [];
      _selectedModelId = null;
    });

    final dbCategory = _mapCategoryForQuery(category);

    try {
      final db = FirebaseFirestore.instance;
      var makes = <String>[];

      // lista pronta de marcas da categoria (1 leitura)
      try {
        final meta =
            await db.collection('vehicle_catalog_makes').doc('${dbCategory}__all').get();
        final list = meta.data()?['makes'];
        if (list is List) makes = list.map((e) => e.toString()).toList();
      } catch (_) {}

      // plano B: consulta pela categoria do modelo
      if (makes.isEmpty) {
        final snapshot = await db
            .collection('vehicle_models')
            .where('category', isEqualTo: dbCategory)
            .get();
        makes = snapshot.docs
            .map((doc) => (doc.data()['make'] ?? '').toString())
            .where((m) => m.isNotEmpty)
            .toSet()
            .toList();
      }
      makes.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

      if (mounted) {
        setState(() {
          _makes = makes;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao buscar marcas: $e'),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchModels(String make) async {
    setState(() {
      _isLoading = true;
      _models = [];
      _selectedModelId = null;
    });

    final dbCategory = _mapCategoryForQuery(_selectedCategory!);

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('vehicle_models')
          .where('category', isEqualTo: dbCategory)
          .where('make', isEqualTo: make)
          .get();

      const fuelNames = {
        'gasoline': 'Gasolina',
        'alcohol': 'Etanol',
        'flex': 'Flex',
        'diesel': 'Diesel',
        'electric': 'Elétrico',
        'hybrid': 'Híbrido',
        'gnv': 'GNV',
        'kerosene': 'Querosene',
      };
      final models = snapshot.docs.map((doc) {
        final data = doc.data();
        final fuel = fuelNames[data['fuel']] ?? '';
        return {
          'id': doc.id,
          'name':
              '${data['model']} (${data['year']})${fuel.isEmpty ? '' : ' · $fuel'}',
          'model': (data['model'] ?? '').toString(),
          'year': data['year'],
        };
      }).toList()
        ..sort((a, b) {
          final byModel = (a['model'] as String)
              .toLowerCase()
              .compareTo((b['model'] as String).toLowerCase());
          if (byModel != 0) return byModel;
          return ((b['year'] as num?) ?? 0).compareTo((a['year'] as num?) ?? 0);
        });

      if (mounted) {
        setState(() {
          _models = models;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao buscar modelos: $e'),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _toggleManualOverride() {
    setState(() {
      _fipeManualOverride = !_fipeManualOverride;
      _selectedFipeBrand = null;
      _fipeVehicles = [];
      _selectedFipeVehicle = null;
      _fipeDetail = null;
      _selectedMake = null;
      _models = [];
      _selectedModelId = null;
      _selectedModelData = null;
      _makes = [];
    });
    if (_fipeManualOverride) {
      _fetchMakes(_selectedCategory!);
    } else {
      _fetchFipeBrands();
    }
  }

  void _submitForm() async {
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Selecione todos os campos obrigatórios.'),
          backgroundColor: Colors.orangeAccent));
      return;
    }

    if (_usesFipe) {
      if (_selectedFipeVehicle == null || _fipeDetail == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Selecione um veículo e aguarde a confirmação do combustível.'),
            backgroundColor: Colors.orangeAccent));
        return;
      }
    } else {
      if (_selectedModelId == null || _selectedModelData == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Selecione todos os campos obrigatórios.'),
            backgroundColor: Colors.orangeAccent));
        return;
      }
    }

    setState(() => _isLoading = true);

    try {
      String modelId;
      int year;

      if (_usesFipe) {
        final fuelKey = _mapFipeFuelToFuelKey(_fipeDetail!.combustivel);
        final callable =
            FirebaseFunctions.instanceFor(region: 'southamerica-east1')
                .httpsCallable('ensureFipeVehicleModel');
        final response = await callable.call<Map<Object?, Object?>>({
          'make': _fipeDetail!.marca ?? _selectedFipeBrand!.nome,
          'model': _fipeDetail!.modelo ?? _selectedFipeVehicle!.nome,
          'year': _fipeDetail!.anoModelo ?? DateTime.now().year,
          'category': _mapCategoryForQuery(_selectedCategory!),
          'fuelKey': fuelKey,
        });
        modelId = response.data['modelId'] as String;
        year = _fipeDetail!.anoModelo ?? DateTime.now().year;
      } else {
        modelId = _selectedModelId!;
        year = _selectedModelData!['year'] as int;
      }

      // O servidor confere placa repetida, copia marca/modelo/tipo do catálogo e
      // vincula o veículo à empresa quando o usuário é motorista de uma.
      final nickname = _nicknameController.text.trim();
      await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('registerVehicle')
          .call<dynamic>({
        'modelId': modelId,
        'licensePlate': _plateController.text.trim().toUpperCase(),
        'year': year,
        'category': _mapCategoryForQuery(_selectedCategory!),
        if (nickname.isNotEmpty) 'nickname': nickname,
        if (_usesFipe)
          'fuel': _mapFipeFuelToFuelKey(_fipeDetail?.combustivel),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Veículo registrado com sucesso! Bem-vindo(a)!'),
            backgroundColor: Colors.green));

        // Volta ao AuthGate, que abre a casca de segmentos.
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (error) {
      if (mounted) {
        String message = error.toString();
        if (error is FirebaseFunctionsException) {
          message = error.code == 'already-exists'
              ? 'Essa placa já está cadastrada no sistema.'
              : (error.message ?? message);
        }
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao salvar veículo: $message'),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Cadastre Seu Veículo',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.grey[900],
        automaticallyImplyLeading: false,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: AnimatedSwitcher(
            duration: 300.ms,
            transitionBuilder: (child, animation) {
              return FadeTransition(
                opacity: animation,
                child: child,
              );
            },
            child: _currentStep == RegistrationStep.categorySelection
                ? _buildCategorySelection()
                : _buildDetailsForm(),
          ),
        ),
      ),
    );
  }

  Widget _buildCategorySelection() {
    return Padding(
      key: const ValueKey('step0'),
      padding: const EdgeInsets.all(20.0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Selecione a categoria do seu veículo',
              textAlign: TextAlign.center,
              style: GoogleFonts.orbitron(fontSize: 22, color: textColor)),
          const SizedBox(height: 30),
          _CategoryCard(
              label: 'Carro ou SUV',
              icon: Icons.directions_car_filled,
              onTap: () => _onCategorySelected('car')),
          _CategoryCard(
              label: 'Motocicleta',
              icon: Icons.two_wheeler,
              onTap: () => _onCategorySelected('motorcycle')),
          _CategoryCard(
              label: 'Ônibus',
              icon: Icons.directions_bus,
              onTap: () => _onCategorySelected('bus')),
          _CategoryCard(
              label: 'Caminhão',
              icon: Icons.local_shipping,
              onTap: () => _onCategorySelected('truck')),
        ].animate(interval: 100.ms).fadeIn().slideY(begin: 0.5),
      ),
    );
  }

  void _onCategorySelected(String category) {
    setState(() {
      _selectedCategory = category;
      _fipeManualOverride = false;
      _currentStep = RegistrationStep.detailsForm;
    });
    if (category == 'bus') {
      _fetchMakes(category);
    } else {
      _fetchFipeBrands();
    }
  }

  Widget _buildDetailsForm() {
    return SingleChildScrollView(
      key: const ValueKey('step1'),
      padding: const EdgeInsets.all(20.0),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(
                    () => _currentStep = RegistrationStep.categorySelection),
                icon: const Icon(Icons.arrow_back_ios, size: 16),
                label: const Text('Mudar Categoria'),
                style: TextButton.styleFrom(foregroundColor: primaryColor),
              ),
            ),
            const SizedBox(height: 15),
            if (_usesFipe) _buildFipeFields() else _buildManualFields(),
            if (_categorySupportsFipe)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 15),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _isLoading ? null : _toggleManualOverride,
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
              enabled: !_isLoading,
              decoration: _inputDecoration(
                  prefixIcon: Icons.badge_outlined, hintText: 'Placa *'),
              textCapitalization: TextCapitalization.characters,
              maxLength: 7,
              validator: (v) => (v == null || v.trim().length < 7)
                  ? 'Placa inválida (7 caracteres)'
                  : null,
            ),
            const SizedBox(height: 15),
            TextFormField(
              controller: _nicknameController,
              enabled: !_isLoading,
              decoration: _inputDecoration(
                  prefixIcon: Icons.label_important_outline,
                  hintText: 'Apelido do Veículo (Opcional)'),
            ),
            const SizedBox(height: 40),
            _isLoading
                ? const Center(
                    child: SpinKitWave(color: primaryColor, size: 30.0))
                : ElevatedButton.icon(
                    onPressed: _submitForm,
                    icon: const Icon(Icons.app_registration),
                    label: const Text('Concluir Cadastro'),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        textStyle: GoogleFonts.poppins(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _buildFipeFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<FipeBrand>(
          initialValue: _selectedFipeBrand,
          hint: _isLoading
              ? const Text('Carregando marcas da FIPE...')
              : const Text('Selecione a Marca *'),
          isExpanded: true,
          items: _fipeBrands
              .map((b) => DropdownMenuItem(value: b, child: Text(b.nome)))
              .toList(),
          onChanged: _isLoading
              ? null
              : (value) {
                  if (value != null) {
                    setState(() => _selectedFipeBrand = value);
                    _fetchFipeVehicles(value);
                  }
                },
          decoration: _inputDecoration(prefixIcon: Icons.factory),
          dropdownColor: Colors.grey[850],
          style: const TextStyle(color: textColor, fontSize: 16),
          validator: (v) => v == null ? 'Selecione uma marca' : null,
        ),
        const SizedBox(height: 15),
        DropdownButtonFormField<FipeVehicleOption>(
          initialValue: _selectedFipeVehicle,
          hint: Text(_selectedFipeBrand == null
              ? 'Selecione a marca primeiro'
              : 'Selecione o Veículo *'),
          isExpanded: true,
          items: _fipeVehicles
              .map((v) => DropdownMenuItem(
                  value: v,
                  child: Text(v.nome, overflow: TextOverflow.ellipsis)))
              .toList(),
          onChanged: _isLoading
              ? null
              : (value) {
                  if (value != null) {
                    setState(() => _selectedFipeVehicle = value);
                    _fetchFipeDetail(value);
                  }
                },
          decoration: _inputDecoration(prefixIcon: Icons.rv_hookup),
          dropdownColor: Colors.grey[850],
          style: const TextStyle(color: textColor, fontSize: 16),
          validator: (v) => v == null ? 'Selecione um veículo' : null,
        ),
        if (_isLoadingFipeDetail)
          const Padding(
            padding: EdgeInsets.only(top: 15),
            child: Center(
                child: SpinKitFadingCircle(color: primaryColor, size: 24)),
          ),
        if (_fipeDetail != null && !_isLoadingFipeDetail)
          Container(
            margin: const EdgeInsets.only(top: 15),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: primaryColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: primaryColor.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.local_gas_station,
                    color: primaryColor, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Combustível confirmado pela FIPE: ${_fipeDetail!.combustivel ?? "não informado"}',
                    style: const TextStyle(color: textColor, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildManualFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _selectedMake,
          hint: _isLoading
              ? const Text('Carregando marcas...')
              : const Text('Selecione a Marca *'),
          isExpanded: true,
          items: _makes
              .map((make) => DropdownMenuItem(value: make, child: Text(make)))
              .toList(),
          onChanged: _isLoading
              ? null
              : (value) {
                  if (value != null) {
                    setState(() {
                      _selectedMake = value;
                      _selectedModelId = null;
                      _selectedModelData = null;
                      _models = [];
                    });
                    _fetchModels(value);
                  }
                },
          decoration: _inputDecoration(prefixIcon: Icons.factory),
          dropdownColor: Colors.grey[850],
          style: const TextStyle(color: textColor, fontSize: 16),
          validator: (v) => v == null ? 'Selecione uma marca' : null,
        ),
        const SizedBox(height: 15),
        DropdownButtonFormField<String>(
          initialValue: _selectedModelId,
          hint: Text(_selectedMake == null
              ? 'Selecione a marca primeiro'
              : 'Selecione o Modelo *'),
          isExpanded: true,
          items: _models.map<DropdownMenuItem<String>>((model) {
            return DropdownMenuItem<String>(
              value: model['id'],
              child: Text(model['name'], overflow: TextOverflow.ellipsis),
            );
          }).toList(),
          onChanged: _isLoading
              ? null
              : (value) {
                  final selectedModel =
                      _models.firstWhere((m) => m['id'] == value);
                  setState(() {
                    _selectedModelId = value;
                    _selectedModelData = selectedModel;
                  });
                },
          decoration: _inputDecoration(prefixIcon: Icons.rv_hookup),
          dropdownColor: Colors.grey[850],
          style: const TextStyle(color: textColor, fontSize: 16),
          validator: (v) => v == null ? 'Selecione um modelo' : null,
        ),
      ],
    );
  }

  InputDecoration _inputDecoration(
      {required IconData prefixIcon, String? hintText}) {
    return InputDecoration(
        hintText: hintText,
        hintStyle: GoogleFonts.poppins(
            textStyle: TextStyle(color: labelColor, fontSize: 16)),
        prefixIcon: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12.0),
            child:
                Icon(prefixIcon, color: primaryColor.withAlpha(204), size: 20)),
        filled: true,
        fillColor: inputFillColor,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12.0),
            borderSide: BorderSide.none),
        errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12.0),
            borderSide: BorderSide(color: errorColor)),
        focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12.0),
            borderSide: BorderSide(color: errorColor, width: 1.5)),
        counterText: "",
        errorStyle: TextStyle(color: errorColor, fontSize: 12));
  }
}

class _CategoryCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _CategoryCard(
      {required this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.grey[850]!.withAlpha(128),
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Row(
            children: [
              Icon(icon,
                  size: 30,
                  color: _VehicleRegistrationScreenForSignupState.primaryColor),
              const SizedBox(width: 20),
              Text(label,
                  style: GoogleFonts.rajdhani(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              const Spacer(),
              const Icon(Icons.arrow_forward_ios,
                  color: Colors.white70, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}
