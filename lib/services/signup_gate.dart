// lib/services/signup_gate.dart
//
// Marca que um cadastro novo está em andamento. Enquanto estiver ligado, o
// AuthGate não abre a casca do app: a conta já existe, mas a pessoa ainda está
// escolhendo o que quer fazer. Sem isso a casca abria por baixo do cadastro,
// lia a lista de áreas vazia e pedia a escolha uma segunda vez.

import 'package:flutter/foundation.dart';

final ValueNotifier<bool> signupInProgress = ValueNotifier<bool>(false);
