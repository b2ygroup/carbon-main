// lib/services/forest_area_service.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

class ForestAreaService {
  final FirebaseFunctions _functions =
      FirebaseFunctions.instanceFor(region: 'southamerica-east1');
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Future<Map<String, dynamic>> createForestArea({
    required String name,
    required String biome,
    required List<Map<String, double>> points,
    String? carNumber,
  }) async {
    final callable = _functions.httpsCallable('createForestArea');
    final result = await callable.call<Map<String, dynamic>>({
      'name': name,
      'biome': biome,
      'points': points,
      if (carNumber != null && carNumber.trim().isNotEmpty)
        'carNumber': carNumber.trim(),
    });
    return result.data;
  }

  /// Sobe a escritura/documento de posse como VERIFICAÇÃO HUMANA — não
  /// confirma a área automaticamente, só anexa o arquivo e marca como
  /// pendente de revisão. `createResult` é o mapa devolvido por
  /// `createForestArea`; tenta achar o ID da área criada em `id` ou
  /// `areaId`. Se nenhum existir, lança erro explicando o problema em vez
  /// de salvar em lugar nenhum silenciosamente.
  Future<void> uploadAreaDocument({
    required Map<String, dynamic> createResult,
    required XFile documentFile,
  }) async {
    final areaId = createResult['id'] ?? createResult['areaId'];
    if (areaId == null) {
      throw Exception(
          'createForestArea não retornou um ID de área (nem "id" nem "areaId"). '
          'Confirme o nome real do campo na Cloud Function antes de tentar de novo.');
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    final fileName =
        '$uid/${DateTime.now().millisecondsSinceEpoch}_escritura.jpg';
    final ref = FirebaseStorage.instance
        .ref()
        .child('forest_area_documents')
        .child(fileName);
    final bytes = await documentFile.readAsBytes();
    final task = await ref.putData(bytes);
    final documentUrl = await task.ref.getDownloadURL();

    await _db.collection('forest_areas').doc(areaId.toString()).update({
      'documentUrl': documentUrl,
      'documentStatus': 'pending_review', // revisado manualmente no Admin
      'documentUploadedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Sobe uma foto periódica de atualização da área (não a foto inicial de
  /// cadastro) — registra a data, pra alimentar o lembrete de 6 em 6 meses.
  Future<void> uploadUpdatePhoto({
    required String areaId,
    required XFile photoFile,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final fileName =
        '$uid/${DateTime.now().millisecondsSinceEpoch}_atualizacao.jpg';
    final ref = FirebaseStorage.instance
        .ref()
        .child('forest_area_update_photos')
        .child(fileName);
    final bytes = await photoFile.readAsBytes();
    final task = await ref.putData(bytes);
    final photoUrl = await task.ref.getDownloadURL();

    final areaRef = _db.collection('forest_areas').doc(areaId);
    await areaRef.update({
      'lastUpdatePhotoUrl': photoUrl,
      'lastUpdatePhotoAt': FieldValue.serverTimestamp(),
    });
    await areaRef.collection('update_photos').add({
      'photoUrl': photoUrl,
      'uploadedAt': FieldValue.serverTimestamp(),
      'uploadedBy': uid,
    });
  }

  /// true se a última foto de atualização tem mais de 6 meses (ou nunca
  /// existiu) — usado pra mostrar o lembrete na tela de detalhe da área.
  bool needsUpdatePhoto(Timestamp? lastUpdatePhotoAt) {
    if (lastUpdatePhotoAt == null) return true;
    final sixMonthsAgo = DateTime.now().subtract(const Duration(days: 182));
    return lastUpdatePhotoAt.toDate().isBefore(sixMonthsAgo);
  }

  Future<Map<String, dynamic>> checkSatellite(String areaId) async {
    final callable = _functions.httpsCallable('checkForestAreaSatellite');
    final result =
        await callable.call<Map<String, dynamic>>({'areaId': areaId});
    return result.data;
  }

  Stream<QuerySnapshot> streamMyAreas() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return _db
        .collection('forest_areas')
        .where('userId', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .snapshots();
  }

  Stream<QuerySnapshot> streamCompanyAreas(String companyId) {
    return _db
        .collection('forest_areas')
        .where('companyId', isEqualTo: companyId)
        .orderBy('createdAt', descending: true)
        .snapshots();
  }
}
