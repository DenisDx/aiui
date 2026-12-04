/// Minimal Brave Search API client for the built-in tools (SPEC 7.5, 20.2).
///
/// Two endpoints are used:
///
/// * `GET /res/v1/web/search` for `web_search`;
/// * `GET /res/v1/llm/context` for `web_fetch`.
///
/// The LLM Context endpoint is query-based, not an arbitrary URL fetch: a
/// caller formulates a site-restricted query for the target URL. The client
/// only builds requests and parses responses; the tool layer owns query
/// formulation and result limits.
///
/// **Secrets.** The subscription token is read through [SecretsProvider] at call
/// time. It is placed in the `X-Subscription-Token` header and never appears in
/// an exception, log or tool result. Error messages carry only the HTTP status
/// and Brave's stable error code.
library;

import 'dart:convert';

import 'package:aiui_core/aiui_core.dart' show ToolExecutionException;

import 'http_client.dart';
import 'secrets.dart';

/// One web-search result.
final class BraveSearchResult {
  /// Creates a result.
  const BraveSearchResult({
    required this.title,
    required this.url,
    this.description,
    this.age,
    this.extraSnippets = const <String>[],
  });

  /// Page title.
  final String title;

  /// Page URL.
  final String url;

  /// Short result description, when provided.
  final String? description;

  /// Human-readable page age, when provided.
  final String? age;

  /// Additional excerpts from the page.
  final List<String> extraSnippets;
}

/// Parsed web-search response.
final class BraveSearchResponse {
  /// Creates a response.
  const BraveSearchResponse({
    this.results = const <BraveSearchResult>[],
    this.alteredQuery,
    this.moreResultsAvailable,
  });

  /// Web results.
  final List<BraveSearchResult> results;

  /// Spellchecked query, when Brave altered the query.
  final String? alteredQuery;

  /// Whether another result page exists.
  final bool? moreResultsAvailable;
}

/// One extracted page in an LLM Context response.
final class BraveContextPage {
  /// Creates a page.
  const BraveContextPage({
    required this.url,
    required this.title,
    required this.snippets,
  });

  /// Source URL.
  final String url;

  /// Page title.
  final String title;

  /// Extracted text, table or code chunks.
  final List<String> snippets;
}

/// Parsed LLM Context response.
final class BraveContextResponse {
  /// Creates a response.
  const BraveContextResponse({this.pages = const <BraveContextPage>[]});

  /// Extracted pages, in Brave relevance order.
  final List<BraveContextPage> pages;
}

/// Brave Search API client.
final class BraveClient {
  /// Creates a client.
  ///
  /// [baseUri] defaults to the public API and is injectable for tests.
  BraveClient({
    required HttpClientPort httpClient,
    required SecretsProvider secrets,
    Duration timeout = const Duration(seconds: 20),
    Uri? baseUri,
  }) : _baseUri = baseUri ?? Uri.parse('https://api.search.brave.com') {
    _httpClient = httpClient;
    _secrets = secrets;
    _timeout = timeout;
  }

  late final HttpClientPort _httpClient;
  late final SecretsProvider _secrets;
  late final Duration _timeout;
  final Uri _baseUri;

  /// Searches the web.
  ///
  /// `query` is required; [count], [country], [searchLanguage] and [offset] map
  /// to the documented Brave parameters. Supported result count is 1–20.
  Future<BraveSearchResponse> search({
    required String query,
    int? count,
    String? country,
    String? searchLanguage,
    int? offset,
  }) async {
    final parameters = <String, String>{
      'q': query,
      'result_filter': 'web',
      'text_decorations': 'false',
      'extra_snippets': 'true',
      if (count != null) 'count': '$count',
      if (offset != null) 'offset': '$offset',
      if (country != null && country.isNotEmpty) 'country': country,
      if (searchLanguage != null && searchLanguage.isNotEmpty)
        'search_lang': searchLanguage,
    };
    final document = await _get('/res/v1/web/search', parameters);
    final web = document['web'];
    final results = <BraveSearchResult>[];
    if (web != null) {
      if (web is! Map) {
        throw const ToolExecutionException(
          'Brave returned an invalid web-search response',
        );
      }
      final rawResults = web['results'];
      if (rawResults != null) {
        if (rawResults is! List) {
          throw const ToolExecutionException(
            'Brave returned an invalid web-search response',
          );
        }
        for (final entry in rawResults) {
          if (entry is! Map) continue;
          final result = _parseSearchResult(entry);
          if (result != null) results.add(result);
        }
      }
    }

    String? altered;
    bool? more;
    final queryInfo = document['query'];
    if (queryInfo is Map) {
      final rawAltered = queryInfo['altered'];
      if (rawAltered is String && rawAltered.isNotEmpty) altered = rawAltered;
      final rawMore = queryInfo['more_results_available'];
      if (rawMore is bool) more = rawMore;
    }
    return BraveSearchResponse(
      results: List<BraveSearchResult>.unmodifiable(results),
      alteredQuery: altered,
      moreResultsAvailable: more,
    );
  }

