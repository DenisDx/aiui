/// Qwen Audio Live connection settings (SPEC §9.3, SPEC_.md transport amendment).
///
/// The service endpoint (`qwen-audio-3.1-live` on `/api-ws/v1/live`) is fixed;
/// the workspace, region, frontend model and an optional explicit WebSocket
/// base are user settings.
/// The DashScope key is never part of this object: it is read from the
/// `SecretsProvider` at connect time (SPEC 13).
library;

/// Default region: Singapore (SPEC_.md, user decision 2026-12-04).
const String qwenDefaultRegion = 'ap-southeast-1';

/// Beijing region (selectable; SPEC_.md).
const String qwenBeijingRegion = 'cn-beijing';

/// Default frontend model used in `session.update.session.model`.
const String qwenDefaultModel = 'qwen-audio-4.0-realtime-preview';

/// The other valid frontend model (Alibaba realtime documentation).
const String qwenFlashModel = 'qwen-audio-3.1-realtime-flash';

/// The service selected by the URL query (`?model=`), not the frontend model.
const String qwenLiveServiceModel = 'qwen-audio-3.1-live';

/// WebSocket path of the Live dialect on the provider.
const String qwenLivePath = '/api-ws/v1/live';

/// Provider name in the aiui provider-proxy contract.
const String qwenProxyProvider = 'dashscope';

/// Upstream path forwarded by the provider proxy (no leading slash).
const String qwenLiveUpstreamPath = 'api-ws/v1/live';

/// Web provider-proxy path for the Live dialect (`aiui_proxy_contract.md` §4).
///
/// The proxy is a transparent pipe: no auth frame, credentials travel in the
/// WebSocket subprotocol tokens.
const String qwenLiveProxyPath =
    '/ws/v1/proxy/$qwenProxyProvider/'
    '$qwenLiveUpstreamPath';

/// Input audio format required by the Live dialect: 16 kHz mono PCM16LE.
const int qwenInputSampleRate = 16000;

/// Output audio format returned by the Live dialect: 24 kHz mono PCM16LE.
const int qwenOutputSampleRate = 24000;

/// Frame duration used on both directions (server frames and local audio).
const int qwenFrameMs = 20;

/// Qwen Audio Live settings.
///
/// Construction validates the workspace, region and model in every build mode
/// (not only asserts), because they become parts of a network host name and a
/// model-facing payload.
final class QwenConfig {
  const QwenConfig._({
    required this.workspaceId,
    required this.region,
    required this.model,
    required this.baseUrl,
    required this.voice,
    required this.inputSampleRate,
    required this.outputSampleRate,
    required this.proxyOrigin,
    required this.debugLocalServer,
  });

  /// Creates a configuration.
  ///
  /// [workspaceId] is the DashScope workspace (a setting, never a secret).
  /// [region] defaults to Singapore; [model] is the frontend speech model. Its
  /// format is validated; unknown ids are accepted but reported as unverified
  /// through [modelIsVerified].
  /// [baseUrl], when set, is a bare host or a `wss://`/`https://` URL that
  /// replaces the `{workspaceId}.{region}.maas.aliyuncs.com` host; it is
  /// normalized to an authority and always used over `wss`. [proxyOrigin] is
  /// the origin of the Web build's provider proxy and is ignored by native
  /// transports. Throws [ArgumentError] for a malformed workspace, region,
  /// model, base URL, sample rate or proxy origin.
  factory QwenConfig({
    required String workspaceId,
    String region = qwenDefaultRegion,
    String model = qwenDefaultModel,
    String? baseUrl,
    String? voice,
    int inputSampleRate = qwenInputSampleRate,
    int outputSampleRate = qwenOutputSampleRate,
    Uri? proxyOrigin,
    bool debugLocalServer = false,
  }) {
    final workspace = workspaceId.trim();
    if (!_workspacePattern.hasMatch(workspace)) {
      throw ArgumentError.value(
        workspaceId,
        'workspaceId',
        'a workspace id is required and must contain only letters, digits, '
            '"-" and "_"',
      );
    }
    final zone = region.trim();
    if (!_regionPattern.hasMatch(zone)) {
      throw ArgumentError.value(
        region,
        'region',
        'a region is required and must contain only lower-case letters, '
            'digits and "-"',
      );
    }
    final frontendModel = model.trim();
    if (!_modelPattern.hasMatch(frontendModel)) {
      throw ArgumentError.value(
        model,
        'model',
        'a model id is required and must contain only letters, digits, ".", '
            '"-" and "_"',
      );
    }
    final base = _normalizeBaseUrl(baseUrl);
    if (voice != null && voice.trim().isEmpty) {
      throw ArgumentError.value(voice, 'voice', 'voice must not be empty');
    }
    if (inputSampleRate != qwenInputSampleRate) {
      throw ArgumentError.value(
        inputSampleRate,
        'inputSampleRate',
        'the Live dialect requires 16 kHz input; the node resamples other '
            'incoming rates to this model rate',
      );
    }
    if (outputSampleRate != qwenOutputSampleRate) {
      throw ArgumentError.value(
        outputSampleRate,
        'outputSampleRate',
        'the Live dialect returns 24 kHz output; changing it would mislabel '
            'the samples',
      );
    }
    if (proxyOrigin != null &&
        !_validProxyOrigin(proxyOrigin, debugLocalServer)) {
      throw ArgumentError.value(
        proxyOrigin,
        'proxyOrigin',
        'the proxy origin must be an https URI with a host; plaintext http is '
            'accepted only for a local development host (localhost, 127.0.0.1 '
            'and, in a debug build, RFC1918 private addresses)',
      );
    }
    return QwenConfig._(
      workspaceId: workspace,
      region: zone,
      model: frontendModel,
      baseUrl: base,
      voice: voice?.trim(),
      inputSampleRate: inputSampleRate,
      outputSampleRate: outputSampleRate,
      proxyOrigin: proxyOrigin,
      debugLocalServer: debugLocalServer,
    );
  }

