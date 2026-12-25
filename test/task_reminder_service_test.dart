import 'package:flutter_test/flutter_test.dart';
import 'package:productivity_app/models/models.dart';
import 'package:productivity_app/services/task_reminder_service.dart';

void main() {
  group('Central TaskReminderService Tests', () {
    test('generates stable, non-negative, collision-free IDs across modules and offsets', () {
      const sameId = 'abc-12345';
      final todo1hA = TaskReminderService.reminderIdForModule(ReminderModule.todo, sameId, ReminderOffsetType.oneHour);
      final todo1hB = TaskReminderService.reminderIdForModule(ReminderModule.todo, sameId, ReminderOffsetType.oneHour);
      final todo30m = TaskReminderService.reminderIdForModule(ReminderModule.todo, sameId, ReminderOffsetType.thirtyMinutes);
      final todoCustom = TaskReminderService.reminderIdForModule(ReminderModule.todo, sameId, ReminderOffsetType.custom);
      final study1h = TaskReminderService.reminderIdForModule(ReminderModule.studies, sameId, ReminderOffsetType.oneHour);
      final pm1h = TaskReminderService.reminderIdForModule(ReminderModule.priorityMatrix, sameId, ReminderOffsetType.oneHour);
      final org1h = TaskReminderService.reminderIdForModule(ReminderModule.organizeMatrix, sameId, ReminderOffsetType.oneHour);
      final cal1h = TaskReminderService.reminderIdForModule(ReminderModule.calendar, sameId, ReminderOffsetType.oneHour);

      expect(todo1hA, equals(todo1hB));
      final uniqueIds = {todo1hA, todo30m, todoCustom, study1h, pm1h, org1h, cal1h};
      expect(uniqueIds.length, equals(7));
      for (final id in uniqueIds) {
        expect(id, greaterThanOrEqualTo(0));
        expect(id, lessThan(2147483647));
      }
    });

    test('normalizes module names consistently', () {
      expect(TaskReminderService.normalizeModule('task'), ReminderModule.todo);
      expect(TaskReminderService.normalizeModule('todo'), ReminderModule.todo);
      expect(TaskReminderService.normalizeModule('study'), ReminderModule.studies);
      expect(TaskReminderService.normalizeModule('study_item'), ReminderModule.studies);
      expect(TaskReminderService.normalizeModule('priority_matrix'), ReminderModule.priorityMatrix);
      expect(TaskReminderService.normalizeModule('organize_matrix'), ReminderModule.organizeMatrix);
      expect(TaskReminderService.normalizeModule('event'), ReminderModule.calendar);
      expect(TaskReminderService.normalizeModule('calendar'), ReminderModule.calendar);
    });

    test('deduplicates times within 60 seconds', () {
      final base = DateTime(2026, 12, 25, 17, 0, 0);
      expect(TaskReminderService.isDuplicateTime(base, base.add(const Duration(seconds: 30))), isTrue);
      expect(TaskReminderService.isDuplicateTime(base, base.add(const Duration(seconds: 60))), isFalse);
      expect(TaskReminderService.isDuplicateTime(base, base.add(const Duration(minutes: 30))), isFalse);
    });

    test('resolves 12h/24h deadlines and converts UTC dates to local', () {
      final utcDate = DateTime.utc(2026, 12, 25, 12, 30);
      final task12 = Task(
        id: 't1',
        title: 'Report',
        category: 'To-Do',
        dueDateLabel: 'Due Dec 25, 6:00 PM',
        dueDate: utcDate,
        dueTime: '06:00 PM',
      );
      final local = utcDate.toLocal();
      expect(
        TaskReminderService.resolveTaskDeadline(task12),
        equals(DateTime(local.year, local.month, local.day, 18, 0)),
      );

      final task24 = Task(
        id: 't2',
        title: 'Review',
        category: 'Priority Matrix',
        dueDateLabel: 'Today',
        dueDate: DateTime(2026, 12, 25),
        dueTime: '20:30',
      );
      expect(
        TaskReminderService.resolveTaskDeadline(task24),
        equals(DateTime(2026, 12, 25, 20, 30)),
      );
    });

    test('returns null for missing, legacy active, or completed tasks', () {
      final noDeadline = Task(
        id: 't3',
        title: 'Backlog',
        category: 'To-Do',
        dueDateLabel: 'No Deadline',
        dueDate: DateTime(2026, 12, 25),
        dueTime: '',
      );
      final legacyActive = Task(
        id: 't4',
        title: 'Legacy',
        category: 'To-Do',
        dueDateLabel: 'Active',
        dueDate: DateTime(2026, 12, 25),
        dueTime: '05:00 PM',
      );
      final completed = Task(
        id: 't5',
        title: 'Done',
        category: 'To-Do',
        dueDateLabel: 'Due Dec 25, 6:00 PM',
        dueDate: DateTime(2026, 12, 25),
        dueTime: '06:00 PM',
        isCompleted: true,
      );

      expect(TaskReminderService.resolveTaskDeadline(noDeadline), isNull);
      expect(TaskReminderService.resolveTaskDeadline(legacyActive), isNull);
      expect(TaskReminderService.resolveTaskDeadline(completed), isNull);
    });

    test('Task.fromJson and StudyItem.fromJson convert UTC timestamps to local', () {
      final task = Task.fromJson({
        'id': 'u1',
        'title': 'UTC Task',
        'due_date': '2026-12-25T12:00:00Z',
        'due_date_label': 'Today',
        'due_time': '05:30 PM',
      });
      final study = StudyItem.fromJson({
        'id': 's1',
        'subject_id': 'sub1',
        'subject_name': 'Math',
        'title': 'Final Exam',
        'type': 'EXAM',
        'due_at': '2026-12-26T09:00:00Z',
      });
      expect(task.dueDate.isUtc, isFalse);
      expect(study.dueDate.isUtc, isFalse);
    });
  });
}
