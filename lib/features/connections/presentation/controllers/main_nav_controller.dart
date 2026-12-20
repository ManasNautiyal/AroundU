import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared active navigation tab index for [MainLayout] so child views (such
/// as empty radar states) can navigate directly to Chats, Group Chats or Likes.
class MainNavTabController extends Notifier<int> {
  @override
  int build() => 0;

  void setTab(int index) {
    state = index;
  }
}

final mainNavTabProvider = NotifierProvider<MainNavTabController, int>(
  MainNavTabController.new,
);
