class ArgosError implements Exception {
  final String message;
  const ArgosError(this.message);

  @override
  String toString() => 'ArgosError: $message';
}

class ArgosHttpError extends ArgosError {
  final int statusCode;
  final String body;

  ArgosHttpError(super.message, this.statusCode, this.body);

  @override
  String toString() => 'ArgosHttpError($statusCode): $message';
}

class ArgosAuthenticationError extends ArgosHttpError {
  ArgosAuthenticationError(super.message, super.statusCode, super.body);
}

class ArgosRateLimitError extends ArgosHttpError {
  final Duration? retryAfter;

  ArgosRateLimitError(super.message, super.statusCode, super.body, this.retryAfter);
}

class ArgosServerError extends ArgosHttpError {
  ArgosServerError(super.message, super.statusCode, super.body);
}

class ArgosCircuitOpenError extends ArgosError {
  const ArgosCircuitOpenError(super.message);
}

class ArgosTimeoutError extends ArgosError {
  const ArgosTimeoutError(super.message);
}

class ArgosValidationError extends ArgosError {
  const ArgosValidationError(super.message);
}
