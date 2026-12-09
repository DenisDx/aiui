/// Localized account-state and authentication feedback (proposal T4).
///
/// The account windows share one mapping from the typed auth results of
/// `lib/auth` to user-facing text, so a server code is explained the same way
/// wherever it surfaces. No message contains the recovery key or the API token;
/// the server's raw explanation is never shown, only its machine code.
library;

import '../../auth/account_session.dart';
import '../../auth/auth_client.dart';
import '../l10n/l10n.dart';

/// Localized label of an [AccountState].
String accountStateLabel(AppLocalizations l10n, AccountState state) =>
    switch (state) {
      AccountState.unconfigured => l10n.accountStateUnconfigured,
      AccountState.unregistered => l10n.accountStateUnregistered,
      AccountState.pending => l10n.accountStatePending,
      AccountState.active => l10n.accountStateActive,
      AccountState.suspended => l10n.accountStateSuspended,
      AccountState.deleted => l10n.accountStateDeleted,
      AccountState.error => l10n.accountStateError,
    };

/// Localized explanation of the last exchange in [session], or `null`.
///
/// Covers the in-flight state, the typed failure and every success outcome of
/// the auth protocol (`spec_aiui_user_auth.md` §6).
String? accountExchangeMessage(AppLocalizations l10n, AccountSession session) {
  if (session.busy) return l10n.accountWorking;
  final failure = session.lastError;
  if (failure != null) {
    return accountFailureMessage(l10n, failure, _sessionAddress(session));
  }
  final code = session.lastOutcomeCode;
  if (code == null) return null;
  final wait = session.waitSeconds;
  return switch (code) {
    AuthOutcomeCode.token => l10n.accountAuthActive,
    AuthOutcomeCode.emailSent => l10n.accountAuthEmailSent,
    AuthOutcomeCode.registrationRequired =>
      l10n.accountAuthRegistrationRequired,
    AuthOutcomeCode.confirmRegistration =>
      wait == null
          ? l10n.accountAuthConfirmRegistration
          : l10n.accountAuthConfirmRegistrationWait(wait),
    AuthOutcomeCode.waitToChangeEmail =>
      wait == null
          ? l10n.accountAuthWaitToChangeEmail
          : l10n.accountAuthWaitToChangeEmailWait(wait),
    AuthOutcomeCode.invalidSignature => l10n.accountAuthInvalidSignature,
  };
}

/// Localized explanation of an [AuthClientException].
///
/// A response that arrived with a non-2xx status is a server/protocol error,
/// not a transport failure: it is reported with its HTTP status. "The server
/// could not be reached" is reserved for exchanges that failed before any
/// response was available ([AuthErrorKind.network] without a status code), and
/// names [address] — the origin the client actually tried.
String accountFailureMessage(
  AppLocalizations l10n,
  AuthClientException failure,
  String address,
) {
  final wait = failure.retryAfterSeconds;
  final status = failure.statusCode;
  final httpError = status != null && (status < 200 || status >= 300);
  return switch (failure.code) {
    AuthErrorCodes.rateLimited =>
      wait == null
          ? l10n.accountAuthRateLimitedNoWait
          : l10n.accountAuthRateLimited(wait),
    AuthErrorCodes.emailKnown => l10n.accountAuthEmailKnown,
    AuthErrorCodes.registrationPending => l10n.accountAuthConfirmRegistration,
    AuthErrorCodes.accountSuspended => l10n.accountAuthSuspended,
    AuthErrorCodes.accountDeleted => l10n.accountAuthDeleted,
    AuthErrorCodes.nonceInvalid => l10n.accountAuthNonceInvalid,
    AuthErrorCodes.unauthorized => l10n.accountAuthUnauthorized,
    AuthErrorCodes.networkError => l10n.accountAuthNetwork(address),
    AuthErrorCodes.invalidResponse =>
      httpError ? l10n.accountAuthHttpError(status) : l10n.accountAuthProtocol,
    AuthErrorCodes.unsupportedAlgorithm => l10n.accountAuthUnsupportedAlgorithm,
    AuthErrorCodes.noRecoveryKey => l10n.accountAuthNoKey,
    AuthErrorCodes.quotaExceeded ||
    AuthErrorCodes.limitReached => l10n.accountAuthLimit,
    AuthErrorCodes.signatureInvalid ||
    AuthErrorCodes.invalidSignature => l10n.accountAuthInvalidSignature,
    _ => switch (failure.kind) {
      AuthErrorKind.network => l10n.accountAuthNetwork(address),
      AuthErrorKind.protocol =>
        httpError
            ? l10n.accountAuthHttpError(status)
            : l10n.accountAuthProtocol,
      AuthErrorKind.unsupportedAlgorithm =>
        l10n.accountAuthUnsupportedAlgorithm,
      AuthErrorKind.configuration => l10n.accountAuthNoKey,
      AuthErrorKind.unauthorized => l10n.accountAuthUnauthorized,
      AuthErrorKind.server =>
        httpError
            ? l10n.accountAuthHttpError(status)
            : l10n.accountAuthGeneric(failure.code),
    },
  };
}

/// The server origin the session's client tried, as localized display text.
///
/// Reuses the client's resolved origin so the address in a network failure is
/// the one actually attempted, not a separately re-parsed setting.
String _sessionAddress(AccountSession session) =>
    session.client.origin.toString();

/// Whether the last exchange in [session] ended in a failure worth warning
/// about (as opposed to a non-error unregistered/pending state).
bool accountExchangeFailed(AccountSession session) {
  if (session.lastError != null) return true;
  return session.lastOutcomeCode == AuthOutcomeCode.invalidSignature;
}
