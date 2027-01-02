import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/widgets/bottom_padding.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/email_validator.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../settings/presentation/screens/legal_screens.dart';
import '../../data/repositories/auth_repository.dart';
import 'email_verification_screen.dart';

enum AuthMode { signIn, signUp }

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isLoading = false;
  AuthMode _authMode = AuthMode.signIn;

  late AnimationController _shakeController;
  late Animation<double> _shakeAnimation;

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _shakeAnimation =
        TweenSequence<double>([
          TweenSequenceItem(tween: Tween(begin: 0.0, end: -10.0), weight: 1),
          TweenSequenceItem(tween: Tween(begin: -10.0, end: 10.0), weight: 2),
          TweenSequenceItem(tween: Tween(begin: 10.0, end: -10.0), weight: 2),
          TweenSequenceItem(tween: Tween(begin: -10.0, end: 10.0), weight: 2),
          TweenSequenceItem(tween: Tween(begin: 10.0, end: 0.0), weight: 1),
        ]).animate(
          CurvedAnimation(parent: _shakeController, curve: Curves.easeInOut),
        );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  void _shakeForm() {
    _shakeController.forward(from: 0.0);
  }

  double _getPasswordStrength() {
    final pass = _passwordController.text;
    if (pass.isEmpty) return 0.0;
    double strength = 0.0;
    if (pass.length >= 6) strength += 0.25;
    if (pass.length >= 10) strength += 0.15;
    if (RegExp(r'[a-z]').hasMatch(pass)) strength += 0.2;
    if (RegExp(r'[A-Z]').hasMatch(pass)) strength += 0.2;
    if (RegExp(r'[0-9]').hasMatch(pass)) strength += 0.2;
    return strength.clamp(0.0, 1.0);
  }

  Widget _buildRequirementItem(String text, bool isMet) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          isMet ? FLucideIcons.circleCheck : FLucideIcons.circle,
          size: 13,
          color: isMet ? AppTheme.activeGreen : AppTheme.textTertiary,
        ),
        const SizedBox(width: 5),
        Text(
          text,
          style: AppTheme.sora(
            fontSize: 11.5,
            color: isMet ? AppTheme.activeGreen : AppTheme.textTertiary,
            fontWeight: isMet ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ],
    );
  }

  Color _getStrengthColor(double strength) {
    if (strength <= 0.3) return AppTheme.errorRed;
    if (strength <= 0.6) return AppTheme.warningAmber;
    return AppTheme.activeGreen;
  }

  String _getStrengthText(double strength) {
    if (strength <= 0.3) return 'Weak';
    if (strength <= 0.6) return 'Moderate';
    return 'Strong';
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    if (isError) {
      AppFeedback.showError(context, message);
    } else {
      AppFeedback.showSuccess(context, message);
    }
  }

  Future<void> _showForgotPasswordSheet() async {
    final sentEmail = await showAroundUModalSheet<String>(
      context: context,
      builder: (_) =>
          _ForgotPasswordSheet(initialEmail: _emailController.text.trim()),
    );
    if (sentEmail != null && mounted) {
      _showSnack('Password reset link sent to $sentEmail');
    }
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) {
      _shakeForm();
      return;
    }

    setState(() => _isLoading = true);

    try {
      final authRepo = ref.read(authRepositoryProvider);
      if (_authMode == AuthMode.signUp) {
        final res = await authRepo.signUp(
          _emailController.text.trim(),
          _passwordController.text.trim(),
          name: _nameController.text.trim(),
        );

        final user = res.user;
        if (user != null && user.emailConfirmedAt == null) {
          if (mounted) {
            final result = await Navigator.of(context).push<Object?>(
              MaterialPageRoute(
                builder: (_) => EmailVerificationScreen(
                  email: _emailController.text.trim(),
                ),
              ),
            );
            if (result == 'sign_in' && mounted) {
              setState(() {
                _authMode = AuthMode.signIn;
                _confirmPasswordController.clear();
              });
              AppFeedback.showInfo(
                context,
                'Tap the link in your email, then sign in.',
              );
            }
          }
          return;
        }
      } else {
        await authRepo.signIn(
          _emailController.text.trim(),
          _passwordController.text.trim(),
        );

        final user = authRepo.currentUser;
        if (user != null && !user.emailVerified && !user.isOAuthUser) {
          if (mounted) {
            Navigator.of(context).push<Object?>(
              MaterialPageRoute(
                builder: (_) => EmailVerificationScreen(
                  email: user.email ?? _emailController.text.trim(),
                ),
              ),
            );
          }
          return;
        }
      }

      _showSnack(
        _authMode == AuthMode.signUp
            ? 'Account created'
            : 'Signed in',
      );
    } on EmailNotConfirmedException catch (e) {
      _showSnack(e.message, isError: true);
      if (mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                EmailVerificationScreen(email: _emailController.text.trim()),
          ),
        );
      }
    } catch (e) {
      _shakeForm();
      String errorMsg = e is AuthException
          ? e.message
          : 'Could not sign in. Please check your connection and try again.';
      if (errorMsg.contains(']')) {
        errorMsg = errorMsg.substring(errorMsg.indexOf(']') + 1).trim();
      }
      if (_authMode == AuthMode.signUp &&
          errorMsg.toLowerCase().contains('already exists') &&
          !errorMsg.toLowerCase().contains('google') &&
          !errorMsg.toLowerCase().contains('apple')) {
        setState(() => _authMode = AuthMode.signIn);
      }
      _showSnack(errorMsg, isError: true);
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() => _isLoading = true);
    try {
      final authRepo = ref.read(authRepositoryProvider);
      final didSignIn = await authRepo.signInWithGoogle();

      if (didSignIn && mounted && authRepo.currentUser != null) {
        _showSnack('Signed in with Google.');
      }
    } catch (e) {
      _shakeForm();
      String errorMsg = e is AuthException
          ? e.message
          : 'Could not sign in with Google. Please try again.';
      if (errorMsg.contains(']')) {
        errorMsg = errorMsg.substring(errorMsg.indexOf(']') + 1).trim();
      }
      _showSnack(errorMsg, isError: true);
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _switchAuthMode(AuthMode mode) {
    if (_authMode == mode) return;
    setState(() {
      _authMode = mode;
      if (mode == AuthMode.signUp) {
        _passwordController.clear();
        _confirmPasswordController.clear();
      }
    });
  }

  Widget _buildFieldLabel(String text) {
    return Text(
      text,
      style: AppTheme.sora(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: AppTheme.textSecondary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Title(title: 'Sign In · AroundU', color: AppTheme.black, child: AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        childPad: false,
        child: SafeArea(
          // The page scrolls, so a small or short screen never overflows.
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 16,
                bottom: BottomPadding.of(context, minimum: 16),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(0, constraints.maxHeight - 32),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 380),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.asset(
                                'assets/logo/app_icon.png',
                                width: 36,
                                height: 36,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const SizedBox(
                                  width: 36,
                                  height: 36,
                                  child: Icon(
                                    FLucideIcons.radar,
                                    color: AppTheme.white,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            AnimatedBuilder(
                              animation: _shakeAnimation,
                              builder: (context, child) => Transform.translate(
                                offset: Offset(_shakeAnimation.value, 0.0),
                                child: child,
                              ),
                              child: Form(
                                key: _formKey,
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 240),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  transitionBuilder: (child, animation) =>
                                      FadeTransition(
                                        opacity: animation,
                                        child: child,
                                      ),
                                  child: KeyedSubtree(
                                    key: ValueKey<AuthMode>(_authMode),
                                    child: _authMode == AuthMode.signUp
                                        ? _buildSignUpContent()
                                        : _buildSignInContent(),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ));
  }

  Widget _buildGoogleButton() {
    return AroundUPressScale(
      enableHaptics: true,
      child: FButton(
        variant: .outline,
        size: .lg,
        onPress: _isLoading ? null : _handleGoogleSignIn,
        prefix: const SizedBox(
          width: 18,
          height: 18,
          child: CustomPaint(painter: _GoogleGLogoPainter()),
        ),
        child: const Flexible(
          child: Text(
            'Continue with Google',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  Widget _buildOrSeparator() {
    return Center(
      child: Text(
        'or',
        style: AppTheme.sora(
          color: AppTheme.textTertiary,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildSignInContent() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Sign in',
          style: AppTheme.sora(
            color: AppTheme.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'See who is nearby',
          style: AppTheme.sora(
            color: AppTheme.textSecondary,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 24),

        // Google Sign-In on top
        _buildGoogleButton(),
        const SizedBox(height: 16),

        _buildOrSeparator(),
        const SizedBox(height: 16),

        // Email Field
        FTextFormField.email(
          key: const ValueKey('signin_email'),
          control: .managed(controller: _emailController),
          label: _buildFieldLabel('Email'),
          validator: (value) => EmailValidator.validateFormat(
            value,
            checkTyposAndDisposable: false,
          ),
        ),
        const SizedBox(height: 12),

        // Password Field
        FTextFormField.password(
          key: const ValueKey('signin_password'),
          control: .managed(controller: _passwordController),
          label: _buildFieldLabel('Password'),
          textInputAction: TextInputAction.done,
          onSubmit: (_) => _handleLogin(),
          validator: (value) {
            if (value == null || value.isEmpty) {
              return 'Please enter your password';
            }
            if (value.length < 6) {
              return 'Password must be at least 6 characters';
            }
            return null;
          },
        ),
        const SizedBox(height: 24),

        // Primary CTA
        AroundUPressScale(
          enableHaptics: true,
          child: FButton(
            size: .lg,
            onPress: _isLoading ? null : _handleLogin,
            prefix: _isLoading ? const FCircularProgress(size: .sm) : null,
            child: Text(_isLoading ? 'Signing in...' : 'Sign in'),
          ),
        ),
        const SizedBox(height: 20),

        // Minimal centered links below primary button
        Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _showForgotPasswordSheet,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 10),
              child: Text(
                'Forgot password',
                style: AppTheme.sora(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textSecondary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _switchAuthMode(AuthMode.signUp),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
              child: RichText(
                text: TextSpan(
                  style: AppTheme.sora(
                    fontSize: 13.5,
                    color: AppTheme.textSecondary,
                  ),
                  children: [
                    const TextSpan(text: 'No account? '),
                    TextSpan(
                      text: 'Create one',
                      style: AppTheme.sora(
                        fontWeight: FontWeight.w600,
                        color: AppTheme.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSignUpContent() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Create an account',
          style: AppTheme.sora(
            color: AppTheme.textPrimary,
            fontSize: 23,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 24),

        // Google Sign-In on top
        _buildGoogleButton(),
        const SizedBox(height: 16),

        _buildOrSeparator(),
        const SizedBox(height: 16),

        // Full Name Field
        FTextFormField(
          key: const ValueKey('signup_name'),
          control: .managed(controller: _nameController),
          label: _buildFieldLabel('Full name'),
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return 'Please enter your name';
            }
            if (value.trim().length < 2) {
              return 'Name must be at least 2 characters';
            }
            return null;
          },
        ),
        const SizedBox(height: 14),

        // Email Field
        FTextFormField.email(
          key: const ValueKey('signup_email'),
          control: .managed(controller: _emailController),
          label: _buildFieldLabel('Email'),
          validator: (value) => EmailValidator.validateFormat(value),
        ),
        const SizedBox(height: 12),

        // Password Field
        FTextFormField.password(
          key: const ValueKey('signup_password'),
          control: .managed(
            controller: _passwordController,
            onChange: (_) => setState(() {}),
          ),
          label: _buildFieldLabel('Password'),
          textInputAction: TextInputAction.next,
          validator: AuthRepository.validatePassword,
        ),

        const SizedBox(height: 8),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            _buildRequirementItem(
              '6+ chars',
              _passwordController.text.length >= 6,
            ),
            _buildRequirementItem(
              'Lowercase (a-z)',
              RegExp(r'[a-z]').hasMatch(_passwordController.text),
            ),
            _buildRequirementItem(
              'Uppercase (A-Z)',
              RegExp(r'[A-Z]').hasMatch(_passwordController.text),
            ),
            _buildRequirementItem(
              'Number (0-9)',
              RegExp(r'[0-9]').hasMatch(_passwordController.text),
            ),
          ],
        ),

        if (_passwordController.text.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: _getPasswordStrength(),
                    color: _getStrengthColor(_getPasswordStrength()),
                    backgroundColor: AppTheme.borderGray,
                    minHeight: 4,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _getStrengthText(_getPasswordStrength()),
                style: AppTheme.sora(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: _getStrengthColor(_getPasswordStrength()),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),

        // Confirm Password Field
        FTextFormField.password(
          key: const ValueKey('signup_confirmpassword'),
          control: .managed(controller: _confirmPasswordController),
          label: _buildFieldLabel('Confirm password'),
          textInputAction: TextInputAction.done,
          onSubmit: (_) => _handleLogin(),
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
        const SizedBox(height: 22),

        AroundUPressScale(
          enableHaptics: true,
          child: FButton(
            size: .lg,
            onPress: _isLoading ? null : _handleLogin,
            prefix: _isLoading ? const FCircularProgress(size: .sm) : null,
            child: Text(_isLoading ? 'Creating account...' : 'Create account'),
          ),
        ),
        const SizedBox(height: 14),

        // Legal Compliance
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4.0),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'By signing up, you agree to our ',
                  style: AppTheme.sora(
                    fontSize: 11.5,
                    color: AppTheme.textTertiary,
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const TermsOfServiceScreen(),
                      ),
                    );
                  },
                  child: Text(
                    'Terms of Service',
                    style: AppTheme.sora(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
                Text(
                  ' and ',
                  style: AppTheme.sora(
                    fontSize: 11.5,
                    color: AppTheme.textTertiary,
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PrivacyPolicyScreen(),
                      ),
                    );
                  },
                  child: Text(
                    'Privacy Policy',
                    style: AppTheme.sora(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
                Text(
                  '.',
                  style: AppTheme.sora(
                    fontSize: 11.5,
                    color: AppTheme.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _switchAuthMode(AuthMode.signIn),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
              child: RichText(
                text: TextSpan(
                  style: AppTheme.sora(
                    fontSize: 13.5,
                    color: AppTheme.textSecondary,
                  ),
                  children: [
                    const TextSpan(text: 'Already have an account? '),
                    TextSpan(
                      text: 'Sign In',
                      style: AppTheme.sora(
                        fontWeight: FontWeight.w600,
                        color: AppTheme.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Crisp vector four-color Google 'G' mark rendered without external assets.
class _GoogleGLogoPainter extends CustomPainter {
  const _GoogleGLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final center = Offset(size.width / 2, size.height / 2);
    final stroke = s * 0.21;
    final radius = (s - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final red = Paint()
      ..color = const Color(0xFFEA4335)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    final yellow = Paint()
      ..color = const Color(0xFFFBBC05)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    final green = Paint()
      ..color = const Color(0xFF34A853)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    final blue = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    const deg = math.pi / 180;
    canvas.drawArc(rect, -148 * deg, 108 * deg, false, red);
    canvas.drawArc(rect, 145 * deg, 70 * deg, false, yellow);
    canvas.drawArc(rect, 38 * deg, 109 * deg, false, green);
    canvas.drawArc(rect, -6 * deg, 46 * deg, false, blue);

    // Horizontal crossbar of the G
    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.square;
    canvas.drawLine(
      Offset(center.dx, center.dy),
      Offset(center.dx + radius - stroke * 0.15, center.dy),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _GoogleGLogoPainter oldDelegate) => false;
}

class _ForgotPasswordSheet extends ConsumerStatefulWidget {
  final String initialEmail;

  const _ForgotPasswordSheet({this.initialEmail = ''});

  @override
  ConsumerState<_ForgotPasswordSheet> createState() =>
      _ForgotPasswordSheetState();
}

class _ForgotPasswordSheetState extends ConsumerState<_ForgotPasswordSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submitReset() async {
    if (!_formKey.currentState!.validate() || _isLoading) return;

    final route = ModalRoute.of(context);
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final cleanEmail = _emailController.text.trim();
      await ref.read(authRepositoryProvider).sendPasswordResetEmail(cleanEmail);
      if (!mounted) return;
      if (route?.isActive == true) {
        Navigator.of(context).pop(cleanEmail);
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e is AuthException
          ? e.message
          : 'Could not send the reset link. Please try again.';
      setState(() {
        _isLoading = false;
        _errorMessage = msg;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
        left: 24,
        right: 24,
        top: 8,
      ),
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(bottom: BottomPadding.of(context, minimum: 16)),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppDecorations.dragHandle(context),
              Text(
                'Reset password',
                style: AppTheme.sora(
                  color: AppTheme.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Enter your email address and we\'ll send you a link to reset your password.',
                style: AppTheme.sora(
                  color: AppTheme.textSecondary,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 16),
                FAlert(
                  variant: .destructive,
                  icon: const Icon(FLucideIcons.circleAlert),
                  title: Text(_errorMessage!),
                ),
              ],
              const SizedBox(height: 20),
              FTextFormField.email(
                control: .managed(controller: _emailController),
                label: const Text('Email address'),
                hint: 'Email address',
                textInputAction: TextInputAction.done,
                onSubmit: (_) => _submitReset(),
                prefixBuilder: (ctx, style, variants) =>
                    FTextField.prefixIconBuilder(
                      ctx,
                      style,
                      variants,
                      const Icon(FLucideIcons.mail, size: 17),
                    ),
                validator: (value) => EmailValidator.validateFormat(value),
              ),
              const SizedBox(height: 22),
              FButton(
                onPress: _isLoading ? null : _submitReset,
                prefix: _isLoading ? const FCircularProgress(size: .sm) : null,
                child: Text(_isLoading ? 'Sending...' : 'Send reset link'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
