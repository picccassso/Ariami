import 'package:ariami_core/services/license/license_key_activator.dart';
import '../api/api_client.dart';
import '../api/connection_service.dart';

class TvLicenseService {
  static const _product = 'tv';
  static const _productLabel = 'Ariami TV';

  TvLicenseService({
    LicenseKeyActivator? activator,
    ApiClient? Function()? apiClientProvider,
    Future<String?> Function()? deviceNameProvider,
  })  : _activator = activator ?? LicenseKeyActivator(),
        _apiClientProvider =
            apiClientProvider ?? (() => ConnectionService().apiClient),
        _deviceNameProvider = deviceNameProvider ??
            (() => ConnectionService().getCurrentDeviceName());

  final LicenseKeyActivator _activator;
  final ApiClient? Function() _apiClientProvider;
  final Future<String?> Function() _deviceNameProvider;

  bool get hasServerConnection => _apiClientProvider() != null;

  Future<String?> activateKey(String rawKey) async {
    final apiClient = _apiClientProvider();
    if (apiClient == null) {
      return 'Connect to your Ariami server first — the license is stored '
          'there for your TV to find.';
    }

    String? deviceName;
    try {
      deviceName = await _deviceNameProvider();
    } catch (_) {}

    final trimmedName = deviceName?.trim() ?? '';
    final result = await _activator.activate(
      licenseKey: rawKey,
      product: _product,
      deviceName: trimmedName.isEmpty ? 'Ariami Mobile' : trimmedName,
    );
    if (result is LicenseKeyActivationFailure) {
      return result.message(_productLabel);
    }

    try {
      await apiClient
          .putLicenseFile((result as LicenseKeyActivationSuccess).licenseFile);
    } on ApiException catch (e) {
      return e.code == 'FORBIDDEN_ADMIN'
          ? 'The key was accepted, but only the server owner\'s account '
              'can store the license. Sign in as the owner and try again.'
          : 'The key was accepted, but the license couldn\'t be stored on '
              'your server. Check the connection and try again.';
    }
    return null;
  }
}
