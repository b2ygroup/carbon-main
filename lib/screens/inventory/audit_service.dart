// lib/screens/inventory/audit_service.dart
//
// Chamadas às Cloud Functions do inventário com trilha de auditoria e envio
// de documentos. O app nunca grava inventário direto no Firestore: tudo passa
// pelo servidor, que registra cada ação na trilha.

import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:carbon/screens/inventory/company_context.dart';
import 'package:firebase_storage/firebase_storage.dart';

class AuditService {
  AuditService._();

  static final FirebaseFunctions _fn =
      FirebaseFunctions.instanceFor(region: 'southamerica-east1');

  static const List<String> allowedExtensions = [
    'pdf',
    'png',
    'jpg',
    'jpeg',
    'csv',
    'xml',
    'xlsx',
  ];
  static const int maxBytes = 20 * 1024 * 1024;

  static String contentTypeFor(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.csv')) return 'text/csv';
    if (lower.endsWith('.xml')) return 'application/xml';
    if (lower.endsWith('.xlsx')) {
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    }
    return 'image/jpeg';
  }

  static Future<Map<String, dynamic>> call(
      String name, Map<String, dynamic> data) async {
    // Toda ação do inventário vai em nome da empresa ativa (a própria conta ou
    // a de uma equipe da qual a pessoa faz parte). O servidor confere o perfil.
    final body = <String, dynamic>{
      ...data,
      'companyId': CompanyContext.current.companyId,
    };
    final res = await _fn.httpsCallable(name).call(body);
    final raw = res.data;
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    return <String, dynamic>{};
  }

  /// Texto amigável para erros das funções.
  static String errorText(Object e) {
    if (e is FirebaseFunctionsException) {
      return e.message ?? 'Erro no servidor (${e.code}).';
    }
    return e.toString();
  }

  /// Envia o arquivo ao Storage e pede ao servidor para registrá-lo (hash SHA-256).
  static Future<Map<String, dynamic>> uploadAndRegister({
    String uid = '',
    required String fileName,
    required List<int> bytes,
    required int year,
    required String docType,
    String declarationId = '',
    String description = '',
  }) async {
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    // A pasta é a da EMPRESA ativa; o parâmetro uid só existe por compatibilidade.
    final companyId = CompanyContext.current.companyId;
    final path =
        'audit_docs/$companyId/${DateTime.now().millisecondsSinceEpoch}_$safeName';
    final ref = FirebaseStorage.instance.ref(path);
    await ref.putData(Uint8List.fromList(bytes),
        SettableMetadata(contentType: contentTypeFor(fileName)));
    return call('registerAuditDocument', {
      'storagePath': path,
      'fileName': fileName,
      'year': year,
      'docType': docType,
      'declarationId': declarationId,
      'description': description,
    });
  }
}
