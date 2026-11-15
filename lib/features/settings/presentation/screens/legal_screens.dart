import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_theme.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Privacy Policy',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            color: Colors.white,
            fontSize: 20,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 32.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(
                'Privacy Policy',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  fontSize: 24,
                ),
              ),
            const SizedBox(height: 16),
            Text(
              'Last updated: October 2026\n\n'
              'At AroundU, we take your privacy seriously. This Privacy Policy explains how we collect, use, disclose, and safeguard your information when you use our mobile application.\n\n'
              '1. Information We Collect\n'
              'We may collect information about you in a variety of ways. The information we may collect includes personal data such as your name, profile photos, and demographic information, as well as precise location data to connect you with people nearby.\n\n'
              '2. Use of Your Information\n'
              'Having accurate information about you permits us to provide you with a smooth, efficient, and customized experience. Specifically, we may use information collected about you via the app to create and manage your account, match you with nearby users, and facilitate communication.\n\n'
              '3. Disclosure of Your Information\n'
              'We may share information we have collected about you in certain situations, such as with other users to facilitate connections, or as required by law.\n\n'
              '4. Security of Your Information\n'
              'We use administrative, technical, and physical security measures to help protect your personal information. While we have taken reasonable steps to secure the personal information you provide to us, please be aware that despite our efforts, no security measures are perfect or impenetrable.\n\n'
              'For any questions about our privacy practices, please contact our support team.',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 15,
                height: 1.5,
              ),
            ),
          ],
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
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Terms of Service',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            color: Colors.white,
            fontSize: 20,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 32.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(
                'Terms of Service',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  fontSize: 24,
                ),
              ),
            const SizedBox(height: 16),
            Text(
              'Last updated: October 2026\n\n'
              'Please read these Terms of Service carefully before using the AroundU mobile application.\n\n'
              '1. Acceptance of Terms\n'
              'By accessing or using the app, you agree to be bound by these Terms. If you disagree with any part of the terms, then you may not access the service.\n\n'
              '2. User Guidelines\n'
              'You agree to use AroundU for lawful purposes only. You must not post any content that is offensive, harmful, or violates the rights of others. We reserve the right to suspend or terminate accounts that violate our community standards.\n\n'
              '3. Location Services\n'
              'AroundU relies on location services to function properly. By using the app, you consent to the collection and use of your location data as outlined in our Privacy Policy.\n\n'
              '4. Intellectual Property\n'
              'The app and its original content, features, and functionality are owned by AroundU and are protected by international copyright, trademark, patent, trade secret, and other intellectual property or proprietary rights laws.\n\n'
              '5. Limitation of Liability\n'
              'In no event shall AroundU, nor its directors, employees, partners, agents, suppliers, or affiliates, be liable for any indirect, incidental, special, consequential or punitive damages, including without limitation, loss of profits, data, use, goodwill, or other intangible losses, resulting from your access to or use of or inability to access or use the app.\n\n'
              'For support or questions regarding these terms, please contact us.',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 15,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    ),
  ),
),
);
  }
}
