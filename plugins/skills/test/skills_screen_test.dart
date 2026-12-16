// Widget tests for the server skills editor and its markdown dialog.

import 'dart:typed_data';

import 'package:aiui_sdk/aiui_sdk.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skills_package/skills.dart';

import 'fake_skills_server.dart';

Future<void> _pump(
  WidgetTester tester,
  ServerAccess? access, {
  SkillsFilePicker? filePicker,
}) async {
  tester.view.physicalSize = const Size(900, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      home: Scaffold(
        body: SkillsScreen(access: access, filePicker: filePicker),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lists server skills without a default selector', (tester) async {
    final server = FakeSkillsServer()
      ..stored['meeting_notes'] = const SkillDetail(
        id: 'meeting_notes',
        description: 'How to take meeting notes',
        text: '# Notes',
      )
      ..stored['standup'] = const SkillDetail(
        id: 'standup',
        description: 'Daily standup summary',
        text: '# Standup',
      );

    await _pump(tester, server);

    expect(find.byKey(const Key('skills-list')), findsOneWidget);
    expect(find.byKey(const Key('skills-row-meeting_notes')), findsOneWidget);
    expect(find.text('How to take meeting notes'), findsOneWidget);
    expect(find.byKey(const Key('skills-row-standup')), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
  });

  testWidgets('adds a skill and rejects an invalid id', (tester) async {
    final server = FakeSkillsServer();
    await _pump(tester, server);
    expect(find.byKey(const Key('skills-empty')), findsOneWidget);

    await tester.tap(find.byKey(const Key('skills-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('skills-edit-dialog')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('skills-edit-id')), 'Bad Id');
    await tester.enterText(
      find.byKey(const Key('skills-edit-description')),
      'Meeting notes',
    );
    await tester.tap(find.byKey(const Key('skills-edit-save')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Use only lowercase letters, digits and underscores (1-100 characters).',
      ),
      findsOneWidget,
    );
    expect(server.requests.where((r) => r.$1 == 'PUT'), isEmpty);

    await tester.enterText(
      find.byKey(const Key('skills-edit-id')),
      'meeting_notes',
    );
    await tester.enterText(
      find.byKey(const Key('skills-edit-body')),
      'Write down decisions.',
    );
    await tester.tap(find.byKey(const Key('skills-edit-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('skills-edit-dialog')), findsNothing);
    expect(server.stored['meeting_notes']?.text, 'Write down decisions.');
    final put = server.requests.singleWhere((r) => r.$1 == 'PUT');
    expect(put.$2, '/api/v1/skills/meeting_notes');
    expect(find.byKey(const Key('skills-row-meeting_notes')), findsOneWidget);
    expect(find.text('Saved.'), findsOneWidget);
  });

  testWidgets('edits an existing skill and keeps its id stable', (
    tester,
  ) async {
    final server = FakeSkillsServer()
      ..stored['demo'] = const SkillDetail(
        id: 'demo',
        description: 'Old description',
        text: 'Old body',
      );
    await _pump(tester, server);

    await tester.tap(find.byKey(const Key('skills-edit-demo')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('skills-edit-dialog')), findsOneWidget);
    final idField = tester.widget<TextField>(
      find.byKey(const Key('skills-edit-id')),
    );
    expect(idField.readOnly, isTrue);
    final descriptionField = tester.widget<TextField>(
      find.byKey(const Key('skills-edit-description')),
    );
    expect(descriptionField.controller!.text, 'Old description');

    await tester.enterText(
      find.byKey(const Key('skills-edit-description')),
      'New description',
    );
    await tester.enterText(find.byKey(const Key('skills-edit-body')), 'New body');
    await tester.tap(find.byKey(const Key('skills-edit-save')));
    await tester.pumpAndSettle();

    expect(server.stored['demo']?.description, 'New description');
    expect(server.stored['demo']?.text, 'New body');
    expect(find.text('New description'), findsOneWidget);
    expect(
      server.requests.where((r) => r.$1 == 'PUT').single.$2,
      '/api/v1/skills/demo',
    );
  });

  testWidgets('deletes a skill only after confirmation', (tester) async {
    final server = FakeSkillsServer()
      ..stored['demo'] = const SkillDetail(
        id: 'demo',
        description: 'Demo',
        text: 'Body',
      );
    await _pump(tester, server);

    await tester.tap(find.byKey(const Key('skills-delete-demo')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('skills-delete-confirm')), findsOneWidget);
    await tester.tap(find.byKey(const Key('skills-delete-cancel')));
    await tester.pumpAndSettle();
    expect(server.stored.containsKey('demo'), isTrue);

    await tester.tap(find.byKey(const Key('skills-delete-demo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('skills-delete-apply')));
    await tester.pumpAndSettle();

    expect(server.stored, isEmpty);
    expect(find.byKey(const Key('skills-row-demo')), findsNothing);
    expect(find.byKey(const Key('skills-empty')), findsOneWidget);
    expect(
      server.requests.where((r) => r.$1 == 'DELETE').single.$2,
      '/api/v1/skills/demo',
    );
  });

  testWidgets('shows the unavailable notice without origin or token', (
    tester,
  ) async {
    final noOrigin = FakeSkillsServer()..origin = null;
    await _pump(tester, noOrigin);
    expect(find.byKey(const Key('skills-server-unavailable')), findsOneWidget);
    expect(
      find.text('Sign in to a server to manage its skills.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('skills-add')), findsNothing);
    expect(noOrigin.requests, isEmpty);

    final noToken = FakeSkillsServer(initialToken: null);
    await _pump(tester, noToken);
    expect(find.byKey(const Key('skills-server-unavailable')), findsOneWidget);
    expect(noToken.requests, isEmpty);

    // Client mode is an explicit placeholder in stage 1.
    await tester.tap(find.text('Client'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('skills-client-placeholder')), findsOneWidget);
  });

  testWidgets('maps a failed list request to a user-facing message', (
    tester,
  ) async {
    final server = FakeSkillsServer()
      ..listError = const ServerAccessException(
        'UNAUTHORIZED',
        'expired token',
        statusCode: 401,
      );
    await _pump(tester, server);

    expect(find.byKey(const Key('skills-error')), findsOneWidget);
    expect(
      find.text('Sign in to the server to manage skills.'),
      findsOneWidget,
    );
  });

  testWidgets('skillsErrorText maps server codes', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        home: Builder(
          builder: (ctx) {
            context = ctx;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(
      skillsErrorText(
        context,
        const ServerAccessException('SKILL_NOT_FOUND', 'x', statusCode: 404),
      ),
      'The skill was not found on the server.',
    );
    expect(
      skillsErrorText(
        context,
        const ServerAccessException('VALIDATION_ERROR', 'x', statusCode: 422),
      ),
      contains('Invalid skill'),
    );
    expect(
      skillsErrorText(
        context,
        const ServerAccessException('UNAUTHORIZED', 'x', statusCode: 401),
      ),
      'Sign in to the server to manage skills.',
    );
    expect(
      skillsErrorText(
        context,
        const ServerAccessException('ANY', 'x', statusCode: 413),
      ),
      'The skill is too large for the server limit.',
    );
    expect(
      skillsErrorText(
        context,
        const ServerAccessException('network_error', 'x'),
      ),
      'The server could not be reached.',
    );
  });

  testWidgets('edit dialog previews markdown and loads a file', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                key: const Key('open-dialog'),
                onPressed: () => showDialog<SkillEditResult>(
                  context: context,
                  builder: (dialogContext) => SkillsEditDialog(
                    title: 'Edit skill',
                    initial: const SkillDetail(
                      id: 'demo',
                      description: 'Demo',
                      text: '# Title',
                    ),
                    existingIds: const <String>{},
                    filePicker: () async =>
                        Uint8List.fromList('# From file'.codeUnits),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-dialog')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('skills-from-file')));
    await tester.pumpAndSettle();
    final body = tester.widget<TextField>(
      find.byKey(const Key('skills-edit-body')),
    );
    expect(body.controller!.text, '# From file');

    await tester.tap(find.byKey(const Key('skills-preview-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('skills-preview')), findsOneWidget);
    expect(find.byKey(const Key('skills-edit-body')), findsNothing);
    expect(find.textContaining('From file'), findsWidgets);
  });
}
