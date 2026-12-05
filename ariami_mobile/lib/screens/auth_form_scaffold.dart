import 'package:flutter/material.dart';
import '../models/server_info.dart';
import '../services/api/api_client.dart';
import '../utils/constants.dart';
import '../utils/responsive.dart';
import '../utils/setup_error_messages.dart';
import '../widgets/common/auth_card.dart';
import '../widgets/common/setup_dark_theme.dart';

typedef AuthSubmitResult = ({bool succeeded, String? error});

class AuthCredentialsScreen extends StatefulWidget {
  const AuthCredentialsScreen({
    super.key,
    required this.serverInfo,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.submitLabel,
    required this.usernameValidator,
    required this.passwordValidator,
    required this.onSubmit,
    required this.footer,
    this.confirmPassword = false,
    this.bottomBarBuilder,
  });

  final ServerInfo serverInfo;
  final IconData icon;
  final String title, subtitle, submitLabel;
  final FormFieldValidator<String> usernameValidator, passwordValidator;
  final Future<AuthSubmitResult> Function(
    BuildContext context,
    String username,
    String password,
    void Function(bool loading) setLoading,
  ) onSubmit;
  final Widget footer;
  final bool confirmPassword;
  final Widget? Function(BuildContext context, bool isLoading)? bottomBarBuilder;

  @override
  State<AuthCredentialsScreen> createState() => _AuthCredentialsScreenState();
}

class _AuthCredentialsScreenState extends State<AuthCredentialsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _isLoading = false, _obscurePw = true, _obscureConfirm = true;
  String? _errorMessage;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final result = await widget.onSubmit(
        context,
        _username.text.trim(),
        _password.text,
        (v) => mounted ? setState(() => _isLoading = v) : null,
      );
      if (!mounted) return;
      if (result.succeeded) {
        Navigator.pushNamedAndRemoveUntil(context, '/main', (_) => false);
      } else if (result.error != null) {
        setState(() => _errorMessage = result.error);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = describeSetupConnectError(e, address: widget.serverInfo.name));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _pwField(
    Color textColor,
    TextEditingController ctrl,
    String label,
    bool obscure,
    VoidCallback toggle,
    bool submits,
    FormFieldValidator<String> validator,
  ) =>
      TextFormField(
        controller: ctrl,
        style: TextStyle(color: textColor, fontSize: 15),
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.lock_outline),
          suffixIcon: IconButton(
            icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            onPressed: toggle,
          ),
        ),
        obscureText: obscure,
        textInputAction: submits ? TextInputAction.done : TextInputAction.next,
        onFieldSubmitted: submits ? (_) => _submit() : null,
        validator: validator,
      );

  @override
  Widget build(BuildContext context) => SetupDarkTheme(
        builder: (context) {
          final colors = context.colors;
          final textTheme = Theme.of(context).textTheme;
          final bottomBar = widget.bottomBarBuilder?.call(context, _isLoading);

          final card = AuthCard(
            maxWidth: kSetupContentMaxWidth,
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AuthBadge(icon: widget.icon),
                  const SizedBox(height: 20),
                  Text(widget.title, textAlign: TextAlign.center, style: textTheme.headlineMedium?.copyWith(color: colors.textPrimary)),
                  const SizedBox(height: 6),
                  Text(widget.subtitle, textAlign: TextAlign.center, style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary)),
                  const SizedBox(height: 24),
                  if (_errorMessage != null) AuthErrorBanner(message: _errorMessage!),
                  TextFormField(
                    controller: _username,
                    style: TextStyle(color: colors.textPrimary, fontSize: 15),
                    decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.person_outline)),
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    validator: widget.usernameValidator,
                  ),
                  const SizedBox(height: 14),
                  _pwField(colors.textPrimary, _password, 'Password', _obscurePw, () => setState(() => _obscurePw = !_obscurePw), !widget.confirmPassword, widget.passwordValidator),
                  if (widget.confirmPassword) ...[
                    const SizedBox(height: 14),
                    _pwField(colors.textPrimary, _confirm, 'Confirm Password', _obscureConfirm, () => setState(() => _obscureConfirm = !_obscureConfirm), true, (v) {
                      if (v == null || v.isEmpty) return 'Please confirm your password';
                      return v != _password.text ? 'Passwords do not match' : null;
                    }),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _submit,
                      child: _isLoading
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.onPrimary),
                            )
                          : Text(widget.submitLabel),
                    ),
                  ),
                  const SizedBox(height: 16),
                  widget.footer,
                ],
              ),
            ),
          );

          return Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(child: bottomBar == null ? card : Column(children: [Expanded(child: card), bottomBar])),
          );
        },
      );
}

Widget authSwitchPrompt(
  BuildContext context, {
  required String prompt,
  required String actionLabel,
  required String route,
  required ServerInfo serverInfo,
}) =>
    Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(prompt, style: TextStyle(color: context.colors.textSecondary)),
        TextButton(
          onPressed: () => Navigator.pushReplacementNamed(context, route, arguments: serverInfo),
          child: Text(actionLabel),
        ),
      ],
    );
