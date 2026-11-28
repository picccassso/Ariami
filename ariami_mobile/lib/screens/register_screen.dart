import 'package:flutter/material.dart';
import 'package:ariami_core/models/credential_policy.dart';
import '../models/api_models.dart';
import '../models/server_info.dart';
import '../services/api/api_client.dart';
import '../services/api/connection_service.dart';
import '../utils/constants.dart';
import '../utils/responsive.dart';
import '../utils/setup_error_messages.dart';
import '../widgets/common/auth_card.dart';
import '../widgets/common/setup_dark_theme.dart';

class RegisterScreen extends StatefulWidget {
  final ServerInfo serverInfo;

  const RegisterScreen({super.key, required this.serverInfo});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  String? _errorMessage;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleRegister() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await ConnectionService().register(
        username: _usernameController.text.trim(),
        password: _passwordController.text,
        serverInfo: widget.serverInfo,
      );

      if (!mounted) return;

      Navigator.pushNamedAndRemoveUntil(context, '/main', (route) => false);
    } on ApiException catch (e) {
      setState(() {
        if (e.code == ApiErrorCodes.userExists) {
          _errorMessage = 'Username already taken';
        } else if (_isRegistrationClosed(e)) {
          _errorMessage =
              'That invite code is invalid or expired. Ask the server owner for '
              'a fresh code (or QR) and try again.';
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

  bool _isRegistrationClosed(ApiException error) {
    final code = error.code.toUpperCase();
    if (code == 'REGISTRATION_CLOSED' ||
        code == 'REGISTRATION_DISABLED' ||
        code == 'PUBLIC_REGISTRATION_DISABLED') {
      return true;
    }

    final message = error.message.toLowerCase();
    return message.contains('registration') &&
        (message.contains('closed') ||
            message.contains('disabled') ||
            message.contains('not accepting'));
  }

  @override
  Widget build(BuildContext context) {
    return SetupDarkTheme(
      builder: (context) {
        final colors = context.colors;
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: AuthCard(
              maxWidth: kSetupContentMaxWidth,
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const AuthBadge(icon: Icons.person_add_rounded),
                    const SizedBox(height: 20),
                    Text(
                      'Create Account',
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .headlineMedium
                          ?.copyWith(color: colors.textPrimary),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Register on ${widget.serverInfo.name}',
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
                      style: TextStyle(color: colors.textPrimary, fontSize: 15),
                      decoration: const InputDecoration(
                        labelText: 'Username',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Please enter a username';
                        }
                        if (value.trim().length <
                            CredentialPolicy.minUsernameLength) {
                          return 'Username must be at least ${CredentialPolicy.minUsernameLength} characters';
                        }
                        if (!RegExp(r'^[a-zA-Z0-9_]+$')
                            .hasMatch(value.trim())) {
                          return 'Username can only contain letters, numbers, and underscores';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _passwordController,
                      style: TextStyle(color: colors.textPrimary, fontSize: 15),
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
                      textInputAction: TextInputAction.next,
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Please enter a password';
                        }
                        if (value.length < CredentialPolicy.minPasswordLength) {
                          return 'Password must be at least ${CredentialPolicy.minPasswordLength} characters';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _confirmPasswordController,
                      style: TextStyle(color: colors.textPrimary, fontSize: 15),
                      decoration: InputDecoration(
                        labelText: 'Confirm Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureConfirmPassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () {
                            setState(() {
                              _obscureConfirmPassword =
                                  !_obscureConfirmPassword;
                            });
                          },
                        ),
                      ),
                      obscureText: _obscureConfirmPassword,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _handleRegister(),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Please confirm your password';
                        }
                        if (value != _passwordController.text) {
                          return 'Passwords do not match';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _handleRegister,
                        child: _isLoading
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color:
                                      Theme.of(context).colorScheme.onPrimary,
                                ),
                              )
                            : const Text('Create Account'),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Already have an account? ',
                          style: TextStyle(color: colors.textSecondary),
                        ),
                        TextButton(
                          onPressed: () {
                            Navigator.pushReplacementNamed(
                              context,
                              '/auth/login',
                              arguments: widget.serverInfo,
                            );
                          },
                          child: const Text('Sign In'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
