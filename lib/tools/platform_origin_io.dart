/// Native platform: no Web origin and therefore no same-origin MCP preset.
library;

/// Native builds do not preset an MCP server.
Uri? get defaultWebOrigin => null;
