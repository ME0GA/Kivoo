import 'package:flutter_bloc/flutter_bloc.dart';

import 'pool_wallet.dart';

/// The pool wallet as Cubit state — step 5 (LAST) of the incremental
/// Cubit adoption (2026-12-11). This is the money, so the rule is
/// strict: [PoolWalletService] keeps every grant/spend/piggy rule
/// exactly as it was; this Cubit only OBSERVES and delegates.
///
/// Provided at the app root. Freshness is stronger here than in the
/// other steps: the service already broadcasts every coin change on
/// [PoolWalletService.ticker] (add/spend/claim/starter), and this
/// Cubit subscribes to it — so the coin balance updates live no
/// matter who granted or spent, even without a BuildContext. Cash,
/// tokens and the piggy have no broadcast; [load] re-reads them and
/// display screens call it on entry, as before.
///
/// The app-wide EconomyService is deliberately NOT a Cubit: it is an
/// all-static action service (Cloud Functions callables + Firestore
/// fallback transactions) holding no local state — same shape as
/// FirebaseAuthService in step 3. Its balances live in Firestore.
class WalletState {
  const WalletState({
    this.loading = true,
    this.coins = 0,
    this.cash = 0,
    this.tokens = 0,
    this.piggy = 0,
    this.piggyDeadlineMs,
  });

  final bool loading;
  final int coins;
  final int cash;
  final int tokens;
  final int piggy;
  final int? piggyDeadlineMs;

  bool get piggyFull => piggy >= PoolWalletService.piggyCap;

  WalletState copyWith({
    bool? loading,
    int? coins,
    int? cash,
    int? tokens,
    int? piggy,
    int? piggyDeadlineMs,
    bool clearPiggyDeadline = false,
  }) {
    return WalletState(
      loading: loading ?? this.loading,
      coins: coins ?? this.coins,
      cash: cash ?? this.cash,
      tokens: tokens ?? this.tokens,
      piggy: piggy ?? this.piggy,
      piggyDeadlineMs: clearPiggyDeadline
          ? null
          : (piggyDeadlineMs ?? this.piggyDeadlineMs),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WalletState &&
          loading == other.loading &&
          coins == other.coins &&
          cash == other.cash &&
          tokens == other.tokens &&
          piggy == other.piggy &&
          piggyDeadlineMs == other.piggyDeadlineMs;

  @override
  int get hashCode =>
      Object.hash(loading, coins, cash, tokens, piggy, piggyDeadlineMs);
}

class WalletCubit extends Cubit<WalletState> {
  WalletCubit(this._service) : super(const WalletState()) {
    PoolWalletService.ticker.addListener(_onTicker);
  }

  final PoolWalletService _service;

  void _onTicker() {
    final coins = PoolWalletService.ticker.coins;
    if (coins == null || isClosed) return;
    if (coins != state.coins) emit(state.copyWith(coins: coins));
  }

  @override
  Future<void> close() {
    PoolWalletService.ticker.removeListener(_onTicker);
    return super.close();
  }

  /// Re-reads every balance (the piggy read applies its expiry rule,
  /// exactly as any piggy read always did) and emits.
  Future<void> load() async {
    final coins = await _service.coins();
    final cash = await _service.cash();
    final tokens = await _service.tokens();
    final piggy = await _service.piggy();
    final deadline = await _service.piggyDeadlineMs();
    if (isClosed) return;
    emit(
      WalletState(
        loading: false,
        coins: coins,
        cash: cash,
        tokens: tokens,
        piggy: piggy,
        piggyDeadlineMs: deadline,
      ),
    );
  }

  // Delegates: the service decides, the Cubit refreshes the display.
  // Coin changes also arrive instantly through the ticker.

  Future<int> addCoins(int amount, {bool toPiggy = true}) async {
    final total = await _service.addCoins(amount, toPiggy: toPiggy);
    await load();
    return total;
  }

  Future<int> addCash(int amount) async {
    final total = await _service.addCash(amount);
    await load();
    return total;
  }

  Future<int> addTokens(int amount) async {
    final total = await _service.addTokens(amount);
    await load();
    return total;
  }

  Future<bool> spendCoins(int amount) async {
    final ok = await _service.spendCoins(amount);
    if (ok) await load();
    return ok;
  }

  Future<bool> spendCash(int amount) async {
    final ok = await _service.spendCash(amount);
    if (ok) await load();
    return ok;
  }

  Future<bool> spendTokens(int amount) async {
    final ok = await _service.spendTokens(amount);
    if (ok) await load();
    return ok;
  }

  Future<int> claimPiggy() async {
    final amount = await _service.claimPiggy();
    await load();
    return amount;
  }

  Future<bool> grantStarterIfNeeded() async {
    final granted = await _service.grantStarterIfNeeded();
    if (granted) await load();
    return granted;
  }

  Future<bool> expirePiggyIfNeeded() async {
    final expired = await _service.expirePiggyIfNeeded();
    await load();
    return expired;
  }
}
