// Unit tests for the skills REST client over a fake ServerAccess.

import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skills_package/skills.dart';

import 'fake_skills_server.dart';

void main() {
  group('SkillsClient', () {
    test('list returns skill summaries', () async {
      final server = FakeSkillsServer();
      server.stored['meeting_notes'] = const SkillDetail(
        id: 'meeting_notes',
        description: 'How to take meeting notes',
        text: '# Notes',
      );
      final client = SkillsClient(server);

      final skills = await client.list();

      expect(skills, hasLength(1));
      expect(skills.single.id, 'meeting_notes');
      expect(skills.single.description, 'How to take meeting notes');
      expect(server.requests.single.$1, 'GET');
      expect(server.requests.single.$2, '/api/v1/skills');
    });

    test('get returns the skill body and maps missing to SKILL_NOT_FOUND', () async {
      final server = FakeSkillsServer();
      server.stored['demo'] = const SkillDetail(
        id: 'demo',
        description: 'Demo skill',
        text: 'Do the thing.',
      );
      final client = SkillsClient(server);

      final detail = await client.get('demo');
      expect(detail.id, 'demo');
      expect(detail.description, 'Demo skill');
      expect(detail.text, 'Do the thing.');
      expect(server.requests.single.$2, '/api/v1/skills/demo');

      await expectLater(
        client.get('missing'),
        throwsA(
          isA<ServerAccessException>().having(
            (error) => error.code,
            'code',
            'SKILL_NOT_FOUND',
          ),
        ),
      );
    });

    test('put sends description and text, delete removes the skill', () async {
      final server = FakeSkillsServer();
      final client = SkillsClient(server);

      await client.put(
        'meeting_notes',
        description: 'Meeting notes',
        text: 'Write down decisions.',
      );
      expect(server.requests.single.$1, 'PUT');
      expect(server.requests.single.$2, '/api/v1/skills/meeting_notes');
      expect(server.requests.single.$3, <String, Object?>{
        'description': 'Meeting notes',
        'text': 'Write down decisions.',
      });
      expect(server.stored['meeting_notes']?.text, 'Write down decisions.');

      await client.delete('meeting_notes');
      expect(server.requests.last.$1, 'DELETE');
      expect(server.requests.last.$2, '/api/v1/skills/meeting_notes');
      expect(server.stored, isEmpty);
    });

    test('rejects an invalid skill id before any request', () async {
      final server = FakeSkillsServer();
      final client = SkillsClient(server);

      for (final bad in <String>['', 'Bad-Id', 'has space', 'a' * 101]) {
        await expectLater(
          client.put(bad, description: 'd', text: 't'),
          throwsA(
            isA<ServerAccessException>().having(
              (error) => error.code,
              'code',
              'VALIDATION_ERROR',
            ),
          ),
        );
        await expectLater(
          client.get(bad),
          throwsA(
            isA<ServerAccessException>().having(
              (error) => error.code,
              'code',
              'VALIDATION_ERROR',
            ),
          ),
        );
      }
      expect(isValidSkillId('meeting_notes_2'), isTrue);
      expect(server.requests, isEmpty);
    });
  });
}
