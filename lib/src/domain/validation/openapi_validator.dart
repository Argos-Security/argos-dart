import 'dart:convert';

import 'openapi_spec.dart';
import 'spec_validation_result.dart';
import 'spec_validation_violation.dart';

/// Pure validator: given a parsed [OpenApiSpec] and a request
/// (method/path/body), produce a [SdkValidationResult]. No I/O, no caching.
class OpenApiValidator {
  static SdkValidationResult validate(
    OpenApiSpec spec,
    String method,
    String path, {
    Map<String, String> headers = const {},
    Map<String, String> query = const {},
    String? body,
  }) {
    final normalizedMethod = method.toLowerCase();

    CompiledPath? matched;
    for (final p in spec.paths) {
      if (p.regex.hasMatch(path)) {
        matched = p;
        break;
      }
    }

    if (matched == null) {
      return const SdkValidationResult(
        valid: false,
        routeMatched: false,
        violations: [
          SdkValidationViolation(
            type: 'UNKNOWN_ROUTE',
            message: 'No route matched in spec',
            severity: 80,
          ),
        ],
      );
    }

    final rawOp = matched.operations[normalizedMethod];
    final operation = rawOp is Map ? rawOp.cast<String, dynamic>() : null;
    if (operation == null) {
      return SdkValidationResult(
        valid: false,
        routeMatched: true,
        matchedPath: matched.template,
        violations: [
          SdkValidationViolation(
            type: 'UNKNOWN_ROUTE',
            message: 'Method ${method.toUpperCase()} not allowed for ${matched.template}',
            severity: 80,
          ),
        ],
      );
    }

    final violations = <SdkValidationViolation>[];

    if (_hasJsonBody(operation) && body != null && body.isNotEmpty) {
      try {
        jsonDecode(body);
      } catch (e) {
        violations.add(SdkValidationViolation(
          type: 'INVALID_BODY',
          message: 'Body is not valid JSON: $e',
          severity: 50,
        ));
      }
    }

    return SdkValidationResult(
      valid: violations.isEmpty,
      routeMatched: true,
      matchedPath: matched.template,
      violations: violations,
    );
  }

  static bool _hasJsonBody(Map<String, dynamic> operation) {
    final reqBody = operation['requestBody'];
    if (reqBody is! Map) return false;
    final content = reqBody['content'];
    return content is Map && content.containsKey('application/json');
  }
}
