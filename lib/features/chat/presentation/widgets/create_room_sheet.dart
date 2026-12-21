import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../data/repositories/chat_repository.dart';

class CreateRoomSheet extends ConsumerStatefulWidget {
  const CreateRoomSheet({super.key});

  @override
  ConsumerState<CreateRoomSheet> createState() => _CreateRoomSheetState();
}

class _CreateRoomSheetState extends ConsumerState<CreateRoomSheet> {
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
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
        throw Exception('Finding your location. Try again in a moment.');
      }

      await ref
          .read(chatRepositoryProvider)
          .createProximityRoom(
            name: _nameController.text.trim(),
            description: _descriptionController.text.trim(),
            creatorId: currentUserId,
            latitude: position.latitude,
            longitude: position.longitude,
          );

      if (mounted) {
        Navigator.pop(context);
        AppFeedback.showSuccess(
          context,
          '"${_nameController.text.trim()}" room created.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().contains('location')
              ? 'Finding your location. Try again in a moment.'
              : 'Could not create the room. Please try again.';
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
    final isNarrow = MediaQuery.sizeOf(context).width < 720;
    return AppTheme.ensureForuiTheme(
      context,
      Material(
        color: AppTheme.offBlack,
        child: Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 12,
            bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isNarrow) AppDecorations.dragHandle(context),
                    Row(
                      children: [
                        const SizedBox(width: 40),
                        Expanded(
                          child: Text(
                            'Create',
                            style: AppTheme.sora(
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimaryColor(context),
                              fontSize: 18,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Tooltip(
                          message: 'Close',
                          child: FButton.icon(
                            variant: .ghost,
                            size: .sm,
                            onPress:
                                _isLoading ? null : () => Navigator.pop(context),
                            child: const Icon(
                              FLucideIcons.x,
                              color: AppTheme.textSecondary,
                              size: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'People nearby can join this room.',
                      style: AppTheme.sora(
                        color: AppTheme.textSecondary,
                        fontSize: 13,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FTextFormField(
                      control: .managed(
                        controller: _nameController,
                        onChange: (_) {
                          if (_errorMessage != null) {
                            setState(() => _errorMessage = null);
                          }
                        },
                      ),
                      autofocus: true,
                      enabled: !_isLoading,
                      maxLength: 50,
                      label: const Text('Room Name'),
                      hint: 'e.g. Study Table',
                      prefixBuilder: (ctx, style, variants) =>
                          FTextField.prefixIconBuilder(
                        ctx,
                        style,
                        variants,
                        const Icon(FLucideIcons.store, size: 17),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Enter a room name';
                        }
                        return null;
                      },
                    ),
                    FTextFormField(
                      control: .managed(
                        controller: _descriptionController,
                        onChange: (_) {
                          if (_errorMessage != null) {
                            setState(() => _errorMessage = null);
                          }
                        },
                      ),
                      enabled: !_isLoading,
                      maxLength: 200,
                      label: const Text('Description (optional)'),
                      hint: 'e.g. Study group for finals',
                      prefixBuilder: (ctx, style, variants) =>
                          FTextField.prefixIconBuilder(
                        ctx,
                        style,
                        variants,
                        const Icon(FLucideIcons.messageCircle, size: 17),
                      ),
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 14),
                      FAlert(
                        variant: .destructive,
                        icon: const Icon(FLucideIcons.triangleAlert, size: 16),
                        title: Text(_errorMessage!),
                      ),
                    ],
                    const SizedBox(height: 20),
                    AroundUPressScale(
                      enableHaptics: true,
                      child: FButton(
                        variant: .primary,
                        size: .lg,
                        onPress: _isLoading ? null : _createRoom,
                        prefix: _isLoading
                            ? const FCircularProgress(size: .sm)
                            : const Icon(FLucideIcons.plus, size: 17),
                        child: Text(
                          _isLoading ? 'Creating...' : 'Create',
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
    );
  }
}


