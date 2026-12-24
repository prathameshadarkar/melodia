import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

/// Where the microphone permission stands.
enum MicPermission {
  granted,

  /// Not allowed, but the system will still show its dialog when asked.
  denied,

  /// Not allowed, and the system will no longer ask: it can only be changed
  /// in the system settings.
  permanentlyDenied,
}

/// The app's doorway to system permissions, so screens never call the
/// permission plugin directly and tests can swap in a fake.
abstract class PermissionGateway {
  /// The current state, without showing anything. On Android this reports
  /// [MicPermission.denied] for a blocked permission too: only
  /// [requestMicrophone] can tell the two apart.
  Future<MicPermission> microphoneStatus();

  /// Shows the system dialog if it still can, and returns the outcome.
  Future<MicPermission> requestMicrophone();

  /// Opens Melodia's page in the system settings. False if it could not.
  Future<bool> openSettings();
}

/// [PermissionGateway] on the permission_handler plugin.
class DevicePermissionGateway implements PermissionGateway {
  const DevicePermissionGateway();

  @override
  Future<MicPermission> microphoneStatus() async => _map(await Permission.microphone.status);

  @override
  Future<MicPermission> requestMicrophone() async => _map(await Permission.microphone.request());

  @override
  Future<bool> openSettings() => openAppSettings();

  static MicPermission _map(PermissionStatus status) => switch (status) {
    PermissionStatus.granted ||
    PermissionStatus.limited ||
    PermissionStatus.provisional => MicPermission.granted,
    PermissionStatus.denied => MicPermission.denied,
    // "Restricted" (parental controls) can't be changed from a dialog either.
    PermissionStatus.permanentlyDenied ||
    PermissionStatus.restricted => MicPermission.permanentlyDenied,
  };
}

final permissionGatewayProvider = Provider<PermissionGateway>(
  (ref) => const DevicePermissionGateway(),
);
