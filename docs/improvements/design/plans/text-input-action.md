# Fix: The keyboard's action key does not submit the room form

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/text-input-action
- **Needs new dependency**: none

## Why

The create-room sheet has two single-line fields: room name and description. The keyboard's action key on the second field just closes the keyboard; it should create the room, as if the user tapped the button. The first field should move focus to the second.

## Where

`lib/features/chat/presentation/widgets/create_room_sheet.dart` has two `FTextFormField`s with no `textInputAction` or `onEditingComplete`:

```dart
// lib/features/chat/presentation/widgets/create_room_sheet.dart:299 — current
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
                      enabled: !isBusy && !isBlockedByLimit,
                      maxLength: 50,
                      label: const Text('Room name'),
                      hint: 'e.g. Study Table',
```

```dart
// lib/features/chat/presentation/widgets/create_room_sheet.dart:328 — current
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
                      maxLength: 200,
                      label: const Text('Description (optional)'),
                      hint: 'e.g. Study group for finals',
```

The submit method is `_createRoom` (used by the button as `onPress: (isBusy || isBlockedByLimit) ? null : _createRoom`).

The installed Forui 0.28.1 `FTextFormField` exposes `textInputAction` (its default is `.next`) and `onEditingComplete` (a `VoidCallback?`), not `onFieldSubmitted`.

All other multi-line/multi-field forms in the app (`login_screen.dart`, `reset_password_screen.dart`, `edit_profile_screen.dart`, `settings_screen.dart`) already set `textInputAction`.

## The fix

Set `textInputAction: TextInputAction.next` on the room name field (explicit, same as Forui's default so focus moves on). On the last field set `TextInputAction.done` and make `onEditingComplete` call `_createRoom()` with the same busy/limit guard as the button. Forui calls `onEditingComplete` when the action key is pressed. Multiline fields (the description here is single-line: no `multiline` constructor) keep their own behavior.

```dart
// target — room name field, after autofocus
                      autofocus: !isBlockedByLimit,
                      textInputAction: TextInputAction.next,
                      enabled: !isBusy && !isBlockedByLimit,
```

```dart
// target — description field, after enabled
                      enabled: !isBusy && !isBlockedByLimit,
                      textInputAction: TextInputAction.done,
                      onEditingComplete: () {
                        if (!isBusy && !isBlockedByLimit) {
                          _createRoom();
                        }
                      },
```

## Steps

1. In `lib/features/chat/presentation/widgets/create_room_sheet.dart`, add `textInputAction: TextInputAction.next,` to the room name `FTextFormField` (line 299), after `autofocus: !isBlockedByLimit,`.
2. On the description `FTextFormField` (line 328), add `textInputAction: TextInputAction.done,` and the `onEditingComplete` callback shown above, after `enabled: !isBusy && !isBlockedByLimit,`.

## Check it

`flutter analyze lib/features/chat/presentation/widgets/create_room_sheet.dart` exits clean.
`grep -c "TextInputAction.next" lib/features/chat/presentation/widgets/create_room_sheet.dart` → 1.
`grep -c "TextInputAction.done" lib/features/chat/presentation/widgets/create_room_sheet.dart` → 1.
`grep -c "onEditingComplete" lib/features/chat/presentation/widgets/create_room_sheet.dart` → 1.

## Don't touch

- Validation, `_createRoom` itself, the other sheets, or `login_screen` / `settings_screen` / `edit_profile_screen` (already handled).
- No new dependencies.

## STOP if

- The two `FTextFormField`s don't match the excerpts.
- `textInputAction` or `onEditingComplete` is not a parameter of `FTextFormField` in the installed Forui version (check `D:/Pub/Cache/hosted/pub.dev/forui-0.28.1/lib/src/widgets/text_field/text_form_field.dart`).
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
