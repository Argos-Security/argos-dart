enum RetryStrategy { none, linear, exponential }

class ArgosConfig {
  final String apiKey;
  final String baseUrl;
  String? environmentId;

  final Duration timeout;
  final int maxRetries;

  final int circuitBreakerThreshold;
  final Duration circuitBreakerTimeout;

  final int queueSize;
  final Duration flushInterval;

  final Duration blocklistCacheTtl;
  final bool autoBlockOnBlock;

  final RetryStrategy retryStrategy;
  final Duration retryBaseDelay;
  final Duration retryMaxDelay;
  final bool retryJitter;

  final Duration specCacheTtl;

  ArgosConfig({
    required this.apiKey,
    this.baseUrl = 'https://api.argossecops.com',
    this.environmentId,
    this.timeout = const Duration(seconds: 30),
    this.maxRetries = 3,
    this.circuitBreakerThreshold = 5,
    this.circuitBreakerTimeout = const Duration(seconds: 60),
    this.queueSize = 1000,
    this.flushInterval = const Duration(seconds: 5),
    this.blocklistCacheTtl = const Duration(seconds: 60),
    this.autoBlockOnBlock = false,
    this.retryStrategy = RetryStrategy.exponential,
    this.retryBaseDelay = const Duration(milliseconds: 500),
    this.retryMaxDelay = const Duration(seconds: 30),
    this.retryJitter = true,
    this.specCacheTtl = const Duration(hours: 1),
  });
}
