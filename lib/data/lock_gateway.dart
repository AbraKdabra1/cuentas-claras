import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

/// Resultado de pedir la huella o el bloqueo del teléfono (CLAUDE.md §5r).
enum LockResult {
  /// Se desbloqueó.
  success,

  /// Canceló, falló o el sistema cerró el diálogo: se puede reintentar.
  canceled,

  /// El teléfono no tiene huella ni PIN, patrón o contraseña.
  notAvailable,

  /// Otro error.
  error,
}

/// Bloqueo con la huella o el bloqueo del teléfono. Las pruebas usan un
/// doble; la app usa [LocalAuthGateway].
abstract class LockGateway {
  /// ¿El teléfono tiene huella o un bloqueo de pantalla con el que pedirlo?
  Future<bool> isSupported();

  /// Muestra el diálogo del sistema: huella y, si falla, el PIN, patrón o
  /// contraseña del teléfono.
  Future<LockResult> authenticate(String reason);
}

/// `local_auth`: usa el BiometricPrompt de Android (AndroidX), sin servicios
/// de Google.
class LocalAuthGateway implements LockGateway {
  LocalAuthGateway();

  final _auth = LocalAuthentication();

  @override
  Future<bool> isSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<LockResult> authenticate(String reason) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        authMessages: const [
          AndroidAuthMessages(
            signInTitle: 'Cuentas Claras',
            signInHint: 'Usa tu huella',
            cancelButton: 'Cancelar',
          ),
        ],
      );
      return ok ? LockResult.success : LockResult.canceled;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noBiometricHardware => LockResult.notAvailable,
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.timeout ||
        LocalAuthExceptionCode.authInProgress => LockResult.canceled,
        _ => LockResult.error,
      };
    } catch (_) {
      return LockResult.error;
    }
  }
}
