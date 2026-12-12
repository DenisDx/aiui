/// Shared server targeting for the Xiaozhi management screens.
///
/// The screens never hold a credential themselves: they resolve the origin and
/// ask [ServerTokenProvider] for the current token on every request, so a
/// session that becomes active after the screen opened is used without a
/// rebuild. Without both values the screens show an explicit notice instead of
/// sending an unauthenticated request.
library;

import '../../server/aiui_server_client.dart';
import '../../server/server_models.dart';
import '../../tools/http_client.dart';
import '../l10n/l10n.dart';

/// Supplies the current account API token.
typedef ServerTokenProvider = String? Function();

/// Builds a bearer client, or `null` when the origin or token is missing.
AiuiServerClient? resolveXiaozhiServerClient({
  required Uri? origin,
  required ServerTokenProvider tokenProvider,
  required HttpClientPort httpClient,
}) {
  final target = origin;
  final token = tokenProvider()?.trim();
  if (target == null || token == null || token.isEmpty) return null;
  return AiuiServerClient(
    origin: target,
    apiToken: token,
    httpClient: httpClient,
  );
}

/// Human-readable title and detail for a failed Xiaozhi request.
///
/// The title follows the existing account-panel categories; the detail repeats
/// the server code/message so an unexpected failure is visible, not hidden.
({String title, String detail}) describeXiaozhiFailure(
  AppLocalizations l10n,
  AiuiServerException error,
) {
  final title = switch (error.kind) {
    AiuiServerErrorKind.unauthorized => l10n.serverErrorUnauthorized,
    AiuiServerErrorKind.network => l10n.serverErrorNetwork,
    AiuiServerErrorKind.server => l10n.serverErrorServer,
    AiuiServerErrorKind.protocol => l10n.serverErrorProtocol,
  };
  return (
    title: title,
    detail: l10n.serverErrorDetail(error.code, error.message),
  );
}
