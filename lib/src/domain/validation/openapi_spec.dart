import 'dart:convert';

/// One parsed path entry from the OpenAPI document.
class CompiledPath {
  final String template;
  final RegExp regex;
  final Map<String, dynamic> operations;
  const CompiledPath(this.template, this.regex, this.operations);
}

/// Parsed, ready-to-use OpenAPI document. Built once via [OpenApiSpec.parse]
/// from the raw envelope returned by the gateway, then consumed by the pure
/// [OpenApiValidator].
class OpenApiSpec {
  final List<CompiledPath> paths;
  const OpenApiSpec(this.paths);

  /// Parse a raw OpenAPI document (JSON string). Returns `null` when the
  /// document is empty or malformed; callers should treat the validator
  /// as inactive in that case.
  static OpenApiSpec? parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final dynamic doc;
    try {
      doc = jsonDecode(raw);
    } catch (_) {
      return null;
    }
    if (doc is! Map) return null;

    final pathsMap = doc['paths'];
    if (pathsMap is! Map) return const OpenApiSpec(<CompiledPath>[]);

    final paths = <CompiledPath>[];
    pathsMap.forEach((template, item) {
      if (item is! Map) return;
      paths.add(CompiledPath(
        template as String,
        _templateToRegex(template),
        item.cast<String, dynamic>(),
      ));
    });
    return OpenApiSpec(paths);
  }

  static RegExp _templateToRegex(String template) =>
      RegExp('^${template.replaceAllMapped(RegExp(r'\{([^}]+)\}'), (_) => '([^/]+)')}\$');
}
