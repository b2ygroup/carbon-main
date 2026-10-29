// lib/screens/company/company_leaderboard_screen.dart
//
// Ranking dos motoristas da empresa por CO2 salvo — soma as viagens de
// cada motorista vinculado à empresa e ordena. Não usa agregação do
// servidor (Firestore não faz "group by" nativo); soma no cliente a
// partir das viagens já escopadas por companyId, então cresce bem até
// frotas de porte médio — se a frota ficar muito grande no futuro, isso
// pode precisar virar um agregado pré-calculado.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';

class CompanyLeaderboardScreen extends StatefulWidget {
  final String companyId;
  final String companyName;

  const CompanyLeaderboardScreen({
    super.key,
    required this.companyId,
    required this.companyName,
  });

  @override
  State<CompanyLeaderboardScreen> createState() =>
      _CompanyLeaderboardScreenState();
}

class _DriverRanking {
  final String userId;
  String name = 'Motorista';
  double totalCo2SavedKg = 0.0;
  double totalKm = 0.0;

  _DriverRanking({required this.userId});
}

class _CompanyLeaderboardScreenState extends State<CompanyLeaderboardScreen> {
  // O Firestore só aceita 30 valores por "whereIn": busca os motoristas em lotes.
  Future<List<QueryDocumentSnapshot>> _loadUsers(List<String> ids) async {
    final out = <QueryDocumentSnapshot>[];
    for (var i = 0; i < ids.length; i += 30) {
      final chunk = ids.sublist(i, i + 30 > ids.length ? ids.length : i + 30);
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .where(FieldPath.documentId, whereIn: chunk)
          .get();
      out.addAll(snap.docs);
    }
    return out;
  }

  static const Color primaryColor = Color(0xFF00BFFF);
  static const Color goldColor = Color(0xFFFFD700);
  static const Color silverColor = Color(0xFFC0C0C0);
  static const Color bronzeColor = Color(0xFFCD7F32);

  final String? _currentUserId = FirebaseAuth.instance.currentUser?.uid;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Ranking — ${widget.companyName}',
            style: GoogleFonts.orbitron(fontSize: 16)),
        backgroundColor: const Color(0xFF1A1A1A),
        elevation: 0,
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('trips')
            .where('companyId', isEqualTo: widget.companyId)
            .snapshots(),
        builder: (context, tripSnapshot) {
          if (tripSnapshot.connectionState == ConnectionState.waiting) {
            return const Center(
                child: CircularProgressIndicator(color: primaryColor));
          }
          if (tripSnapshot.hasError) {
            return Center(
                child: Text('Erro ao carregar viagens: ${tripSnapshot.error}',
                    style: const TextStyle(color: Colors.redAccent)));
          }

          final tripsByDriver = <String, _DriverRanking>{};
          for (final doc in tripSnapshot.data?.docs ?? []) {
            final data = doc.data() as Map<String, dynamic>;
            // Só viagem aprovada pelo gestor entra no ranking (sem o campo = antiga, vale).
            final approval = (data['approvalStatus'] as String?) ?? 'approved';
            if (approval != 'approved') continue;
            final driverId = data['userId'] as String?;
            if (driverId == null) continue;
            final ranking = tripsByDriver.putIfAbsent(
                driverId, () => _DriverRanking(userId: driverId));
            ranking.totalCo2SavedKg +=
                (data['co2SavedKg'] as num?)?.toDouble() ?? 0.0;
            ranking.totalKm += (data['distanceKm'] as num?)?.toDouble() ?? 0.0;
          }

          if (tripsByDriver.isEmpty) {
            return const Center(
                child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Nenhuma viagem registrada pela frota ainda.\nO ranking aparece assim que os motoristas começarem a rodar.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white54),
              ),
            ));
          }

          return FutureBuilder<List<QueryDocumentSnapshot>>(
            future: _loadUsers(tripsByDriver.keys.toList()),
            builder: (context, usersSnapshot) {
              if (usersSnapshot.connectionState == ConnectionState.waiting) {
                return const Center(
                    child: CircularProgressIndicator(color: primaryColor));
              }

              for (final doc in usersSnapshot.data ?? <QueryDocumentSnapshot>[]) {
                final ranking = tripsByDriver[doc.id];
                if (ranking != null) {
                  ranking.name =
                      (doc.data() as Map<String, dynamic>)['fullName'] ??
                          'Motorista';
                }
              }

              final sorted = tripsByDriver.values.toList()
                ..sort(
                    (a, b) => b.totalCo2SavedKg.compareTo(a.totalCo2SavedKg));

              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: sorted.length,
                itemBuilder: (context, index) {
                  final driver = sorted[index];
                  final position = index + 1;
                  final isCurrentUser = driver.userId == _currentUserId;

                  Color? medalColor;
                  if (position == 1) medalColor = goldColor;
                  if (position == 2) medalColor = silverColor;
                  if (position == 3) medalColor = bronzeColor;

                  return Card(
                    color: isCurrentUser
                        ? primaryColor.withValues(alpha: 0.12)
                        : Colors.grey[850],
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: isCurrentUser
                          ? const BorderSide(color: primaryColor, width: 1.5)
                          : BorderSide.none,
                    ),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: medalColor ?? Colors.grey[700],
                        child: medalColor != null
                            ? const Icon(Icons.emoji_events,
                                color: Colors.black87, size: 18)
                            : Text('$position',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold)),
                      ),
                      title: Text(
                        driver.name + (isCurrentUser ? ' (Você)' : ''),
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: isCurrentUser
                                ? FontWeight.bold
                                : FontWeight.w500),
                      ),
                      subtitle: Text(
                          '${driver.totalKm.toStringAsFixed(0)} km rodados',
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12)),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                              '${driver.totalCo2SavedKg.toStringAsFixed(1)} kg',
                              style: GoogleFonts.orbitron(
                                  color: Colors.greenAccent,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14)),
                          const Text('CO2 salvo',
                              style: TextStyle(
                                  color: Colors.white38, fontSize: 10)),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
