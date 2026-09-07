import 'package:local_auth/local_auth.dart';

/// Phone lock screen for Recently deleted. Does **not** unlock the vault.
class BiometricGate {
  BiometricGate._();

  static final _auth = LocalAuthentication();

  static Future<bool> confirm({required String reason}) async {
    try {
      final supported = await _auth.isDeviceSupported();
      if (!supported) return false;
      final bio = await _auth.canCheckBiometrics;
      return await _auth.authenticate(
        localizedReason: reason,
        options: AuthenticationOptions(
          biometricOnly: bio,
          stickyAuth: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }
}