  /// Retrieves extracted page content for [query].
  ///
  /// The endpoint is a search, not a URL fetch. [maximumNumberOfUrls],
  /// [maximumNumberOfTokens] and [maximumNumberOfTokensPerUrl] map to Brave's
  /// context-size parameters; the token values must stay inside the documented
  /// ranges. [operatorsFallback] is sent when set; `false` tells Brave not to
  /// fall back to unrelated results when the query operators (such as `site:`)
  /// match nothing.
  Future<BraveContextResponse> context({
    required String query,
    int? count,
    int? maximumNumberOfUrls,
    int? maximumNumberOfTokens,
    int? maximumNumberOfTokensPerUrl,
    bool? operatorsFallback,
    String? country,
    String? searchLanguage,
  }) async {
    final parameters = <String, String>{
      'q': query,
      if (count != null) 'count': '$count',
      if (maximumNumberOfUrls != null)
        'maximum_number_of_urls': '$maximumNumberOfUrls',
      if (maximumNumberOfTokens != null)
        'maximum_number_of_tokens': '$maximumNumberOfTokens',
      if (maximumNumberOfTokensPerUrl != null)
        'maximum_number_of_tokens_per_url': '$maximumNumberOfTokensPerUrl',
      if (operatorsFallback != null)
        'operators_fallback': operatorsFallback ? 'true' : 'false',
      if (country != null && country.isNotEmpty) 'country': country,
      if (searchLanguage != null && searchLanguage.isNotEmpty)
        'search_lang': searchLanguage,
    };
    final document = await _get('/res/v1/llm/context', parameters);
    final grounding = document['grounding'];
    final pages = <BraveContextPage>[];
    if (grounding != null) {
      if (grounding is! Map) {
        throw const ToolExecutionException(
          'Brave returned an invalid context response',
        );
      }
      final rawPages = grounding['generic'];
      if (rawPages != null) {
        if (rawPages is! List) {
          throw const ToolExecutionException(
            'Brave returned an invalid context response',
          );
        }
        final sources = document['sources'];
        final sourceTitles = <String, String>{};
        if (sources is Map) {
          sources.forEach((key, value) {
            if (key is String && value is Map) {
              final title = value['title'];
              if (title is String && title.isNotEmpty) {
                sourceTitles[key] = title;
              }
            }
          });
        }
        for (final entry in rawPages) {
          final page = _parseContextPage(entry, sourceTitles);
          if (page != null) pages.add(page);
        }
      }
    }
    return BraveContextResponse(
      pages: List<BraveContextPage>.unmodifiable(pages),
    );
  }

  BraveSearchResult? _parseSearchResult(Map<dynamic, dynamic> entry) {
    final map = Map<String, Object?>.from(entry);
    final title = map['title'];
    final url = map['url'];
    if (title is! String || url is! String || url.isEmpty) return null;
    final description = map['description'];
    final age = map['age'];
    final rawSnippets = map['extra_snippets'];
    final snippets = <String>[];
    if (rawSnippets is List) {
      for (final snippet in rawSnippets) {
        if (snippet is String) snippets.add(snippet);
      }
    }
    return BraveSearchResult(
      title: title,
      url: url,
      description: description is String ? description : null,
      age: age is String ? age : null,
      extraSnippets: List<String>.unmodifiable(snippets),
    );
  }

  BraveContextPage? _parseContextPage(
    Object? entry,
    Map<String, String> sourceTitles,
  ) {
    if (entry is! Map) return null;
    final map = Map<String, Object?>.from(entry);
    final url = map['url'];
    if (url is! String || url.isEmpty) return null;
    final rawTitle = map['title'];
    final title = rawTitle is String && rawTitle.isNotEmpty
        ? rawTitle
        : sourceTitles[url] ?? url;
    final rawSnippets = map['snippets'];
    final snippets = <String>[];
    if (rawSnippets is List) {
      for (final snippet in rawSnippets) {
        if (snippet is String) snippets.add(snippet);
      }
    }
    return BraveContextPage(
      url: url,
      title: title,
      snippets: List<String>.unmodifiable(snippets),
    );
  }

  Future<Map<String, Object?>> _get(
    String path,
    Map<String, String> parameters,
  ) async {
    final apiKey = _secrets.lookup(SecretNames.braveApiKey);
    if (apiKey == null || apiKey.trim().isEmpty) {
      throw const ToolExecutionException(
        'BRAVE_API_KEY is not configured; the built-in web tools are '
        'unavailable',
      );
    }
    final uri = _baseUri.resolve(path).replace(queryParameters: parameters);
    final HttpTransportResponse response;
    try {
      response = await _httpClient.send(
        HttpTransportRequest(
          method: 'GET',
          url: uri,
          headers: <String, String>{
            'Accept': 'application/json',
            'X-Subscription-Token': apiKey.trim(),
          },
        ),
        timeout: _timeout,
      );
    } on HttpTransportException catch (error) {
      // The transport message is deliberately generic and secret-free.
      throw ToolExecutionException(error.message);
    }
    Object? decoded;
    if (response.body.isNotEmpty) {
      try {
        decoded = jsonDecode(response.body);
      } on FormatException {
        decoded = null;
      }
    }
    if (response.statusCode != 200) {
      throw ToolExecutionException(_errorMessage(response.statusCode, decoded));
    }
    if (decoded is! Map) {
      throw const ToolExecutionException(
        'Brave returned an invalid JSON response',
      );
    }
    return Map<String, Object?>.from(decoded);
  }

  String _errorMessage(int statusCode, Object? decoded) {
    String? code;
    if (decoded is Map) {
      final error = decoded['error'];
      if (error is Map) {
        final rawCode = error['code'];
        if (rawCode is String && rawCode.isNotEmpty) code = rawCode;
      }
    }
    final suffix = code == null ? '' : ' ($code)';
    return 'Brave request failed with HTTP $statusCode$suffix';
  }
}
