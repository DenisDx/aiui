/// Built-in standard tools: Brave web search/fetch and persistent memory.
///
/// The tools are registered as core standard tools (SPEC 7.2, 7.5, 17.3).
/// They are read-only except `memory_write`, which is `execute` and requires
/// confirmation by default (`policies.confirm_side_effects`, SPEC 7.8, 7.10,
/// 19). `memory_read` and `memory_write` are the two callable halves of the
/// single `memory` tool described by SPEC 7.5; the split keeps the read path
/// cancellable (`request`) and the write path protected from barge-in
/// (`execute`).
///
/// **Platform policy (SPEC_.md, user decision 2026-12-03).** The Brave
/// `web_search`/`web_fetch` built-ins are registered on native platforms only.
/// On Web they are not registered and their descriptions/settings are absent
/// (no call-time error); Web search/fetch come from the same-origin MCP server
/// preset (step 4c). `memory_read`/`memory_write` are registered everywhere.
/// [webToolsEnabled] is the testable seam and defaults to the compile-time
/// platform capability.
///
/// Secrets and HTTP transport are injected. A missing Brave key is a clear
/// `tool.result` error at call time, never a startup failure. No key, header or
/// request URL is logged or included in a result.
library;

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import 'brave_client.dart';
import 'http_client.dart';
import 'platform_capabilities.dart';
import 'secrets.dart';

/// Configuration of the built-in tools.
///
/// Defaults are the Stage 1 baseline; the settings layer (SPEC 15 step 8)
/// supplies the real `tools.*` values through the same object.
final class BuiltinToolsConfig {
  const BuiltinToolsConfig._({
    required this.httpTimeout,
    required this.maxSearchResults,
    required this.maxFetchUrls,
    required this.maxFetchTokens,
    required this.maxFetchTokensPerUrl,
    required this.maxFetchSnippets,
    required this.memoryWriteConfirmation,
    required this.defaultCountry,
    required this.defaultSearchLanguage,
  });

  /// Creates a configuration.
  ///
  /// Throws [ArgumentError] for out-of-range limits. Token and URL bounds match
  /// the documented Brave LLM Context ranges.
  factory BuiltinToolsConfig({
    Duration httpTimeout = const Duration(seconds: 20),
    int maxSearchResults = 5,
    int maxFetchUrls = 3,
    int maxFetchTokens = 8192,
    int maxFetchTokensPerUrl = 2048,
    int maxFetchSnippets = 20,
    bool memoryWriteConfirmation = true,
    String? defaultCountry,
    String? defaultSearchLanguage,
  }) {
    if (httpTimeout <= Duration.zero) {
      throw ArgumentError.value(
        httpTimeout,
        'httpTimeout',
        'the HTTP timeout must be positive',
      );
    }
    if (maxSearchResults < 1 || maxSearchResults > 20) {
      throw ArgumentError.value(
        maxSearchResults,
        'maxSearchResults',
        'supported range is 1-20',
      );
    }
    if (maxFetchUrls < 1 || maxFetchUrls > 50) {
      throw ArgumentError.value(
        maxFetchUrls,
        'maxFetchUrls',
        'supported range is 1-50',
      );
    }
    if (maxFetchTokens < 1024 || maxFetchTokens > 32768) {
      throw ArgumentError.value(
        maxFetchTokens,
        'maxFetchTokens',
        'supported range is 1024-32768',
      );
    }
    if (maxFetchTokensPerUrl < 512 || maxFetchTokensPerUrl > 8192) {
      throw ArgumentError.value(
        maxFetchTokensPerUrl,
        'maxFetchTokensPerUrl',
        'supported range is 512-8192',
      );
    }
    if (maxFetchSnippets < 1 || maxFetchSnippets > 500) {
      throw ArgumentError.value(
        maxFetchSnippets,
        'maxFetchSnippets',
        'supported range is 1-500',
      );
    }
    if (defaultCountry != null && defaultCountry.trim().isEmpty) {
      throw ArgumentError.value(
        defaultCountry,
        'defaultCountry',
        'must be non-empty when set',
      );
    }
    if (defaultSearchLanguage != null && defaultSearchLanguage.trim().isEmpty) {
      throw ArgumentError.value(
        defaultSearchLanguage,
        'defaultSearchLanguage',
        'must be non-empty when set',
      );
    }
    return BuiltinToolsConfig._(
      httpTimeout: httpTimeout,
      maxSearchResults: maxSearchResults,
      maxFetchUrls: maxFetchUrls,
      maxFetchTokens: maxFetchTokens,
      maxFetchTokensPerUrl: maxFetchTokensPerUrl,
      maxFetchSnippets: maxFetchSnippets,
      memoryWriteConfirmation: memoryWriteConfirmation,
      defaultCountry: defaultCountry,
      defaultSearchLanguage: defaultSearchLanguage,
    );
  }

