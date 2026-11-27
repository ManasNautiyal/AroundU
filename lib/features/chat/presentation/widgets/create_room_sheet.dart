import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/services/location_service.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../data/repositories/chat_repository.dart';

class CreateRoomSheet extends ConsumerStatefulWidget {
  const CreateRoomSheet({super.key});

  @override
  ConsumerState<CreateRoomSheet> createState() => _CreateRoomSheetState();
}

class _CreateRoomSheetState extends ConsumerState<CreateRoomSheet> {
  final _nameController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  double _radius = 200.0;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _createRoom() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final currentUserId =
          ref.read(authRepositoryProvider).currentUser?.uid ?? 'me';
      final positionAsync = ref.read(userPositionProvider);

      final position = positionAsync.valueOrNull;
      if (position == null) {
        throw Exception('Your location isn\'t available yet. Please wait a moment and try again.');
      }

      await ref
          .read(chatRepositoryProvider)
          .createProximityRoom(
            name: _nameController.text.trim(),
            creatorId: currentUserId,
            latitude: position.latitude,
            longitude: position.longitude,
            radiusInMeters: _radius,
          );

      if (mounted) {
        Navigator.pop(context);
        AppFeedback.showSuccess(
          context,
          '"${_nameController.text.trim()}" chat zone created!',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().contains('location')
              ? 'Your location isn\'t available yet. Please wait a moment and try again.'
              : 'Couldn\'t create the chat zone. Please try again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 8,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      decoration: AppDecorations.bottomSheet(),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppDecorations.dragHandle(),
                Row(
                  children: [
                    const SizedBox(width: 40),
                    Expanded(
                      child: Text(
                        'Create Chat Zone',
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          fontSize: 18,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppTheme.textSecondary,
                        size: 20,
                      ),
                      tooltip: 'Close',
                      onPressed:
                          _isLoading ? null : () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Anyone within range can see and join this chat room.',
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                TextFormField(
                  controller: _nameController,
                  autofocus: true,
                  enabled: !_isLoading,
                  maxLength: 50,
                  onChanged: (_) {
                    if (_errorMessage != null) {
                      setState(() => _errorMessage = null);
                    }
                  },
                  style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
                  decoration: AppDecorations.input(
                    label: 'Room Name',
                    hint: 'e.g., Library Study Desk, Table 5',
                    prefixIcon: const Icon(
                      Icons.storefront_rounded,
                      size: 20,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'Please enter a name for the chat zone';
                    }
                    return null;
                  },
                ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Active Radius',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                    fontSize: 14,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.darkGray,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(color: AppTheme.borderGray, width: 0.8),
                  ),
                  child: Text(
                    '${_radius.toInt()} meters',
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Slider(
              value: _radius,
              min: 50.0,
              max: 1000.0,
              divisions: 19,
              label: '${_radius.toInt()}m',
              onChanged: (val) {
                setState(() {
                  _radius = val;
                });
              },
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.errorRed.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  border: Border.all(
                    color: AppTheme.errorRed.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  _errorMessage!,
                  style: GoogleFonts.inter(
                    color: AppTheme.errorRed,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              style: AppButtons.primary(),
              onPressed: _isLoading ? null : _createRoom,
              child: _isLoading
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.black),
                      ),
                    )
                  : Text(
                      'Create Zone',
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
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
