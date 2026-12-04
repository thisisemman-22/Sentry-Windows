import '../../overview/presentation/campus_aerial_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/motion/motion.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/sentry_interactive_logo.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import 'guard_activation_dialog.dart';
import 'guard_password_reset_dialog.dart';

/// View 1: Editorial, calm sign-in experience inspired by `design_reference/index.html`.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  late final TextEditingController _usernameCtrl;
  late final TextEditingController _passwordCtrl;
  bool _obscurePassword = true;
  int _selectedPersona = 0; // 0 = Guard, 1 = Admin
  final List<DateTime> _logoTapTimestamps = [];

  @override
  void initState() {
    super.initState();
    final isMock = ref.read(appConfigProvider).isMock;
    _usernameCtrl = TextEditingController(
      text: isMock ? 'guard01@sentry.test' : '',
    );
    _passwordCtrl = TextEditingController(
      text: isMock ? 'sentry2026' : '',
    );
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _unlockDeveloperTestMode() {
    ref.read(devModeUnlockedProvider.notifier).state = true;
    ref.read(sentryScenarioProvider.notifier).enableDeveloperMockMode();
    if (_usernameCtrl.text.trim().isEmpty) {
      _selectPersona(_selectedPersona);
    }
    showSentryToast(
      context,
      'Developer Test Mode Enabled',
      tone: PillTone.ok,
    );
  }

  void _handleLogoTap() {
    final now = DateTime.now();
    _logoTapTimestamps.removeWhere(
      (t) => now.difference(t) > const Duration(seconds: 2),
    );
    _logoTapTimestamps.add(now);
    if (_logoTapTimestamps.length >= 5) {
      _logoTapTimestamps.clear();
      _unlockDeveloperTestMode();
    }
  }

  void _selectPersona(int index) {
    setState(() {
      _selectedPersona = index;
      if (index == 0) {
        _usernameCtrl.text = 'guard01@sentry.test';
        _passwordCtrl.text = 'sentry2026';
      } else {
        _usernameCtrl.text = 'admin01@sentry.test';
        _passwordCtrl.text = 'sentry2026';
      }
    });
  }

  Future<void> _submitLogin() async {
    await ref.read(authControllerProvider.notifier).signIn(
          identifier: _usernameCtrl.text,
          password: _passwordCtrl.text,
        );
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final authState = ref.watch(authControllerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final config = ref.watch(appConfigProvider);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(
          LogicalKeyboardKey.keyD,
          control: true,
          shift: true,
          alt: true,
        ): _unlockDeveloperTestMode,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: p.bg,
          body: Stack(
            children: [
              // Subtle BatStateU Crimson branded top wash & aerial campus watermark
              Positioned.fill(
                child: IgnorePointer(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Opacity(
                        opacity: p.isDark ? 0.14 : 0.08,
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: CampusAerialPainter(dark: p.isDark),
                          ),
                        ),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.0, 0.42, 1.0],
                            colors: [
                              SentryColors.crimson.withValues(
                                alpha: p.isDark ? 0.28 : 0.14,
                              ),
                              SentryColors.crimson.withValues(alpha: 0.03),
                              p.bg.withValues(alpha: 0.94),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Subtle top-right theme toggle
              Positioned(
                top: 24,
                right: 28,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (config.isMock)
                      const StatusPill(
                        label: 'Developer Test Mode',
                        tone: PillTone.neutral,
                        icon: Icons.science_outlined,
                        tooltip:
                            'Developer test mode unlocked for this session',
                      ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: themeMode == ThemeMode.dark
                          ? 'Switch to light mode'
                          : 'Switch to dark mode',
                      onPressed: () {
                        ref.read(themeModeProvider.notifier).state =
                            themeMode == ThemeMode.dark
                                ? ThemeMode.light
                                : ThemeMode.dark;
                      },
                      icon: Icon(
                        themeMode == ThemeMode.dark
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                      ),
                    ),
                  ],
                ),
              ),

              // Centered vertical stack: SENTRY branding up top, sign-in card below
              Center(
                child: SingleChildScrollView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildVerticalBrandHeader(context),
                        const SizedBox(height: 22),
                        _buildFormCard(context, authState, config.isMock),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVerticalBrandHeader(BuildContext context) {
    final p = SentryPalette.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            key: const Key('login_logo_hero'),
            behavior: HitTestBehavior.opaque,
            onTap: _handleLogoTap,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    SentryColors.crimson,
                    SentryColors.crimsonDeep,
                  ],
                ),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: SentryColors.crimson.withValues(alpha: 0.28),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: const SentryInteractiveLogo.inverted(size: 56),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: 'SENT', style: TextStyle(color: p.text)),
              const TextSpan(
                text: 'RY',
                style: TextStyle(color: SentryColors.crimson),
              ),
            ],
            style: SentryTheme.display(
              fontSize: 34,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.6,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'BATANGAS STATE UNIVERSITY · ALANGILAN',
          textAlign: TextAlign.center,
          style: SentryTheme.eyebrow(color: p.crimson),
        ),
        const SizedBox(height: 6),
        Text(
          'Smart Campus Gatehouse & Parking Desk · Lots B1 – B5',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: p.muted,
                fontSize: 13,
              ),
        ),
      ],
    );
  }

  Widget _buildFormCard(
    BuildContext context,
    AuthState authState,
    bool isMock,
  ) {
    final p = SentryPalette.of(context);
    return Reveal(
      index: 1,
      scale: true,
      child: SentryCard(
        padding: EdgeInsets.zero,
        radius: 16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 4,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [SentryColors.crimson, SentryColors.crimsonDeep],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(30),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
            Text(
              'GATEHOUSE WORKSTATION',
              style: SentryTheme.eyebrow(color: p.crimson),
            ),
            const SizedBox(height: 6),
            Semantics(
              header: true,
              child: Text(
                'Operator sign-in',
                style: SentryTheme.display(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: p.text,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isMock
                  ? 'Choose a demo role or enter your operator credentials.'
                  : 'Use your university ID and password.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: p.muted,
                  ),
            ),
            const SizedBox(height: 22),
            if (authState.infoBanner != null) ...[
              Callout(
                tone: PillTone.ok,
                icon: Icons.check_circle_outline_rounded,
                title: 'Account update',
                message: authState.infoBanner,
              ),
              const SizedBox(height: 16),
            ],
            if (authState.sessionExpiredBanner != null) ...[
              Callout(
                tone: PillTone.warn,
                icon: Icons.timer_off_outlined,
                title: 'Session ended',
                message: authState.sessionExpiredBanner,
              ),
              const SizedBox(height: 16),
            ],
            if (authState.errorBanner != null) ...[
              Callout(
                tone: PillTone.err,
                icon: Icons.error_outline_rounded,
                title: 'Sign-in error',
                message: authState.errorBanner!,
              ),
              SizedBox(
                height: 0,
                child: Opacity(
                  opacity: 0,
                  child: Text(
                    authState.errorBanner!,
                    key: const Key('login_error_banner'),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (isMock) ...[
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: p.subtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.line),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _PersonaButton(
                        key: const Key('persona_guard_chip'),
                        label: 'Guard desk',
                        selected: _selectedPersona == 0,
                        icon: Icons.shield_outlined,
                        onTap: () => _selectPersona(0),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _PersonaButton(
                        key: const Key('persona_admin_chip'),
                        label: 'Administrator',
                        selected: _selectedPersona == 1,
                        icon: Icons.admin_panel_settings_outlined,
                        onTap: () => _selectPersona(1),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
            Text(
              'University ID',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('login_username_field'),
              controller: _usernameCtrl,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.person_outline_rounded, size: 20),
                hintText: isMock
                    ? 'guard01@sentry.test'
                    : 'operator@g.batstate-u.edu.ph',
              ),
              onSubmitted: (_) => _submitLogin(),
            ),
            const SizedBox(height: 16),
            Text(
              'Password',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('login_password_field'),
              controller: _passwordCtrl,
              obscureText: _obscurePassword,
              onSubmitted: (_) => _submitLogin(),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                hintText: 'Enter password',
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 20,
                  ),
                  onPressed: () {
                    setState(() => _obscurePassword = !_obscurePassword);
                  },
                ),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                key: const Key('login_submit_button'),
                onPressed: authState.isLoading ? null : _submitLogin,
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: Text(
                  authState.isLoading ? 'Signing in…' : 'Sign in',
                ),
              ),
            ),
            const SizedBox(height: 18),
            Divider(color: p.line),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 4,
                    runSpacing: 2,
                    children: [
                      TextButton(
                        key: const Key('first_login_setup_link'),
                        style: TextButton.styleFrom(
                          foregroundColor: p.slate,
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: authState.isLoading
                            ? null
                            : () async {
                                await ref
                                    .read(authControllerProvider.notifier)
                                    .startFirstLogin(
                                      universityId: _usernameCtrl.text,
                                      password: _passwordCtrl.text,
                                    );
                              },
                        child: const Text('First-time / Reset login'),
                      ),
                      TextButton(
                        key: const Key('guard_activation_link'),
                        style: TextButton.styleFrom(
                          foregroundColor: p.slate,
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: authState.isLoading
                            ? null
                            : () => showGuardActivationDialog(context),
                        child: const Text('Guard first-time activation'),
                      ),
                      TextButton(
                        key: const Key('guard_password_reset_link'),
                        style: TextButton.styleFrom(
                          foregroundColor: p.crimsonHover,
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: authState.isLoading
                            ? null
                            : () => showGuardPasswordResetDialog(context),
                        child: const Text('Forgot password?'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Crisp segmented selector pill for demo persona presets with smooth hover.
class _PersonaButton extends StatefulWidget {
  final String label;
  final bool selected;
  final IconData icon;
  final VoidCallback onTap;

  const _PersonaButton({
    super.key,
    required this.label,
    required this.selected,
    required this.icon,
    required this.onTap,
  });

  @override
  State<_PersonaButton> createState() => _PersonaButtonState();
}

class _PersonaButtonState extends State<_PersonaButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final selected = widget.selected;
    final fg = selected ? p.text : (_hover ? p.text : p.muted);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(7),
          child: AnimatedContainer(
            duration: SentryMotion.of(context, SentryMotion.short),
            curve: SentryMotion.emphasized,
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
            decoration: BoxDecoration(
              color: selected
                  ? p.card
                  : (_hover ? p.card.withValues(alpha: 0.55) : Colors.transparent),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: selected
                    ? p.line
                    : (_hover ? p.line.withValues(alpha: 0.5) : Colors.transparent),
              ),
              boxShadow: selected ? p.shadowSoft : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  widget.icon,
                  size: 16,
                  color: selected ? p.crimson : (_hover ? p.slate : p.muted),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    widget.label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