  /// Timeout of one Brave request (within the runtime's own call timeout).
  final Duration httpTimeout;

  /// Maximum `web_search` results requested from Brave (1–20).
  final int maxSearchResults;

  /// Maximum distinct URLs returned by one `web_fetch` call (1–50).
  final int maxFetchUrls;

  /// Token budget of one `web_fetch` call (1024–32768).
  final int maxFetchTokens;

  /// Token budget per URL of one `web_fetch` call (512–8192).
  final int maxFetchTokensPerUrl;

  /// Maximum extracted chunks returned by one `web_fetch` call.
  ///
  /// Brave removed the per-request snippet limit, so the cap is enforced
  /// locally after the response.
  final int maxFetchSnippets;

  /// Whether `memory_write` requires confirmation (default `true`).
  final bool memoryWriteConfirmation;

  /// Optional default country for Brave requests.
  final String? defaultCountry;

  /// Optional default search language for Brave requests.
  final String? defaultSearchLanguage;
}

/// The built-in tool set.
final class BuiltinTools {
  /// Creates the tool set.
  ///
  /// [memoryStore] resolves the final application-scope service at call time, so
  /// a plugin override wins after registry freeze (SPEC 11.6, 11.7).
  /// [webToolsEnabled] overrides the compile-time platform capability; tests use
  /// it to exercise the Web registration set on a native test runner.
  BuiltinTools({
    required HttpClientPort httpClient,
    required SecretsProvider secrets,
    required MemoryStore Function() memoryStore,
    BuiltinToolsConfig? config,
    int Function()? clock,
    Uri? braveBaseUri,
    bool? webToolsEnabled,
  }) : _config = config ?? BuiltinToolsConfig(),
       _webToolsEnabled = webToolsEnabled ?? braveBuiltinsEnabled,
       _clock = clock ?? _systemClock {
    _memoryStore = memoryStore;
    _brave = BraveClient(
      httpClient: httpClient,
      secrets: secrets,
      timeout: _config.httpTimeout,
      baseUri: braveBaseUri,
    );
  }

  final BuiltinToolsConfig _config;
  final bool _webToolsEnabled;
  late final MemoryStore Function() _memoryStore;
  final int Function() _clock;
  late final BraveClient _brave;

  /// The tool registrations supplied by this set.
  List<ToolRegistration> get registrations => <ToolRegistration>[
    if (_webToolsEnabled) ToolRegistration(_webSearchSpec, _webSearch),
    if (_webToolsEnabled) ToolRegistration(_webFetchSpec, _webFetch),
    ToolRegistration(_memoryReadSpec, _memoryRead),
    ToolRegistration(
      ToolSpec(
        name: 'memory_write',
        description:
            'Save a persistent user note. This is the write mode of the '
            'single "memory" tool (SPEC 7.5); the write survives restarts and '
            'is not cancelled by barge-in (execute mode). Returns the stored '
            'record {id, text, time}.'
            '${_config.memoryWriteConfirmation ? ' Requires user confirmation.' : ''}',
        parameters: _memoryWriteParameters,
        mode: ToolMode.execute,
        confirmation: _config.memoryWriteConfirmation
            ? ToolConfirmationPolicy.required
            : ToolConfirmationPolicy.none,
        target: _memoryWriteTarget,
      ),
      _memoryWrite,
    ),
    ToolRegistration(_endCallSpec, _endCall),
  ];

