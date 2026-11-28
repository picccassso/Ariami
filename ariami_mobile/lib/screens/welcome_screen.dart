import 'package:flutter/material.dart';
import '../utils/constants.dart';
import '../utils/responsive.dart';
import '../widgets/common/setup_dark_theme.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SetupDarkTheme(builder: _buildScreen);
  }

  Widget _buildScreen(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: OrientationBuilder(
          builder: (context, orientation) {
            final compact = orientation == Orientation.landscape;
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                    horizontal: 32.0, vertical: 24.0),
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: kSetupContentMaxWidth),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.music_note_rounded,
                        size: compact ? 56 : 72,
                        color: colors.textPrimary,
                      ),
                      SizedBox(height: compact ? 20 : 28),
                      Text(
                        'Ariami',
                        style: AppTheme.display(44, color: colors.textPrimary),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Stream your music anywhere',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(color: colors.textSecondary),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: compact ? 20 : 32),
                      Text(
                        'Secure, private streaming from your desktop to your mobile device.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colors.textSecondary,
                              height: 1.5,
                            ),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: compact ? 28 : 44),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.pushNamed(context, '/setup/tailscale');
                          },
                          child: const Text('Connect to Desktop'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