  /// DashScope workspace id.
  final String workspaceId;

  /// Service region (`ap-southeast-1` by default).
  final String region;

  /// Frontend speech model id used in `session.update`.
  final String model;

  /// Whether [model] is one of the documented (verified) frontend ids.
  bool get modelIsVerified => _verifiedModels.contains(model);

  /// Optional explicit Live base as a normalized `host[:port]`.
  ///
  /// `null` means the host is built from [workspaceId] and [region]. A set
  /// value replaces only the host; the Live path and service-model query are
  /// fixed.
  final String? baseUrl;

  /// Optional voice id; the service default is used when `null`.
  final String? voice;

  /// Required input sample rate (16 kHz).
  final int inputSampleRate;

  /// Required output sample rate (24 kHz).
  final int outputSampleRate;

  /// Web load origin for the provider proxy, or `null` on native.
  final Uri? proxyOrigin;

  /// Whether a debug build may use a plaintext RFC1918 local server origin.
  ///
  /// Release builds leave this `false`, so the established loopback-only
  /// plaintext exception is unchanged (R6C-03). The bootstrap sets it only for a
  /// debug `debug.server_base_url`.
  final bool debugLocalServer;

  /// Upstream Live WebSocket URI. It contains no credential.
  ///
  /// An explicit [baseUrl] replaces the workspace/region host; the fixed Live
  /// path and service-model query are always kept.
  Uri get upstreamUri {
    final base = baseUrl;
    if (base != null) {
      final authority = Uri.parse('wss://$base');
      return Uri(
        scheme: 'wss',
        host: authority.host,
        port: authority.hasPort ? authority.port : null,
        path: qwenLivePath,
        queryParameters: <String, String>{'model': qwenLiveServiceModel},
      );
    }
    return Uri(
      scheme: 'wss',
      host: '$workspaceId.$region.maas.aliyuncs.com',
      path: qwenLivePath,
      queryParameters: <String, String>{'model': qwenLiveServiceModel},
    );
  }

  /// Provider-proxy URI for the Web build (`aiui_proxy_contract.md` §4).
  ///
  /// The proxy is a plain pipe at
  /// `/ws/v1/proxy/dashscope/api-ws/v1/live`; the upstream origin rides in the
  /// reserved `aiui_base` query value and the service model in `model`. No
  /// credential is ever part of this URL.
  ///
  /// An `https` origin becomes `wss`; a documented local-development `http`
  /// origin becomes `ws` (R6C-03; SPEC_.md debug-CORS). The credential-bearing
  /// path therefore never uses plaintext `ws` outside the local-development
  /// exception.
  ///
  /// Throws [StateError] when no proxy origin was configured: the Web transport
  /// must fail explicitly instead of opening an unauthenticated connection.
  Uri get proxyUri {
    final origin = proxyOrigin;
    if (origin == null) {
      throw StateError(
        'no Web provider-proxy origin is configured; set '
        'QwenConfig.proxyOrigin to the origin the Web app was loaded from',
      );
    }
    final upstream = upstreamUri;
    final upstreamOrigin = '${upstream.scheme}://${upstream.authority}';
    return Uri(
      scheme: origin.scheme == 'https' ? 'wss' : 'ws',
      host: origin.host,
      port: origin.hasPort ? origin.port : null,
      path: qwenLiveProxyPath,
      queryParameters: <String, String>{
        'aiui_base': upstreamOrigin,
        'model': qwenLiveServiceModel,
      },
    );
  }

