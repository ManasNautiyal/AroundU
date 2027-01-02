import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../../../../core/widgets/bottom_padding.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../data/models/proximity_room_model.dart';
import '../../data/repositories/chat_repository.dart';
import '../controllers/proximity_rooms_controller.dart';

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
  bool _isDeletingExisting = false;
  String? _errorMessage;
  ProximityRoomModel? _existingRoom;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_checkExistingRoom());
      }
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  ProximityRoomModel? _findOwnRoomInList(
    List<ProximityRoomModel>? rooms,
    String uid,
  ) {
    if (rooms == null || uid.isEmpty) return null;
    for (final room in rooms) {
      if (room.creatorId == uid && !room.isGlobal) {
        return room;
      }
    }
    return null;
  }

  Future<void> _checkExistingRoom() async {
    final currentUser = ref.read(authRepositoryProvider).currentUser;
    final uid = currentUser?.uid ?? '';
    if (uid.isEmpty) return;

    final fromStream = _findOwnRoomInList(
      ref.read(proximityRoomsProvider).valueOrNull,
      uid,
    );
    if (fromStream != null) {
      if (mounted) setState(() => _existingRoom = fromStream);
      return;
    }

    try {
      final fetched =
          await ref.read(chatRepositoryProvider).getActiveCreatedRoom(uid);
      if (mounted && fetched != null) {
        setState(() => _existingRoom = fetched);
      }
    } catch (_) {
      // Leave null on transient lookup errors; DB enforces limit on insert.
    }
  }

  Future<void> _deleteExistingRoom(ProximityRoomModel room) async {
    final confirm = await AppDialogs.showConfirmDialog(
      context: context,
      title: 'Delete Chat Room?',
      content: 'Are you sure you want to delete "${room.name}"?',
      cancelText: 'Cancel',
      confirmText: 'Delete',
      isDestructive: true,
    );
    if (confirm != true || !mounted) return;

    setState(() => _isDeletingExisting = true);
    try {
      await ref.read(chatRepositoryProvider).deleteProximityRoom(room.id);
      if (!mounted) return;
      ref.invalidate(proximityRoomsProvider);
      setState(() {
        _existingRoom = null;
        _errorMessage = null;
      });
      AppFeedback.showSuccess(context, '"${room.name}" deleted.');
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Could not delete your existing room. Please try again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isDeletingExisting = false);
      }
    }
  }

  Future<void> _createRoom() async {
    if (_existingRoom != null) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final currentUser = ref.read(authRepositoryProvider).currentUser;
      final currentUserId = currentUser?.uid ?? 'me';

      if (currentUser != null && currentUser.uid.isNotEmpty) {
        try {
          final existing = await ref
              .read(chatRepositoryProvider)
              .getActiveCreatedRoom(currentUser.uid);
          if (existing != null) {
            ref.invalidate(proximityRoomsProvider);
            if (mounted) {
              setState(() {
                _existingRoom = existing;
                _errorMessage =
                    'You can only create 1 chat room at a time. Delete "${existing.name}" first.';
              });
            }
            return;
          }
        } catch (_) {
          // Proceed to insert; server trigger + unique index still enforce limit.
        }
      }

      final positionAsync = ref.read(userPositionProvider);
      final position = positionAsync.valueOrNull;
      if (position == null) {
        throw Exception('Finding your location. Try again in a moment.');
      }

      await ref.read(chatRepositoryProvider).createProximityRoom(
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
    } on ChatRoomLimitReachedException catch (e) {
      if (mounted) {
        ref.invalidate(proximityRoomsProvider);
        setState(() {
          _errorMessage = e.message;
        });
        unawaited(_checkExistingRoom());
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
    final uid = ref.watch(authRepositoryProvider).currentUser?.uid ?? '';
    final streamedOwnRoom = _findOwnRoomInList(
      ref.watch(proximityRoomsProvider).valueOrNull,
      uid,
    );
    final activeExistingRoom = _existingRoom ?? streamedOwnRoom;
    final isBlockedByLimit = activeExistingRoom != null;
    final isBusy = _isLoading || _isDeletingExisting;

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
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.only(
                bottom: BottomPadding.of(context, minimum: 16),
              ),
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
                              fontWeight: FontWeight.w600,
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
                                isBusy ? null : () => Navigator.pop(context),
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
                    if (isBlockedByLimit) ...[
                      const SizedBox(height: 16),
                      FAlert(
                        variant: .destructive,
                        icon: const Icon(FLucideIcons.triangleAlert, size: 16),
                        title: const Text('Room limit reached'),
                        subtitle: Text(
                          'You can only create 1 chat room at a time. Delete "${activeExistingRoom.name}" first.',
                        ),
                      ),
                      const SizedBox(height: 12),
                      FButton(
                        variant: .destructive,
                        size: .md,
                        onPress: isBusy
                            ? null
                            : () => _deleteExistingRoom(activeExistingRoom),
                        prefix: _isDeletingExisting
                            ? const FCircularProgress(size: .sm)
                            : const Icon(FLucideIcons.trash2, size: 16),
                        child: Text(
                          _isDeletingExisting
                              ? 'Deleting'
                              : 'Delete "${activeExistingRoom.name}"',
                        ),
                      ),
                    ],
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
                      autofocus: !isBlockedByLimit,
                      textInputAction: TextInputAction.next,
                      enabled: !isBusy && !isBlockedByLimit,
                      maxLength: 50,
                      label: const Text('Room name'),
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
                    const SizedBox(height: 16),
                    FTextFormField(
                      control: .managed(
                        controller: _descriptionController,
                        onChange: (_) {
                          if (_errorMessage != null) {
                            setState(() => _errorMessage = null);
                          }
                        },
                      ),
                      enabled: !isBusy && !isBlockedByLimit,
                      textInputAction: TextInputAction.done,
                      onEditingComplete: () {
                        if (!isBusy && !isBlockedByLimit) {
                          _createRoom();
                        }
                      },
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
                    if (_errorMessage != null && !isBlockedByLimit) ...[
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
                        onPress:
                            (isBusy || isBlockedByLimit) ? null : _createRoom,
                        prefix: _isLoading
                            ? const FCircularProgress(size: .sm)
                            : const Icon(FLucideIcons.plus, size: 17),
                        child: Text(
                          _isLoading ? 'Creating' : 'Create',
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
