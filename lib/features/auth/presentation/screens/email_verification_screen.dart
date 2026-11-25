import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;
import '../../../../core/config/supabase_config.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/repositories/auth_repository.dart';

/// Screen shown after email sign-up, prompting the user to verify their email.
/// Polls Supabase Auth every 3 seconds to detect verification, or accepts a verification OTP code.
class EmailVerificationScreen extends ConsumerStatefulWidget {
  final String email;

  const EmailVerificationScreen({super.key, required this.email});

  @override
  ConsumerState<EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState
    extends ConsumerState<EmailVerificationScreen>
    with WidgetsBindingObserver {
  Timer? _pollTimer;
  int _pollCount = 0;
  static const int _maxPolls = 100; // ~5 minutes cap to prevent infinite battery drain / rate limits
  static const int _maxResendsPerSession = 3;
  bool _isVerified = false;
  bool _isResending = false;
  int _resendCount = 0;
  int _resendCooldown = 0;
  Timer? _cooldownTimer;
  final TextEditingController _otpController = TextEditingController();
  bool _isVerifyingOtp = false;
  StreamSubscription<AuthState>? _authSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    try {
      _authSubscription =
          SupabaseConfig.client.auth.onAuthStateChange.listen((data) {
        final sessionUser = data.session?.user;
        if (sessionUser != null && sessionUser.emailVerified) {
          _handleVerifiedSuccess();
        }
      });
    } catch (_) {}
    _startPolling();
    _startResendCooldown();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkVerification();
      if (_pollTimer == null || !_pollTimer!.isActive) {
        _startPolling();
      }
    } else if (state == AppLifecycleState.paused) {
      _pollTimer?.cancel();
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (timer) async {
      _pollCount++;
      if (_pollCount > _maxPolls) {
        timer.cancel();
        return;
      }
      await _checkVerification();
    });
  }

  Future<void> _handleVerifiedSuccess() async {
    if (_isVerified) return;
    _pollTimer?.cancel();
    if (!mounted) return;
    setState(() => _isVerified = true);
    await Future.delayed(const Duration(milliseconds: 1200));
    if (!mounted) return;
    ref.invalidate(authStateChangesProvider);
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
    }
  }

  Future<void> _checkVerification() async {
    if (_isVerified) return;
    try {
      final session = SupabaseConfig.client.auth.currentSession;
      if (session != null) {
        try {
          await SupabaseConfig.client.auth.refreshSession();
        } catch (_) {}
        await SupabaseConfig.client.auth.getUser();
      }
      final refreshedUser = SupabaseConfig.client.auth.currentUser;
      if (refreshedUser != null && refreshedUser.emailVerified) {
        await _handleVerifiedSuccess();
      }
    } catch (_) {
      // Silently retry on next tick
    }
  }

  Future<void> _verifyOtp() async {
    final code = _otpController.text.trim();
    if (code.isEmpty) return;
    setState(() => _isVerifyingOtp = true);
    try {
      final res = await SupabaseConfig.client.auth.verifyOTP(
        email: widget.email,
        token: code,
        type: OtpType.signup,
      );
      if (res.user != null) {
        await _handleVerifiedSuccess();
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showError(
          context,
          'Invalid verification code. Please check your email or resend.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isVerifyingOtp = false);
      }
    }
  }

  void _startResendCooldown() {
    final cooldownSeconds = (60 + (_resendCount * 30)).clamp(60, 180);
    setState(() => _resendCooldown = cooldownSeconds);
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _resendCooldown--;
        if (_resendCooldown <= 0) {
          timer.cancel();
        }
      });
    });
  }

  Future<void> _resendVerification() async {
    if (_resendCooldown > 0 ||
        _isResending ||
        _resendCount >= _maxResendsPerSession) {
      return;
    }

    final targetEmail = widget.email.trim().isNotEmpty
        ? widget.email.trim()
        : (SupabaseConfig.client.auth.currentUser?.email ?? '').trim();

    if (targetEmail.isEmpty) {
      if (mounted) {
        AppFeedback.showError(
          context,
          'No email address found. Please log out and sign up again.',
        );
      }
      return;
    }

    setState(() => _isResending = true);
    try {
      await ref
          .read(authRepositoryProvider)
          .resendSignupVerification(targetEmail);
      if (mounted) {
        setState(() => _resendCount++);
        AppFeedback.showSuccess(
          context,
          'Verification email resent to $targetEmail',
        );
        _startResendCooldown();
      }
    } catch (e) {
      if (mounted) {
        final msg = e is AuthException
            ? e.message
            : 'Could not resend verification email right now. Please wait a moment and try again.';
        AppFeedback.showError(context, msg);
      }
    } finally {
      if (mounted) {
        setState(() => _isResending = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription?.cancel();
    _pollTimer?.cancel();
    _cooldownTimer?.cancel();
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _handleSignOutAndBack() async {
    final navigator = Navigator.of(context);
    _pollTimer?.cancel();
    await SupabaseConfig.client.auth.signOut();
    if (mounted && navigator.canPop()) {
      navigator.pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await _handleSignOutAndBack();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: _handleSignOutAndBack,
          ),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32.0, vertical: 24.0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 20),

              // Status icon
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: _isVerified
                    ? const Icon(
                        Icons.check_circle_rounded,
                        key: ValueKey('verified'),
                        color: AppTheme.activeGreen,
                        size: 72,
                      )
                    : Container(
                        key: const ValueKey('pending'),
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppTheme.darkGray,
                          border: Border.all(
                            color: AppTheme.borderGray,
                            width: 0.8,
                          ),
                        ),
                        child: const Icon(
                          Icons.mark_email_unread_rounded,
                          color: Colors.white,
                          size: 40,
                        ),
                      ),
              ),
              const SizedBox(height: 32),

              // Title
              Text(
                _isVerified ? 'Email Verified' : 'Check your inbox',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 22,
                  letterSpacing: -0.4,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),

              // Description
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: _isVerified
                    ? Text(
                        'Your email has been verified. Continuing to profile setup…',
                        key: const ValueKey('verified_desc'),
                        style: GoogleFonts.inter(
                          color: AppTheme.activeGreen,
                          fontSize: 14,
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      )
                    : Text(
                        'We sent a verification link to\n${widget.email}\n\nTap the link in your email to confirm your account and get started.',
                        key: const ValueKey('pending_desc'),
                        style: GoogleFonts.inter(
                          color: AppTheme.textSecondary,
                          fontSize: 14,
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
              ),

              const SizedBox(height: 28),

              // OTP Code verification input (Direct confirmation)
              if (!_isVerified) ...[
                TextField(
                  controller: _otpController,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  maxLength: 8,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 6,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'Enter verification code',
                    hintStyle: GoogleFonts.inter(
                      color: AppTheme.textTertiary,
                      fontSize: 14,
                      letterSpacing: 0,
                    ),
                    filled: true,
                    fillColor: AppTheme.darkGray,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppTheme.borderGray),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppTheme.borderGray),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Colors.white),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                    onPressed: _isVerifyingOtp ? null : _verifyOtp,
                    child: _isVerifyingOtp
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
                            ),
                          )
                        : Text(
                            'Verify Code',
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    const Expanded(child: Divider(color: AppTheme.borderGray)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'OR',
                        style: GoogleFonts.inter(
                          color: AppTheme.textTertiary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Expanded(child: Divider(color: AppTheme.borderGray)),
                  ],
                ),
                const SizedBox(height: 20),
              ],

              // Resend button (only show when not yet verified)
              if (!_isVerified) ...[
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    style: AppButtons.secondary(borderRadius: AppTheme.radiusMd),
                    onPressed: (_resendCooldown > 0 ||
                            _isResending ||
                            _resendCount >= _maxResendsPerSession)
                        ? null
                        : _resendVerification,
                    icon: _isResending
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(
                      _resendCount >= _maxResendsPerSession
                          ? 'Resend Limit Reached'
                          : (_resendCooldown > 0
                              ? 'Resend in ${_resendCooldown}s'
                              : 'Resend Verification Email'),
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ),
                if (_resendCount >= _maxResendsPerSession) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Please check your Spam/Junk folder or tap below if you entered the wrong email.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      color: AppTheme.textSecondary,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                // Waiting indicator
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: AppTheme.textTertiary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Waiting for verification…',
                        style: GoogleFonts.inter(
                          color: AppTheme.textTertiary,
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                // Logout / go back option for typos
                TextButton(
                  onPressed: _handleSignOutAndBack,
                  child: Text(
                    'Wrong email or typo? Go back',
                    style: GoogleFonts.inter(
                      color: AppTheme.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    ),
  ),
),
);
  }
}
