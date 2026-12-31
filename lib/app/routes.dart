import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/home.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/calls/controller.dart';
import 'package:linyu/features/chats/chat.dart';
import 'package:linyu/features/contacts/announcements.dart';
import 'package:linyu/features/contacts/contacts.dart';
import 'package:linyu/features/contacts/person.dart';
import 'package:linyu/features/drive/drive.dart';
import 'package:linyu/features/drive/recycle.dart';
import 'package:linyu/features/moments/compose.dart';
import 'package:linyu/features/moments/feed.dart';
import 'package:linyu/features/profile/profile.dart';
import 'package:linyu/features/search/chat_search.dart';
import 'package:linyu/features/search/search_page.dart';
import 'package:linyu/features/settings/preferences.dart';
import 'package:linyu/features/settings/storage_page.dart';

// Use Flutter's MaterialPage explicitly. Router auto-detection can fall
// back to NoTransitionPage when its Material package differs from the app.
GoRoute _page(String path, Widget Function(GoRouterState) build) => GoRoute(
  path: path,
  pageBuilder: (_, state) => MaterialPage<void>(
    key: state.pageKey,
    name: state.uri.toString(),
    arguments: state.extra,
    restorationId: state.pageKey.value,
    // The call overlay sits above the Navigator. Predictive back must not
    // remove the page behind it while a call is in progress.
    child: Consumer(
      child: build(state),
      builder: (_, ref, child) {
        final calls = ref.watch(callsProvider);
        return ListenableBuilder(
          listenable: calls,
          child: child,
          builder: (_, page) => PopScope(canPop: !calls.coversApp, child: page!),
        );
      },
    ),
  ),
);

GoRouter buildRouter() => GoRouter(
  routes: [
    _page('/', (_) => const Home()),
    for (final entry in <String, Widget>{
      'find': const PersonPicker(mode: 'find'),
      'select': const PersonPicker(),
      'requests': const Requests(mode: 'requests'),
      'notices': const Requests(mode: 'notices'),
      'search': const SearchPage(),
      'history': const SearchPage(history: true),
      'profile': const Profile(pushed: true),
      'settings': const Settings(),
      'settings/notifications': const NotificationSettings(),
      'settings/storage': const StoragePage(),
      'settings/server': const ServerSettings(),
      'stickers': const StickerLibrary(),
      'compose': const Compose(),
      'recycle': const RecycleBin(),
    }.entries)
      _page('/${entry.key}', (_) => entry.value),
    _page(
      '/forward',
      (s) => switch (s.extra) {
        (message: final Message m, sourceSession: final String session) => PersonPicker(
          message: m,
          sourceSession: session,
        ),
        _ => PersonPicker(message: s.extra! as Message),
      },
    ),
    _page(
      '/file',
      (s) => switch (s.extra) {
        (message: final Message m, sourceSession: final String session) => FileDetail(
          m.file!,
          source: (message: m, sourceSession: session),
        ),
        _ => FileDetail(s.extra! as DriveFile),
      },
    ),
    _page('/chat/:id', (s) => Chat(s.pathParameters['id']!, target: s.extra as int?)),
    for (final page in [
      'person',
      'post',
      'announcements',
      'invite',
      'remove',
      'history',
      'timeline',
    ])
      _page('/$page/:id', (s) {
        final id = s.pathParameters['id']!;
        return switch (page) {
          'person' => Person(id),
          'post' => PostDetail(int.parse(id), focus: s.extra == true),
          'announcements' => Announcements(id),
          'invite' || 'remove' => PersonPicker(id: id, mode: page),
          'history' => SearchPage(id: id, history: true, initial: s.extra as HistoryQuery?),
          'timeline' => Feed(owner: id),
          _ => const Home(),
        };
      }),
  ],
);
