import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/engagement/engagement_models.dart';
import '../features/multiplayer/models.dart';
import '../ui/cosmetics.dart';
import '../features/social/social_models.dart';
import 'ads/ad_service.dart';
import 'auth/google_account_service.dart';
import 'auth/guest_auth_service.dart';
import 'network/api_client.dart';
import 'network/signalr_service.dart';
import 'storage/local_storage.dart';

/// Overridden in main() once SharedPreferences has loaded.
final localStorageProvider = Provider<LocalStorage>((ref) => throw UnimplementedError());

final authProvider = Provider<GuestAuthService>((ref) => GuestAuthService());

final apiProvider = Provider<ApiClient>((ref) => ApiClient(ref.watch(authProvider)));

final signalRProvider = Provider<SignalRService>((ref) {
  final s = SignalRService(ref.watch(authProvider));
  ref.onDispose(s.disconnect);
  return s;
});

final adServiceProvider = Provider<AdService>((ref) => AdService());

final googleAccountProvider = Provider<GoogleAccountService>(
  (ref) => GoogleAccountService(ref.watch(authProvider), ref.watch(apiProvider), ref.watch(signalRProvider)),
);

final profileProvider = FutureProvider<PlayerProfile>((ref) async {
  final json = await ref.watch(apiProvider).get('/players/me');
  return PlayerProfile.fromJson(json);
});

/// Global (rating) or friends leaderboard.
final leaderboardProvider = FutureProvider.family<(List<LeaderboardRow>, LeaderboardRow?), bool>((ref, friendsOnly) async {
  final json = await ref.watch(apiProvider).get(friendsOnly ? '/leaderboards/friends' : '/leaderboards/global') as Map;
  final top = [for (final r in json['top'] as List) LeaderboardRow.fromJson(r)];
  final me = json['me'] == null ? null : LeaderboardRow.fromJson(json['me']);
  return (top, me);
});

final friendsProvider = FutureProvider<FriendsData>((ref) async {
  return FriendsData.fromJson(await ref.watch(apiProvider).get('/friends'));
});

/// Level, XP, league, coins, daily gift, missions, unlocked achievements, equipped cosmetics.
final summaryProvider = FutureProvider<Summary>((ref) async {
  final s = Summary.fromJson(await ref.watch(apiProvider).get('/me/summary'));
  await Cosmetics.apply(ball: s.ball, tube: s.tube, background: s.background);
  return s;
});

final shopProvider = FutureProvider<List<ShopItem>>((ref) async {
  final json = await ref.watch(apiProvider).get('/shop') as List;
  return [for (final i in json) ShopItem.fromJson(i)];
});

final achievementsProvider = FutureProvider<List<Achievement>>((ref) async {
  final json = await ref.watch(apiProvider).get('/achievements') as List;
  return [for (final a in json) Achievement.fromJson(a)];
});

final tournamentsProvider = FutureProvider<List<TournamentSummary>>((ref) async {
  final json = await ref.watch(apiProvider).get('/tournaments') as List;
  return [for (final t in json) TournamentSummary.fromJson(t)];
});
