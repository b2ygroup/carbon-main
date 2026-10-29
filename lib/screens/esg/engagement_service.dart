// lib/screens/esg/engagement_service.dart
//
// Ranking, totais e notícias vindos do servidor (getEngagementFeed).

import 'package:cloud_functions/cloud_functions.dart';

class RankingRow {
  final int rank;
  final String name;
  final String sector;
  final String city;
  final String state;
  final double totalKg;
  final double certifiedKg;
  final bool isMe;
  const RankingRow({
    required this.rank,
    required this.name,
    required this.sector,
    required this.city,
    required this.state,
    required this.totalKg,
    required this.certifiedKg,
    required this.isMe,
  });
}

class NewsRow {
  final String title;
  final String source;
  final String url;
  final DateTime? publishedAt;
  const NewsRow(this.title, this.source, this.url, this.publishedAt);
}

class MyStanding {
  final int rank;
  final int of;
  final double totalKg;
  final double tripsKg;
  final double coinKg;
  final double certifiedKg;
  final bool optIn;
  const MyStanding({
    required this.rank,
    required this.of,
    required this.totalKg,
    required this.tripsKg,
    required this.coinKg,
    required this.certifiedKg,
    required this.optIn,
  });
}

class EngagementFeed {
  final List<RankingRow> ranking;
  final MyStanding? me;
  final int companiesActive;
  final int companiesRegistered;
  final double totalKg;
  final double certifiedKg;
  final int treesEquivalent;
  final List<NewsRow> news;
  const EngagementFeed({
    required this.ranking,
    required this.me,
    required this.companiesActive,
    required this.companiesRegistered,
    required this.totalKg,
    required this.certifiedKg,
    required this.treesEquivalent,
    required this.news,
  });

  static const EngagementFeed empty = EngagementFeed(
    ranking: [],
    me: null,
    companiesActive: 0,
    companiesRegistered: 0,
    totalKg: 0,
    certifiedKg: 0,
    treesEquivalent: 0,
    news: [],
  );
}

double _d(dynamic v) => v is num ? v.toDouble() : 0;

class EngagementService {
  EngagementService._();

  static final FirebaseFunctions _fn =
      FirebaseFunctions.instanceFor(region: 'southamerica-east1');

  static Future<EngagementFeed> fetch() async {
    final res = await _fn.httpsCallable('getEngagementFeed').call();
    final m = Map<String, dynamic>.from(res.data as Map);

    final ranking = <RankingRow>[];
    for (final r in (m['ranking'] as List? ?? const [])) {
      final x = Map<String, dynamic>.from(r as Map);
      ranking.add(RankingRow(
        rank: (x['rank'] as num?)?.toInt() ?? 0,
        name: (x['name'] ?? '').toString(),
        sector: (x['sector'] ?? '').toString(),
        city: (x['city'] ?? '').toString(),
        state: (x['state'] ?? '').toString(),
        totalKg: _d(x['totalKg']),
        certifiedKg: _d(x['certifiedKg']),
        isMe: x['isMe'] == true,
      ));
    }

    MyStanding? me;
    if (m['me'] is Map) {
      final x = Map<String, dynamic>.from(m['me'] as Map);
      me = MyStanding(
        rank: (x['rank'] as num?)?.toInt() ?? 0,
        of: (x['of'] as num?)?.toInt() ?? 0,
        totalKg: _d(x['totalKg']),
        tripsKg: _d(x['tripsKg']),
        coinKg: _d(x['coinKg']),
        certifiedKg: _d(x['certifiedKg']),
        optIn: x['optIn'] == true,
      );
    }

    final t = m['totals'] is Map
        ? Map<String, dynamic>.from(m['totals'] as Map)
        : <String, dynamic>{};

    final news = <NewsRow>[];
    for (final n in (m['news'] as List? ?? const [])) {
      final x = Map<String, dynamic>.from(n as Map);
      news.add(NewsRow(
        (x['title'] ?? '').toString(),
        (x['source'] ?? '').toString(),
        (x['url'] ?? '').toString(),
        DateTime.tryParse((x['publishedAt'] ?? '').toString()),
      ));
    }

    return EngagementFeed(
      ranking: ranking,
      me: me,
      companiesActive: (t['companiesActive'] as num?)?.toInt() ?? 0,
      companiesRegistered: (t['companiesRegistered'] as num?)?.toInt() ?? 0,
      totalKg: _d(t['totalKg']),
      certifiedKg: _d(t['certifiedKg']),
      treesEquivalent: (t['treesEquivalent'] as num?)?.toInt() ?? 0,
      news: news,
    );
  }
}
