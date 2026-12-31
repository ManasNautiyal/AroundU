# Fix: Big counts show as raw digits

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/format-numbers-for-humans
- **Needs new dependency**: none (`intl` is already in `pubspec.yaml`)

## Why

AroundU shows like counts, post counts, and admin totals as raw digits such as `12345`. Users read those as "how much", and every region writes them differently (`12,345` in the US, `12.345` in Germany). Formatting them with `NumberFormat` makes them readable and local.

## Where

No `NumberFormat` call exists in the app today.

```dart
// lib/core/widgets/aroundu_ui.dart:428 — current (AroundUProfileStat)
        Text(
          '$value',
          style: AppTheme.sora(
            fontWeight: FontWeight.w600,
            fontSize: 16,
            color: AppTheme.textPrimaryColor(context),
          ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
```

```dart
// lib/features/admin/presentation/screens/admin_portal_screen.dart:266 — current (metric cards)
                      _buildMetricCard(
                        title: 'Total Users',
                        value: stats.totalUsers.toString(),
                        icon: FLucideIcons.users,
                      ),
                      _buildMetricCard(
                        title: 'Pending Reports',
                        value: stats.totalReports.toString(),
                        icon: FLucideIcons.shieldAlert,
                        isAlert: stats.totalReports > 0,
                      ),
                      _buildMetricCard(
                        title: 'Chat Rooms',
                        value: stats.activeProximityRooms.toString(),
                        icon: FLucideIcons.messagesSquare,
                      ),
                      _buildMetricCard(
                        title: 'Total Matches',
                        value: stats.totalMatches.toString(),
                        icon: FLucideIcons.heart,
                      ),
```

```dart
// lib/features/admin/presentation/screens/admin_portal_screen.dart:822 — current (filter chip labels)
    final filters = [
      (key: 'all', label: 'All ($totalCount)'),
      (key: 'pending', label: 'Pending ($pendingCount)'),
      (key: 'resolved', label: 'Resolved ($resolvedCount)'),
    ];
```

## The fix

Add the catalog's `NumX` extension on top of `intl`, then call `.humanizedCount()` on these counts.

```dart
// lib/core/utils/number_format_utils.dart — new file
import 'package:intl/intl.dart';

extension NumX on num {
  String humanizedCount({int? decimalDigits}) {
    return NumberFormat.decimalPatternDigits(
      decimalDigits: decimalDigits,
    ).format(this);
  }

  String humanizedCurrency(String code) {
    return NumberFormat.simpleCurrency(name: code).format(this);
  }

  String humanizedCompact() {
    return NumberFormat.compact().format(this);
  }
}
```

## Steps

1. Create `lib/core/utils/number_format_utils.dart` with the code above.
2. `lib/core/widgets/aroundu_ui.dart`: add `import '../utils/number_format_utils.dart';`, change `'$value',` in `AroundUProfileStat` to `value.humanizedCount(),`.
3. `lib/features/admin/presentation/screens/admin_portal_screen.dart`: add `import '../../../../core/utils/number_format_utils.dart';`; change the four metric values:
   - `value: stats.totalUsers.toString(),` → `value: stats.totalUsers.humanizedCount(),`
   - `value: stats.totalReports.toString(),` → `value: stats.totalReports.humanizedCount(),`
   - `value: stats.activeProximityRooms.toString(),` → `value: stats.activeProximityRooms.humanizedCount(),`
   - `value: stats.totalMatches.toString(),` → `value: stats.totalMatches.humanizedCount(),`
4. In the same file change the filter labels to `'All (${totalCount.humanizedCount()})'`, `'Pending (${pendingCount.humanizedCount()})'`, `'Resolved (${resolvedCount.humanizedCount()})'`.

## Check it

`flutter analyze lib/core/utils/number_format_utils.dart lib/core/widgets/aroundu_ui.dart lib/features/admin/presentation/screens/admin_portal_screen.dart` exits clean.
`grep -c "humanizedCount" lib/core/widgets/aroundu_ui.dart` → 1.
`grep -c "humanizedCount" lib/features/admin/presentation/screens/admin_portal_screen.dart` → 7.
`grep -c "toString()" lib/features/admin/presentation/screens/admin_portal_screen.dart` → unchanged from before (these four are gone; other `.toString()` calls for parsing stay).

## Don't touch

- Distance, age, percentages, or badge counts (tab badges, chat search "1/10") — those are not "how much" numbers here.
- `AroundUProfileStat` layout, tabular figures, or any model.
- No new dependencies.

## STOP if

- The snippets in "Where" don't match the current code.
- `intl`'s `NumberFormat.decimalPatternDigits` is missing (check `intl: ^0.20.3` — it exists there).
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
