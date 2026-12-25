import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/students/domain/student_note.dart';

void main() {
  group('Step 5.3-A StudentNote Domain Model', () {
    test('creates StudentNote and converts to/from JSON accurately', () {
      final createdAt = DateTime.utc(2026, 12, 18, 10, 0, 0);
      final updatedAt = DateTime.utc(2026, 12, 18, 12, 30, 0);

      final note = StudentNote(
        id: 'note-1',
        studentId: 'stu-1',
        authorId: 'u-1',
        content: 'طالب مجتهد ومنضبط في الحصة.',
        createdAt: createdAt,
        updatedAt: updatedAt,
      );

      expect(note.id, 'note-1');
      expect(note.studentId, 'stu-1');
      expect(note.authorId, 'u-1');
      expect(note.content, 'طالب مجتهد ومنضبط في الحصة.');
      expect(note.createdAt, createdAt);
      expect(note.updatedAt, updatedAt);

      final json = note.toJson();
      expect(json['id'], 'note-1');
      expect(json['student_id'], 'stu-1');
      expect(json['author_id'], 'u-1');
      expect(json['content'], 'طالب مجتهد ومنضبط في الحصة.');

      final parsed = StudentNote.fromJson(json);
      expect(parsed.id, note.id);
      expect(parsed.studentId, note.studentId);
      expect(parsed.authorId, note.authorId);
      expect(parsed.content, note.content);
      expect(parsed.createdAt, createdAt);
      expect(parsed.updatedAt, updatedAt);
    });
  });
}