  static const ToolSpec _webSearchSpec = ToolSpec(
    name: 'web_search',
    description:
        'Search the web through Brave Search (native builds only; not '
        'registered in the Web build). Returns result titles, URLs, short '
        'descriptions and additional page excerpts. Read-only. The result '
        'count is bounded by configuration.',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'query': <String, Object?>{
          'type': 'string',
          'minLength': 1,
          'maxLength': 600,
        },
        'count': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 20,
        },
        'country': <String, Object?>{
          'type': 'string',
          'pattern': r'^([A-Za-z]{2}|ALL)$',
        },
        'search_lang': <String, Object?>{
          'type': 'string',
          'minLength': 2,
          'maxLength': 32,
        },
      },
      'required': <String>['query'],
      'additionalProperties': false,
    },
  );

  static const ToolSpec _webFetchSpec = ToolSpec(
    name: 'web_fetch',
    description:
        'Retrieve the readable content of a web page through Brave Search '
        '(native builds only; not registered in the Web build). Brave\'s LLM '
        'Context endpoint is query-based, not an arbitrary URL fetch: the tool '
        'formulates a site-restricted search query for the given URL and '
        'returns extracted text, table or code chunks. Pages that are not in '
        'Brave\'s index cannot be retrieved this way. Read-only; no fallback '
        'provider exists in this version.',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'url': <String, Object?>{
          'type': 'string',
          'minLength': 1,
          'maxLength': 2048,
          'pattern': '^https?://',
        },
      },
      'required': <String>['url'],
      'additionalProperties': false,
    },
  );

  static const ToolSpec _memoryReadSpec = ToolSpec(
    name: 'memory_read',
    description:
        'Read persistent user notes. This is the read mode of the single '
        '"memory" tool (SPEC 7.5). Returns records {id, text, time}, newest '
        'first; optionally filter by a case-insensitive text substring and '
        'bound the number of records. Read-only.',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'query': <String, Object?>{'type': 'string', 'maxLength': 2000},
        'limit': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 100,
        },
      },
      'additionalProperties': false,
    },
  );

  static const Map<String, Object?> _memoryWriteParameters = <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'text': <String, Object?>{
        'type': 'string',
        'minLength': 1,
        'maxLength': 8192,
      },
    },
    'required': <String>['text'],
    'additionalProperties': false,
  };

  static const ToolSpec _endCallSpec = ToolSpec(
    name: 'end_call',
    description:
        'End this conversation and hang up the call. This is a live voice '
        'conversation (a phone-style call), so ending it means disconnecting '
        'the call. Call this tool when the user asks to stop, end or finish '
        'the conversation, or says goodbye (for example "до свидания", '
        '"конец связи", "разговор закончен", "stop", "hang up"). You may call '
        'it before speaking your farewell: the call stays connected until your '
        'farewell message finishes, then disconnects on its own. Pass the '
        'optional `seconds` argument to override the configured hang-up wait. '
        'It is the only way to actually disconnect: without this call the '
        'conversation stays open.',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'seconds': <String, Object?>{
          'type': 'number',
          'minimum': 0,
          'description':
              'Optional wait in seconds before the call disconnects on its '
              'own if your farewell does not arrive; overrides the configured '
              'hang-up delay.',
        },
      },
      'additionalProperties': false,
    },
  );

  Future<Object?> _webSearch(ToolCall call) async {
    final query = _requiredString(call.arguments, 'query');
    final requested = call.arguments['count'];
    final count = _clamp(
      requested is int ? requested : _config.maxSearchResults,
      1,
      _config.maxSearchResults,
    );
    final country = _normalizeCountry(
      _optionalString(call.arguments, 'country') ?? _config.defaultCountry,
    );
    final language = _normalizeLanguage(
      _optionalString(call.arguments, 'search_lang') ??
          _config.defaultSearchLanguage,
    );

    final response = await _brave.search(
      query: query,
      count: count,
      country: country,
      searchLanguage: language,
    );
    // Local cap: a provider response may ignore or exceed the requested count.
    // Never present more results than the caller/config allowed (R4B-07).
    final results = response.results.take(count);
    return <String, Object?>{
      'query': response.alteredQuery ?? query,
      'results': <Object?>[
        for (final result in results)
          <String, Object?>{
            'title': result.title,
            'url': result.url,
            if (result.description != null) 'description': result.description,
            if (result.age != null) 'age': result.age,
            'extra_snippets': result.extraSnippets,
          },
      ],
      if (response.moreResultsAvailable != null)
        'more_results_available': response.moreResultsAvailable,
    };
  }

  Future<Object?> _webFetch(ToolCall call) async {
    final rawUrl = _requiredString(call.arguments, 'url');
    final uri = Uri.tryParse(rawUrl);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const ToolExecutionException(
        'web_fetch requires an absolute http(s) URL',
      );
    }

    final query = buildFetchQuery(uri);
    final response = await _brave.context(
      query: query,
      count: _config.maxFetchUrls,
      maximumNumberOfUrls: _config.maxFetchUrls,
      maximumNumberOfTokens: _config.maxFetchTokens,
      maximumNumberOfTokensPerUrl: _config.maxFetchTokensPerUrl,
      operatorsFallback: false,
      country: _normalizeCountry(_config.defaultCountry),
      searchLanguage: _normalizeLanguage(_config.defaultSearchLanguage),
    );

    // Defensive same-origin filter: `operators_fallback=false` asks Brave not
    // to drop the site: operator, but a provider response is untrusted. The
    // comparison is strict (scheme + host + EFFECTIVE port): a same-host page
    // on another scheme or non-default port is not the fetched target and must
    // not be presented as its content (R4B-03, N4B-02). The effective port is
    // the default port when the URL omits it, so `https://h/a` and
    // `https://h:443/a` are the same origin.
    final sameOrigin = response.pages.where((page) {
      final pageUri = Uri.tryParse(page.url);
      return pageUri != null && _isSameHttpOrigin(uri, pageUri);
    }).toList();
    final ranked = _rankPages(sameOrigin, uri);
    final results = <Object?>[];
    var snippetBudget = _config.maxFetchSnippets;
    var truncated = ranked.length > _config.maxFetchUrls;
    for (final page in ranked) {
      if (results.length >= _config.maxFetchUrls) {
        truncated = true;
        break;
      }
      if (snippetBudget <= 0) {
        truncated = true;
        break;
      }
      final snippets = page.snippets.take(snippetBudget).toList();
      if (snippets.length < page.snippets.length) truncated = true;
      snippetBudget -= snippets.length;
      results.add(<String, Object?>{
        'url': page.url,
        'title': page.title,
        'snippets': snippets,
      });
    }

    return <String, Object?>{
      'url': rawUrl,
      'query': query,
      'results': results,
      'truncated': truncated,
      if (results.isEmpty) 'note': 'No indexed content was found for this URL.',
    };
  }

  Future<Object?> _memoryRead(ToolCall call) async {
    final rawQuery = _optionalString(call.arguments, 'query');
    final rawLimit = call.arguments['limit'];
    final limit = _clamp(rawLimit is int ? rawLimit : 20, 1, 100);
    try {
      final store = _memoryStore();
      await store.init();
      final records = await store.records();
      final filtered = rawQuery == null
          ? records
          : records
                .where(
                  (record) => record.text.toLowerCase().contains(
                    rawQuery.toLowerCase(),
                  ),
                )
                .toList();
      final ordered = List<MemoryRecord>.of(filtered)
        ..sort((a, b) {
          final byTime = b.time.compareTo(a.time);
          return byTime != 0 ? byTime : a.id.compareTo(b.id);
        });
      return <String, Object?>{
        'records': <Object?>[
          for (final record in ordered.take(limit)) record.toJson(),
        ],
      };
    } on ToolExecutionException {
      rethrow;
    } catch (error) {
      throw ToolExecutionException('memory read failed (${error.runtimeType})');
    }
  }

  Future<Object?> _memoryWrite(ToolCall call) async {
    final rawText = call.arguments['text'];
    if (rawText is! String || rawText.trim().isEmpty) {
      throw const ToolExecutionException(
        'memory_write requires non-empty text',
      );
    }
    // Preserve the exact confirmed payload. Trimming is only for the
    // non-whitespace validation and the confirmation-target preview (R4B-08).
    final record = MemoryRecord(
      id: newMemoryId(),
      text: rawText,
      time: _clock(),
    );
    try {
      final store = _memoryStore();
      await store.init();
      await store.save(record);
    } on ToolExecutionException {
      rethrow;
    } catch (error) {
      throw ToolExecutionException(
        'memory write failed (${error.runtimeType})',
      );
    }
    return <String, Object?>{'record': record.toJson()};
  }

  Future<Object?> _endCall(ToolCall call) async {
    final seconds = _endCallSeconds(call.arguments['seconds']);
    return <String, Object?>{
      'ended': true,
      'seconds': ?seconds,
    };
  }
}

