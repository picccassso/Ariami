import 'package:ariami_core/models/credential_policy.dart';
import 'package:flutter/material.dart';
import '../models/api_models.dart';
import '../models/server_info.dart';
import '../services/api/api_client.dart';
import '../services/api/connection_service.dart';
import 'auth_form_scaffold.dart';

class RegisterScreen extends StatelessWidget {
  final ServerInfo serverInfo;

  const RegisterScreen({super.key, required this.serverInfo});

  bool _isRegistrationClosed(ApiException e) {
    final code = e.code.toUpperCase();
    if (code == 'REGISTRATION_CLOSED' ||
        code == 'REGISTRATION_DISABLED' ||
        code == 'PUBLIC_REGISTRATION_DISABLED') {
      return true;
    }
    final msg = e.message.toLowerCase();
    return msg.contains('registration') &&
        (msg.contains('closed') || msg.contains('disabled') || msg.contains('not accepting'));
  }

  @override
  Widget build(BuildContext context) => AuthCredentialsScreen(
        serverInfo: serverInfo,
        icon: Icons.person_add_rounded,
        title: 'Create Account',
        subtitle: 'Register on ${serverInfo.name}',
        submitLabel: 'Create Account',
        confirmPassword: true,
        usernameValidator: (v) {
          final t = v?.trim() ?? '';
          if (t.isEmpty) return 'Please enter a username';
          if (t.length < CredentialPolicy.minUsernameLength) {
            return 'Username must be at least ${CredentialPolicy.minUsernameLength} characters';
          }
          if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(t)) {
            return 'Username can only contain letters, numbers, and underscores';
          }
          return null;
        },
        passwordValidator: (v) {
          if (v == null || v.isEmpty) return 'Please enter a password';
          if (v.length < CredentialPolicy.minPasswordLength) {
            return 'Password must be at least ${CredentialPolicy.minPasswordLength} characters';
          }
          return null;
        },
        onSubmit: (_, username, password, __) async {
          try {
            await ConnectionService().register(
              username: username,
              password: password,
              serverInfo: serverInfo,
            );
            return (succeeded: true, error: null);
          } on ApiException catch (e) {
            if (e.code == ApiErrorCodes.userExists) {
              return (succeeded: false, error: 'Username already taken');
            }
            if (_isRegistrationClosed(e)) {
              return (
                succeeded: false,
                error: 'That invite code is invalid or expired. Ask the server owner for '
                    'a fresh code (or QR) and try again.',
              );
            }
            return (succeeded: false, error: e.message);
          }
        },
        footer: Builder(
          builder: (ctx) => authSwitchPrompt(
            ctx,
            prompt: 'Already have an account? ',
            actionLabel: 'Sign In',
            route: '/auth/login',
            serverInfo: serverInfo,
          ),
        ),
      );
}
