/// Web platform capability: Brave built-ins are absent.
///
/// The Brave Search API sends no CORS headers, so the built-ins are not
/// registered on Web. Web search/fetch are provided by the same-origin MCP
/// server preset (step 4c); no call-time error path exists.
library;

/// Web builds do not register the Brave built-ins.
bool get braveBuiltinsEnabled => false;
