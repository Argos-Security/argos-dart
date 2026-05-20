import 'package:test/test.dart';
import 'package:argos_sdk/src/domain/validation/metadata_validator.dart';
import 'package:argos_sdk/src/domain/errors/errors.dart';

void main() {
  group('validateMetadata', () {
    test('passes valid minimal metadata', () {
      expect(
        () => validateMetadata({'externalID': 'user-123'}),
        returnsNormally,
      );
    });

    test('throws when externalID is missing', () {
      expect(
        () => validateMetadata({}),
        throwsA(isA<ArgosValidationError>()),
      );
    });

    test('throws when externalID is empty string', () {
      expect(
        () => validateMetadata({'externalID': ''}),
        throwsA(isA<ArgosValidationError>()),
      );
    });

    test('throws when externalID exceeds 512 chars', () {
      expect(
        () => validateMetadata({'externalID': 'a' * 513}),
        throwsA(isA<ArgosValidationError>()),
      );
    });

    test('accepts external_id as alias for externalID', () {
      expect(
        () => validateMetadata({'external_id': 'user-abc'}),
        returnsNormally,
      );
    });

    test('throws when env_id is not a valid UUID', () {
      expect(
        () => validateMetadata({'externalID': 'u', 'env_id': 'not-a-uuid'}),
        throwsA(isA<ArgosValidationError>()),
      );
    });

    test('passes valid UUID env_id', () {
      expect(
        () => validateMetadata({
          'externalID': 'u',
          'env_id': '550e8400-e29b-41d4-a716-446655440000',
        }),
        returnsNormally,
      );
    });

    test('throws on invalid client_ip', () {
      expect(
        () => validateMetadata({'externalID': 'u', 'client_ip': '999.0.0.1'}),
        throwsA(isA<ArgosValidationError>()),
      );
    });

    test('passes valid IPv4', () {
      expect(
        () => validateMetadata({'externalID': 'u', 'client_ip': '192.168.1.1'}),
        returnsNormally,
      );
    });

    test('passes valid IPv6', () {
      expect(
        () => validateMetadata({'externalID': 'u', 'client_ip': '::1'}),
        returnsNormally,
      );
    });

    test('throws when userAgent exceeds 1024 chars', () {
      expect(
        () => validateMetadata({'externalID': 'u', 'userAgent': 'x' * 1025}),
        throwsA(isA<ArgosValidationError>()),
      );
    });

    test('throws when sessionID exceeds 256 chars', () {
      expect(
        () => validateMetadata({'externalID': 'u', 'sessionID': 's' * 257}),
        throwsA(isA<ArgosValidationError>()),
      );
    });
  });
}
