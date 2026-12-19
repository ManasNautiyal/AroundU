import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
        childPad: false,
        header: FHeader.nested(
          titleAlignment: Alignment.centerLeft,
          prefixes: [
            FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
          ],
          title: Text(
            'Privacy Policy',
            style: AppTheme.sora(
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimaryColor(context),
              fontSize: 19,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 32.0),
                child: FCard(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Privacy Policy',
                          style: AppTheme.sora(
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimaryColor(context),
                            fontSize: 22,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Last updated: November 2026\n\n'
                          'AroundU ("we", "our", or "us") is committed to protecting your privacy and safety. This Privacy Policy explains what information we collect, how we use it, and the controls available to you.\n\n'
                          '1. Information We Collect\n'
                          '• Account & Profile Information: Your email address, display name, date of birth (private, used to calculate your age), age, gender (Male or Female), bio, and the mandatory profile picture and at least one photo you upload when creating your profile (you can change your profile picture anytime in Edit Profile).\n'
                          '• Location Data: Approximate location quantized to an ~150-meter grid before saving or displaying relative distances to nearby users and local proximity rooms. Exact GPS coordinates are never displayed to other users.\n'
                          '• Communications & Safety Records: Direct messages, proximity room messages, likes, connection requests, block lists, and safety reports you submit.\n\n'
                          '2. How We Use Your Information\n'
                          'We use your information strictly to operate AroundU: authenticating your account securely, calculating nearby discovery within your chosen radius, delivering chats and local rooms, preventing abuse, and enforcing community safety.\n\n'
                          '3. Visibility, Go Undercover & Controls\n'
                          'You can hide your profile from nearby discovery at any time by enabling Go Undercover in Settings or the navigation menu, and you can block or report any user directly from their profile or chat.\n\n'
                          '4. Data Storage & Permanent Account Deletion\n'
                          'Account authentication and database records are hosted on Supabase with Row Level Security. Uploaded media assets are stored via Cloudflare R2 CDN / Supabase Storage. You can permanently delete your account, profile, messages, likes, blocks, and stored media at any time via Settings > Delete Account.\n\n'
                          '5. Children & Minimum Age\n'
                          'AroundU is intended for users aged 13 and older (or the minimum legal age in your region). We do not knowingly allow accounts below this threshold.\n\n'
                          '6. Contact\n'
                          'For privacy questions or data deletion assistance, please reach out via the support contact listed on the AroundU app store page.',
                          style: AppTheme.sora(
                            color: AppTheme.textSecondaryColor(context),
                            fontSize: 14.5,
                            height: 1.55,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class TermsOfServiceScreen extends StatelessWidget {
  const TermsOfServiceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
        childPad: false,
        header: FHeader.nested(
          titleAlignment: Alignment.centerLeft,
          prefixes: [
            FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
          ],
          title: Text(
            'Terms of Service',
            style: AppTheme.sora(
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimaryColor(context),
              fontSize: 19,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 32.0),
                child: FCard(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Terms of Service',
                          style: AppTheme.sora(
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimaryColor(context),
                            fontSize: 22,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Last updated: November 2026\n\n'
                          'Please read these Terms of Service carefully before using the AroundU application.\n\n'
                          '1. Eligibility & Acceptance\n'
                          'By creating an account or using AroundU, you confirm that you meet the minimum age requirement (at least 13 years old, or higher where required by local law or app store rating) and agree to these Terms and our Privacy Policy.\n\n'
                          '2. Community Standards & Zero-Tolerance Policy\n'
                          'AroundU has zero tolerance for objectionable content or abusive behavior. You may not post or send illegal content, harassment, threats, hate speech, non-consensual imagery, impersonation, or spam. You may block or report users at any time; moderation teams review reports and may permanently ban offending accounts.\n\n'
                          '3. Location Services & Personal Safety\n'
                          'AroundU connects people physically nearby using approximate ~150-meter quantized locations. Always exercise caution when interacting with people you meet online and use in-app blocking/reporting if someone behaves inappropriately.\n\n'
                          '4. User Content & Account Termination\n'
                          'You retain ownership of photos and messages you post, and grant AroundU a limited license solely to host and display them inside the service. You may permanently delete your account at any time in Settings.\n\n'
                          '5. Intellectual Property & Limitation of Liability\n'
                          'All AroundU branding, software, and interface assets remain the property of AroundU. To the fullest extent permitted by law, AroundU is provided "as is" without liability for indirect, incidental, or consequential damages.\n\n'
                          '6. Contact\n'
                          'For support, abuse reports, or legal inquiries, please reach out via the support contact listed on the AroundU app store page.',
                          style: AppTheme.sora(
                            color: AppTheme.textSecondaryColor(context),
                            fontSize: 14.5,
                            height: 1.55,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


