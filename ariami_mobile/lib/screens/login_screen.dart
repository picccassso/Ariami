import 'package:flutter/material.dart';
import '../models/api_models.dart';
import '../models/server_info.dart';
import '../services/api/api_client.dart';
import '../services/api/connection_service.dart';
import '../utils/constants.dart';
import '../utils/responsive.dart';
import '../utils/server_disconnect.dart';
import 'auth_form_scaffold.dart';

class LoginScreen extends StatelessWidget {
  final ServerInfo serverInfo;

  const LoginScreen({super.key, required this.serverInfo});

  Future<AuthSubmitResult> _attemptLogin(
    BuildContext context,
    String username,
    String password,
    void Function(bool) setLoading, {
    bool takeover = false,
  }) async {
    try {
      await ConnectionService().login(
        username: username,
        password: password,
        serverInfo: serverInfo,
        allowOtherDeviceTakeover: takeover,
      );
      return (succeeded: true, error: null);
    } on ApiException catch (e) {
      if (e.code == ApiErrorCodes.alreadyLoggedInOtherDevice && !takeover) {
        setLoading(false);
        if (!context.mounted) return (succeeded: false, error: null);
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Already signed in elsewhere'),
            content: const Text(
              'This account is signed in on another device. You can continue '
              'and sign in here, which will sign the other device out.\n\n'
              'Your playlists, listening stats and other on-device data stay on '
              'that device — they won\'t move over automatically. If you want '
              'them here, export your data on the other device first, then '
              'import it after signing in.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign in here')),
            ],
          ),
        );
        if (confirmed == true && context.mounted) {
          setLoading(true);
          return _attemptLogin(context, username, password, setLoading, takeover: true);
        }
        return (succeeded: false, error: null);
      }
      return (
        succeeded: false,
        error: e.code == ApiErrorCodes.invalidCredentials
            ? 'Invalid username or password'
            : e.message,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isKeyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return AuthCredentialsScreen(
      serverInfo: serverInfo,
      icon: Icons.account_circle_rounded,
      title: 'Welcome Back',
      subtitle: 'Signing in to ${serverInfo.name}',
      submitLabel: 'Sign In',
      usernameValidator: (v) => v == null || v.trim().isEmpty ? 'Please enter your username' : null,
      passwordValidator: (v) => v == null || v.isEmpty ? 'Please enter your password' : null,
      onSubmit: _attemptLogin,
      footer: Builder(
        builder: (ctx) => serverInfo.canRegister
            ? authSwitchPrompt(
                ctx,
                prompt: "Don't have an account? ",
                actionLabel: 'Create Account',
                route: '/auth/register',
                serverInfo: serverInfo,
              )
            : Text(
                'Registration is closed for this server. Scan the owner QR code or ask the server owner for an account.',
                textAlign: TextAlign.center,
                style: TextStyle(color: ctx.colors.textSecondary),
              ),
      ),
      bottomBarBuilder: (ctx, isLoading) => isKeyboardOpen
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: kSetupContentMaxWidth),
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: isLoading ? null : () => showDisconnectServerDialog(ctx),
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text('Disconnect Server'),
                    style: disconnectServerButtonStyle(),
                  ),
                ),
              ),
            ),
    );
  }
}
