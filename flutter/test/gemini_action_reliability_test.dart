import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/gemini/services/gemini_live_service.dart';

void main() {
  final svc = GeminiLiveService.instance;

  group('classification', () {
    test('click dispatched but UI unchanged is NOT verified', () {
      expect(GeminiLiveService.isStateChangingTool('click'), isTrue);
      expect(
          GeminiLiveService.isUnverifiedResult(
              'Sent, effect not verified: clicked'),
          isTrue);
      expect(GeminiLiveService.isVerifiedResult('Sent, effect not verified'),
          isFalse);
      expect(
          GeminiLiveService.classifyToolResult(
              'click', 'Sent, effect not verified'),
          'unverified');
    });

    test('click succeeds and expected UI change observed', () {
      expect(
          GeminiLiveService.isVerifiedResult('state changed; verified'),
          isTrue);
      expect(GeminiLiveService.classifyToolResult('click', 'verified'),
          'verified');
    });

    test('unknown / unverifiable are not success', () {
      expect(GeminiLiveService.isUnverifiedResult('unknown'), isTrue);
      expect(GeminiLiveService.isUnverifiedResult('unverifiable'), isTrue);
      expect(GeminiLiveService.isUnverifiedResult('"effect":"unverifiable"'),
          isTrue);
      expect(GeminiLiveService.isVerifiedResult('unknown'), isFalse);
    });

    test('tool returns refused or isError', () {
      expect(GeminiLiveService.isErrorResult('ERROR: x'), isTrue);
      expect(GeminiLiveService.isErrorResult('"status":"refused"'), isTrue);
      expect(GeminiLiveService.isErrorResult('refused'), isTrue);
      expect(GeminiLiveService.isErrorResult('CONFIRMATION_REQUIRED'),
          isFalse); // CONFIRMATION_REQUIRED is confirmation, not recovery-failure
      expect(GeminiLiveService.classifyToolResult('click', 'ERROR: x'),
          'failed');
    });
  });

  group('verification policy', () {
    test('state-changing + unverified requires verification, read-only does not',
        () {
      final r = svc.applyVerificationAndRecoveryPolicy(
          'click', 'Sent, effect not verified');
      expect(r, contains('VERIFICATION_REQUIRED'));

      final ro = svc.applyVerificationAndRecoveryPolicy(
          'get_window_state', 'window has 10 elements');
      expect(ro, isNot(contains('VERIFICATION_REQUIRED')));
      expect(GeminiLiveService.isReadOnlyTool('get_window_state'), isTrue);
    });

    test('browser action returns application effect unverified', () {
      final r = svc.applyVerificationAndRecoveryPolicy(
          'browser_click', 'application effect not verified');
      expect(r, contains('VERIFICATION_REQUIRED'));
      expect(GeminiLiveService.isUnverifiedResult('application effect not verified'),
          isTrue);
    });

    test('read-only observation succeeds', () {
      expect(GeminiLiveService.isReadOnlyTool('get_browser_state'), isTrue);
      final r = svc.applyVerificationAndRecoveryPolicy(
          'get_browser_state', 'semantic snapshot');
      expect(r, 'semantic snapshot');
    });
  });

  group('bounded recovery', () {
    test('stale element token triggers re-observe, not blind repeat', () {
      expect(GeminiLiveService.isStaleResult('stale_element_token'), isTrue);
      final r = svc.applyVerificationAndRecoveryPolicy(
          'click', 'ERROR: stale_element_token s1:5 no longer valid');
      expect(r, contains('RECOVERY_REQUIRED'));
      expect(r, contains('Re-observe'));
      expect(r.toLowerCase(), contains('not blindly repeat'));
    });

    test('target blocked by an overlay triggers recovery', () {
      expect(GeminiLiveService.isStaleResult('browser_input_trust_unavailable'),
          isTrue);
      expect(GeminiLiveService.isStaleResult('another element covers it'),
          isTrue);
      final r = svc.applyVerificationAndRecoveryPolicy(
          'browser_click', 'refused browser_input_trust_unavailable');
      expect(r, contains('RECOVERY_REQUIRED'));
    });

    test('recovery is bounded and honest when it cannot verify', () {
      // reset accumulated state on the shared singleton
      svc.applyVerificationAndRecoveryPolicy('get_window_state', 'ok');
      var r = svc.applyVerificationAndRecoveryPolicy(
          'click', 'ERROR: stale_element_token');
      expect(r, contains('RECOVERY_REQUIRED'));
      r = svc.applyVerificationAndRecoveryPolicy(
          'click', 'ERROR: stale_element_token');
      expect(r, contains('RECOVERY_REQUIRED'));
      r = svc.applyVerificationAndRecoveryPolicy(
          'click', 'ERROR: stale_element_token');
      expect(r, contains('RECOVERY_EXHAUSTED'));
      expect(r.toLowerCase(), contains('honestly'));
    });

    test('agent receives incomplete / interrupted tool execution', () {
      expect(GeminiLiveService.isUnverifiedResult('unknown'), isTrue);
      expect(GeminiLiveService.isVerifiedResult('unknown'), isFalse);
    });

    test('recovery can reach verified success after re-observation', () {
      svc.applyVerificationAndRecoveryPolicy('click', 'ERROR: stale_element_token');
      // fresh read-only re-observation succeeds...
      final obs = svc.applyVerificationAndRecoveryPolicy(
          'get_window_state', 'fresh snapshot s00000002');
      expect(obs, isNot(contains('RECOVERY')));
      // ...then a verified state-changing action
      final ok = svc.applyVerificationAndRecoveryPolicy(
          'click', 'state changed verified');
      expect(ok, isNot(contains('RECOVERY_EXHAUSTED')));
    });
  });
}