  /// Whether the configured Web proxy uses plaintext HTTP.
  ///
  /// True for the documented local-development exception (loopback, and
  /// RFC1918 private addresses in a debug build); the Web adapter reports a
  /// loud non-fatal warning when this is the case (R6C-03).
  bool get proxyUsesInsecureTransport =>
      proxyOrigin != null && proxyOrigin!.scheme == 'http';

  /// Returns a copy with selected fields replaced.
  QwenConfig copyWith({
    String? workspaceId,
    String? region,
    String? model,
    String? baseUrl,
    String? voice,
    int? inputSampleRate,
    int? outputSampleRate,
    Uri? proxyOrigin,
    bool? debugLocalServer,
  }) => QwenConfig(
    workspaceId: workspaceId ?? this.workspaceId,
    region: region ?? this.region,
    model: model ?? this.model,
    baseUrl: baseUrl ?? this.baseUrl,
    voice: voice ?? this.voice,
    inputSampleRate: inputSampleRate ?? this.inputSampleRate,
    outputSampleRate: outputSampleRate ?? this.outputSampleRate,
    proxyOrigin: proxyOrigin ?? this.proxyOrigin,
    debugLocalServer: debugLocalServer ?? this.debugLocalServer,
  );

  static final RegExp _workspacePattern = RegExp(r'^[A-Za-z0-9][\w-]*$');
  static final RegExp _regionPattern = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');
  static final RegExp _modelPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');
  static final RegExp _basePattern = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]{1,5})?$',
  );

  /// Normalizes an explicit base to `host[:port]`.
  ///
  /// Accepts a bare host or a `wss://`/`https://` URL. A different scheme, an
  /// empty host, a path-only value or an invalid port is rejected; the path and
  /// query are ignored because the Live path is fixed.
  static String? _normalizeBaseUrl(String? raw) {
    if (raw == null) return null;
    var value = raw.trim();
    if (value.isEmpty) return null;
    final lower = value.toLowerCase();
    if (lower.startsWith('wss://')) {
      value = value.substring('wss://'.length);
    } else if (lower.startsWith('https://')) {
      value = value.substring('https://'.length);
    } else if (value.contains('://')) {
      throw ArgumentError.value(
        raw,
        'baseUrl',
        'baseUrl must be a bare host or a wss:// URL',
      );
    }
    final cut = value.indexOf(RegExp(r'[/?#]'));
    if (cut >= 0) value = value.substring(0, cut);
    if (!_basePattern.hasMatch(value)) {
      throw ArgumentError.value(
        raw,
        'baseUrl',
        'baseUrl must be a host name with an optional port',
      );
    }
    final colon = value.indexOf(':');
    if (colon >= 0) {
      final port = int.tryParse(value.substring(colon + 1));
      if (port == null || port < 1 || port > 65535) {
        throw ArgumentError.value(
          raw,
          'baseUrl',
          'baseUrl port must be between 1 and 65535',
        );
      }
    }
    return value;
  }

  /// Frontend models accepted for the Live session.
  ///
  /// The Alibaba documentation lists these two frontend models. Other ids are
  /// accepted (only their format is checked) but are not in this verified set.
  static const Set<String> _verifiedModels = <String>{
    qwenDefaultModel,
    qwenFlashModel,
  };

  /// A proxy origin is trusted only over TLS. Plaintext `http` is a documented
  /// local-development exception: `localhost`/`127.0.0.1` in every build, plus
  /// the loopback range and RFC1918 private addresses when [debugLocalServer]
  /// is set. No other HTTP host is ever accepted (R6C-03; SPEC_.md debug-CORS).
  static bool _validProxyOrigin(Uri origin, bool debugLocalServer) {
    if (origin.host.isEmpty) return false;
    if (origin.scheme == 'https') return true;
    if (origin.scheme != 'http') return false;
    if (_isLoopbackDevelopmentHost(origin.host)) return true;
    return debugLocalServer && _isDebugLocalAddress(origin.host);
  }

  static bool _isLoopbackDevelopmentHost(String host) =>
      host == 'localhost' || host == '127.0.0.1';

  /// The wider debug-only local address set: 127.0.0.0/8 and RFC1918 IPv4.
  static bool _isDebugLocalAddress(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return false;
    final octets = <int>[];
    for (final part in parts) {
      final value = int.tryParse(part);
      if (value == null || value < 0 || value > 255) return false;
      octets.add(value);
    }
    final a = octets[0];
    final b = octets[1];
    return a == 127 ||
        a == 10 ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 192 && b == 168);
  }
}