/// Returns the optional `end_call` wait in seconds, or `null` when absent or
/// not a finite non-negative number.
num? _endCallSeconds(Object? raw) {
  if (raw is! num || !raw.isFinite || raw < 0) return null;
  return raw;
}

/// Builds the site-restricted Brave query used by `web_fetch`.
///
/// The extracted path words are not a claim that the page exists in the index;
/// the model-visible tool description states the index-coverage caveat.
String buildFetchQuery(Uri url) {
  const maxLength = 600;
  const maxWords = 70;
  final prefix = 'site:${_queryHost(url)}';
  final words = <String>[];
  for (final segment in url.pathSegments) {
    if (segment.isEmpty) continue;
    final cleaned = segment
        .replaceAll(RegExp(r'[/\-_.]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) continue;
    for (final word in cleaned.split(' ')) {
      if (word.isNotEmpty) words.add(word);
    }
  }

  final selected = <String>[];
  var length = prefix.length;
  for (final word in words) {
    if (selected.length >= maxWords) break;
    final addition = 1 + word.length;
    if (length + addition > maxLength) break;
    selected.add(word);
    length += addition;
  }
  return selected.isEmpty ? prefix : '$prefix ${selected.join(' ')}';
}

List<BraveContextPage> _rankPages(List<BraveContextPage> pages, Uri target) {
  final exact = target.toString();
  final targetHost = _normalizedHost(target);
  final indexed = <({int index, BraveContextPage page})>[
    for (var index = 0; index < pages.length; index++)
      (index: index, page: pages[index]),
  ];
  int score(BraveContextPage page) {
    final uri = Uri.tryParse(page.url);
    if (uri == null) return 2;
    if (uri.toString() == exact) return 0;
    if (_normalizedHost(uri) == targetHost) return 1;
    return 2;
  }

  indexed.sort((a, b) {
    final byScore = score(a.page).compareTo(score(b.page));
    return byScore != 0 ? byScore : a.index.compareTo(b.index);
  });
  return <BraveContextPage>[for (final entry in indexed) entry.page];
}

/// Whether [candidate] is the same HTTP origin as [target].
///
/// Strict comparison of scheme, host and EFFECTIVE port. `Uri.port` yields the
/// scheme default (80/443) when the URL omits a port, so an explicit default
/// port matches an omitted one while a non-default port does not. Non-HTTP(S)
/// candidates never match (N4B-02).
bool _isSameHttpOrigin(Uri target, Uri candidate) {
  final candidateScheme = candidate.scheme.toLowerCase();
  if (candidateScheme != 'http' && candidateScheme != 'https') return false;
  if (candidateScheme != target.scheme.toLowerCase()) return false;
  if (_normalizedHost(candidate) != _normalizedHost(target)) return false;
  return candidate.port == target.port;
}

/// Host used for same-origin comparison and the `site:` query operator.
///
/// Lower-cases the host and decodes percent-escaped UTF-8 so an IDN target and
/// a differently-cased provider URL are recognized as the same host. Dart's
/// `Uri.host` lower-cases ASCII hosts already but preserves the case of
/// non-ASCII host bytes.
String _normalizedHost(Uri uri) {
  final host = uri.host;
  try {
    return Uri.decodeComponent(host).toLowerCase();
  } on Object {
    return host.toLowerCase();
  }
}

/// Host as written into the Brave `site:` operator.
String _queryHost(Uri url) => _normalizedHost(url);

String _requiredString(Map<String, Object?> arguments, String name) {
  final value = arguments[name];
  if (value is! String || value.trim().isEmpty) {
    throw ToolExecutionException('"$name" is required and must be non-empty');
  }
  return value.trim();
}

String? _optionalString(Map<String, Object?> arguments, String name) {
  final value = arguments[name];
  if (value is! String || value.trim().isEmpty) return null;
  return value.trim();
}

String? _normalizeCountry(String? value) {
  if (value == null || value.isEmpty) return null;
  return value.toUpperCase();
}

String? _normalizeLanguage(String? value) {
  if (value == null || value.isEmpty) return null;
  return value.toLowerCase();
}

int _clamp(int value, int minimum, int maximum) =>
    value < minimum ? minimum : (value > maximum ? maximum : value);

String? _memoryWriteTarget(Map<String, Object?> arguments) {
  final text = arguments['text'];
  if (text is! String) return null;
  final singleLine = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (singleLine.length <= 80) return 'memory: $singleLine';
  return 'memory: ${singleLine.substring(0, 77)}...';
}

int _systemClock() => DateTime.now().millisecondsSinceEpoch;

/// Registers the built-in tools in [registry].
///
/// [memoryStore] resolves the final application-scope service at call time.
/// [webToolsEnabled] overrides the compile-time platform capability (Web
/// registration set); `null` uses the platform default.
void registerBuiltinTools(
  AiuiRegistry registry, {
  required HttpClientPort httpClient,
  required SecretsProvider secrets,
  required MemoryStore Function() memoryStore,
  BuiltinToolsConfig? config,
  int Function()? clock,
  Uri? braveBaseUri,
  bool? webToolsEnabled,
}) {
  final tools = BuiltinTools(
    httpClient: httpClient,
    secrets: secrets,
    memoryStore: memoryStore,
    config: config,
    clock: clock,
    braveBaseUri: braveBaseUri,
    webToolsEnabled: webToolsEnabled,
  );
  for (final registration in tools.registrations) {
    registry.registerTool(registration.spec, registration.handler);
  }
}
