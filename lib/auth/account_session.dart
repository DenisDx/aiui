/// Account session controller for aiui key authentication (proposal T3).
///
/// [AccountSession] owns the in-memory recovery-key handle, the active
/// identifier/algorithm, the current API token and the account state. It drives
/// [login] (`intent: token`), [register] (`intent: register`) and [refresh]
/// (re-challenge + re-sign) through [AuthClient] and exposes the result to the
/// UI as a [ChangeNotifier].
///
/// **Persistence boundary.** The recovery key and the API token never enter an
/// exportable configuration document. The 12 words are loaded at runtime (see
/// `recovery_key_store.dart`); the API token lives only in this object's memory
/// and is re-obtained with [refresh] when needed. [toString] names only the
/// state.
library;

import 'package:flutter/foundation.dart' show ChangeNotifier;

import 'auth_client.dart';
import 'recovery_key_store.dart';

/// The server-facing account state tracked by [AccountSession].
enum AccountState {
  /// No recovery key is configured yet.
  unconfigured,

  /// A key is configured but the server does not know it.
  unregistered,

  /// Registration or a key change is awaiting e-mail confirmation.
  pending,

  /// The server issued a token for an active account.
  active,

  /// The account is suspended.
  suspended,

  /// The account was deleted.
  deleted,

  /// The last exchange failed.
  error,
}

/// Holds one key-authenticated account session.
final class AccountSession extends ChangeNotifier {
  /// Creates a session around [client].
  ///
  /// [keys] may be supplied immediately (for example from a loaded recovery
  /// key); otherwise call [useMnemonic] later. [apiToken] is an optional token
  /// restored by a host; it is held in memory only.
  AccountSession({required this.client, AuthKeySet? keys, String? apiToken})
    : _apiToken = _normalizeToken(apiToken) {
    _keys = keys;
    _syncKeyIdentity();
    if (_apiToken != null) {
      _state = AccountState.active;
    } else if (_keys != null) {
      _state = AccountState.unregistered;
    }
  }

  /// The typed auth client.
  final AuthClient client;

  /// Minimum interval between automatic re-authentication attempts.
  ///
  /// [refreshForRetry] refuses a refresh inside this window so a failing
  /// exchange is not retried for every rejected server request.
  static const Duration autoRefreshCooldown = Duration(seconds: 30);

  AuthKeySet? _keys;
  String? _identifier;
  String? _algorithm;
  String? _apiToken;
  String? _tokenType;
  String? _tokenExpiresAt;
  AccountState _state = AccountState.unconfigured;
  AuthOutcomeCode? _lastOutcomeCode;
  AuthClientException? _lastError;
  int? _waitSeconds;
  bool _busy = false;
  bool _disposed = false;
  DateTime? _lastExchangeAt;

  /// Current account state.
  AccountState get state => _state;

  /// Whether a recovery key is configured.
  bool get hasRecoveryKey => _keys != null;

  /// The identifier of the key used (or to be used) for the next exchange.
  String? get identifier => _identifier;

  /// The algorithm selected for the next exchange.
  String? get selectedAlgorithm => _algorithm;

  /// The current API token, or `null`. Never persist or log it.
  String? get apiToken => _apiToken;

  /// The issued token scheme (`Bearer`), when a token is held.
  String? get tokenType => _tokenType;

  /// The token expiry, when the server published it.
  String? get tokenExpiresAt => _tokenExpiresAt;

  /// Machine-readable code of the last successful exchange.
  AuthOutcomeCode? get lastOutcomeCode => _lastOutcomeCode;

  /// The last typed failure, or `null`.
  AuthClientException? get lastError => _lastError;

  /// For a pending registration/key change, the server-provided wait.
  int? get waitSeconds => _waitSeconds;

  /// Whether an exchange is in flight.
  bool get busy => _busy;

  /// Installs a recovery key derived from [mnemonic].
  ///
  /// Clears any held token and previous result: the identity may have changed.
  void useMnemonic(String mnemonic, {String passphrase = ''}) {
    _keys = AuthKeySet.fromMnemonic(mnemonic, passphrase: passphrase);
    _resetForNewKey();
    _syncKeyIdentity();
    _state = AccountState.unregistered;
    _notify();
  }

  /// Loads the phrase from [store] and installs it.
  ///
  /// Returns `false` when no phrase is stored; propagates a
  /// [RecoveryKeyStoreException] for a corrupt document. The API token stays
  /// absent until [login] or [refresh] re-signs with the restored key.
  Future<bool> restoreFromStore(RecoveryKeyStore store) async {
    final phrase = await store.loadPhrase();
    if (phrase == null) return false;
    useMnemonic(phrase);
    return true;
  }

  /// Installs a prepared key set (tests and embedding).
  void useKeys(AuthKeySet keys) {
    _keys = keys;
    _resetForNewKey();
    _syncKeyIdentity();
    _state = AccountState.unregistered;
    _notify();
  }

  /// Drops the recovery key, token and account state.
  void clearRecoveryKey() {
    _keys = null;
    _resetForNewKey();
    _identifier = null;
    _algorithm = null;
    _state = AccountState.unconfigured;
    _notify();
  }

  /// Re-points the typed auth client at [origin].
  ///
  /// The shell calls this when the configured server address changes, so the
  /// next [login]/[register]/[refresh] targets the new server without
  /// recreating the session. An equal or `null` origin is a no-op; the held
  /// token and account state are preserved. Propagation validates [origin] the
  /// same way [AuthClient.setOrigin] does.
  void setOrigin(Uri? origin) {
    if (origin == null || origin == client.origin) return;
    client.setOrigin(origin);
    _notify();
  }

