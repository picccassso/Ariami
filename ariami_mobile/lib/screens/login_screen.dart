import 'package:flutter/material.dart';
import '../models/api_models.dart';
import '../models/server_info.dart';
import '../services/api/api_client.dart';
import '../services/api/connection_service.dart';
import '../utils/constants.dart';
import '../utils/responsive.dart';
import '../utils/server_disconnect.dart';
import '../utils/setup_error_messages.dart';
import '../widgets/common/auth_card.dart';
import '../widgets/common/setup_dark_theme.dart';

class LoginScreen extends StatefulWidget {
  final ServerInfo serverInfo;

  const LoginScreen({super.key, required this.serverInfo});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin({bool allowOtherDeviceTakeover = false}) async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await ConnectionService().login(
        username: _usernameController.text.trim(),
        password: _passwordController.text,
        serverInfo: widget.serverInfo,
        allowOtherDeviceTakeover: allowOtherDeviceTakeover,
      );

      if (!mounted) return;

      Navigator.pushNamedAndRemoveUntil(context, '/main', (route) => false);
    } on ApiException catch (e) {
      // The account is signed in elsewhere. Offer to take over rather than
      // dead-ending the user, then retry the login with confirmation.
      if (e.code == ApiErrorCodes.alreadyLoggedInOtherDevice &&
          !allowOtherDeviceTakeover) {
        if (mounted) {
          setState(() => _isLoading = false);
        }
        final confirmed = await _confirmOtherDeviceTakeover();
        if (confirmed == true) {
          await _handleLogin(allowOtherDeviceTakeover: true);
        }
        return;
      }

      setState(() {
        if (e.code == ApiErrorCodes.invalidCredentials) {
          _errorMessage = 'Invalid username or password';
        } else {
          _errorMessage = e.message;
        }
      });
    } catch (e) {
      setState(() {
        _errorMessage = describeSetupConnectError(
          e,
          address: widget.serverInfo.name,
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// Ask the user whether to sign out their other device and take over here.
  /// Warns that on-device data (playlists, stats) doesn't transfer between
  /// devices, so they should export it from the other device first.
  Future<bool?> _confirmOtherDeviceTakeover() {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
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
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Sign in here'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // While the keyboard is open the user is entering credentials, so the
    // bottom "Disconnect Server" button isn't needed. Hide it then instead of
    // letting the keyboard push it up over the form (it returns once the
    // keyboard is dismissed).
    final isKeyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return SetupDarkTheme(
      builder: (context) {
        final colors = context.colors;
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: AuthCard(
                    maxWidth: kSetupContentMaxWidth,
                    child: Form(
                      key: _formKey,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const AuthBadge(icon: Icons.account_circle_rounded),
                          const SizedBox(height: 20),
                          Text(
                            'Welcome Back',
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .headlineMedium
                                ?.copyWith(color: colors.textPrimary),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Signing in to ${widget.serverInfo.name}',
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: colors.textSecondary),
                          ),
                          const SizedBox(height: 24),
                          if (_errorMessage != null)
                            AuthErrorBanner(message: _errorMessage!),
                          TextFormField(
                            controller: _usernameController,
                            style: TextStyle(
                                color: colors.textPrimary, fontSize: 15),
                            decoration: const InputDecoration(
                              labelText: 'Username',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Please enter your username';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _passwordController,
                            style: TextStyle(
                                color: colors.textPrimary, fontSize: 15),
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _obscurePassword = !_obscurePassword;
                                  });
                                },
                              ),
                            ),
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _handleLogin(),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Please enter your password';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 24),
                          SizedBox(
                            height: 48,
                            child: ElevatedButton(
                              onPressed: _isLoading ? null : _handleLogin,
                              child: _isLoading
                                  ? SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onPrimary,
                                      ),
                                    )
                                  : const Text('Sign In'),
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (widget.serverInfo.canRegister)
                            Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  "Don't have an account? ",
                                  style: TextStyle(color: colors.textSecondary),
                                ),
                                TextButton(
                                  onPressed: () {
                                    Navigator.pushReplacementNamed(
                                      context,
                                      '/auth/register',
                                      arguments: widget.serverInfo,
                                    );
                                  },
                                  child: const Text('Create Account'),
                                ),
                              ],
                            )
                          else
                            Text(
                              'Registration is closed for this server. Scan the owner QR code or ask the server owner for an account.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: colors.textSecondary),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!isKeyboardOpen)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                    child: ConstrainedBox(
                      constraints:
                          const BoxConstraints(maxWidth: kSetupContentMaxWidth),
                      child: SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: _isLoading
                              ? null
                              : () => showDisconnectServerDialog(context),
                          icon: const Icon(Icons.logout_rounded, size: 18),
                          label: const Text('Disconnect Server'),
                          style: disconnectServerButtonStyle(),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