  /// Requests a fresh API token (`intent: token`).
  Future<void> login() => _authenticate(AuthIntent.token);

  /// Registers the current key with [email] (`intent: register`).
  Future<void> register(String email) =>
      _authenticate(AuthIntent.register, email: email);

  /// Re-challenges and re-signs to obtain a fresh API token.
  ///
  /// The long-lived key is the recovery key, so a lost or expired token is
  /// replaced without storing anything durable.
  Future<void> refresh() => _authenticate(AuthIntent.token);

  /// Re-challenges to replace an expired token, honoring a cooldown. Returns
  /// the fresh token, or `null` when the cooldown has not elapsed, an exchange
  /// is already running, or the refresh did not produce an active token.
  Future<String?> refreshForRetry() async {
    if (_busy) return null;
    final last = _lastExchangeAt;
    if (last != null && DateTime.now().difference(last) < autoRefreshCooldown) {
      return null;
    }
    await refresh();
    return _state == AccountState.active ? _apiToken : null;
  }

  /// Forgets the held token without touching the recovery key.
  void signOut() {
    _apiToken = null;
    _tokenType = null;
    _tokenExpiresAt = null;
    _lastOutcomeCode = null;
    _lastError = null;
    _waitSeconds = null;
    _state = _keys == null
        ? AccountState.unconfigured
        : AccountState.unregistered;
    _notify();
  }

  Future<void> _authenticate(
    AuthIntent intent, {
    String? email,
    bool forceRecreate = false,
  }) async {
    if (_busy) return;
    _lastExchangeAt = DateTime.now();
    final keys = _keys;
    if (keys == null) {
      _lastError = const AuthClientException(
        AuthErrorCodes.noRecoveryKey,
        'A recovery key is required before signing in.',
        kind: AuthErrorKind.configuration,
      );
      _lastOutcomeCode = null;
      _state = AccountState.error;
      _notify();
      return;
    }
    _busy = true;
    _lastError = null;
    _lastOutcomeCode = null;
    _waitSeconds = null;
    if (!_disposed) notifyListeners();
    try {
      final attempt = await client.authenticate(
        keys: keys,
        intent: intent,
        email: email,
        forceRecreate: forceRecreate,
      );
      if (_disposed) return;
      _applyAttempt(attempt);
    } on AuthClientException catch (failure) {
      if (_disposed) return;
      _applyFailure(failure);
    } on Object {
      if (_disposed) return;
      _applyFailure(
        const AuthClientException(
          AuthErrorCodes.clientError,
          'The authentication exchange failed.',
          kind: AuthErrorKind.server,
        ),
      );
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _applyAttempt(AuthAttempt attempt) {
    _algorithm = attempt.algorithm;
    _identifier = attempt.identifier;
    _lastOutcomeCode = attempt.outcome.code;
    switch (attempt.outcome.code) {
      case AuthOutcomeCode.token:
        final token = attempt.outcome;
        if (token is AuthTokenOutcome) {
          _apiToken = token.token;
          _tokenType = token.tokenType;
          _tokenExpiresAt = token.expiresAt;
        }
        _state = AccountState.active;
      case AuthOutcomeCode.emailSent:
        _clearToken();
        _state = AccountState.pending;
      case AuthOutcomeCode.registrationRequired:
        _clearToken();
        _state = AccountState.unregistered;
      case AuthOutcomeCode.confirmRegistration:
        _clearToken();
        final pending = attempt.outcome;
        if (pending is AuthConfirmRegistrationOutcome) {
          _waitSeconds = pending.waitSeconds;
        }
        _state = AccountState.pending;
      case AuthOutcomeCode.waitToChangeEmail:
        _clearToken();
        final pending = attempt.outcome;
        if (pending is AuthWaitToChangeEmailOutcome) {
          _waitSeconds = pending.waitSeconds;
        }
        _state = AccountState.pending;
      case AuthOutcomeCode.invalidSignature:
        _clearToken();
        _lastError = const AuthClientException(
          AuthErrorCodes.invalidSignature,
          'The server rejected the signature.',
          kind: AuthErrorKind.unauthorized,
        );
        _state = AccountState.error;
    }
  }

  void _applyFailure(AuthClientException failure) {
    _lastError = failure;
    _waitSeconds = failure.retryAfterSeconds;
    if (failure.code == AuthErrorCodes.accountSuspended) {
      _state = AccountState.suspended;
    } else if (failure.code == AuthErrorCodes.accountDeleted) {
      _state = AccountState.deleted;
    } else {
      _state = AccountState.error;
    }
    if (failure.kind == AuthErrorKind.unauthorized) _clearToken();
  }

  void _resetForNewKey() {
    _apiToken = null;
    _tokenType = null;
    _tokenExpiresAt = null;
    _lastOutcomeCode = null;
    _lastError = null;
    _waitSeconds = null;
  }

  void _syncKeyIdentity() {
    final keys = _keys;
    if (keys == null) return;
    final alg = keys.supports(client.preferredAlgorithm)
        ? client.preferredAlgorithm
        : (keys.algorithms.isEmpty ? null : keys.algorithms.first);
    if (alg == null) return;
    _algorithm = alg;
    _identifier = keys.key(alg).identifier;
  }

  void _clearToken() {
    _apiToken = null;
    _tokenType = null;
    _tokenExpiresAt = null;
  }

  static String? _normalizeToken(String? token) {
    final trimmed = token?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _apiToken = null;
    super.dispose();
  }

  @override
  String toString() => 'AccountSession(${_state.name})';
}
