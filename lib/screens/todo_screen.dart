import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../providers/app_provider.dart';
import '../services/notification_service.dart';
import '../services/task_reminder_service.dart';
import '../theme/app_theme.dart';

class TodoScreen extends StatelessWidget {
  final VoidCallback? onNavigateToHome;
  final String? highlightTaskId;

  const TodoScreen({super.key, this.onNavigateToHome, this.highlightTaskId});

  String _formatTimeOfDay(TimeOfDay time) {
    final hour = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
    final minute = time.minute.toString().padLeft(2, '0');
    final period = time.period == DayPeriod.am ? 'AM' : 'PM';
    return '$hour:$minute $period';
  }

  String _formatDeadlineLabel(DateTime dt) {
    return 'Due ${DateFormat('MMM d, h:mm a').format(dt)}';
  }

  Future<DateTime?> _pickDateTime(
    BuildContext ctx, {
    DateTime? initial,
    required bool allowPastDay,
  }) async {
    final now = DateTime.now();
    final base = initial != null && !initial.isBefore(now)
        ? initial
        : now.add(const Duration(hours: 2));
    final firstDate =
        allowPastDay ? now.subtract(const Duration(days: 1)) : DateTime(now.year, now.month, now.day);
    final pickedDate = await showDatePicker(
      context: ctx,
      initialDate: base.isBefore(firstDate) ? firstDate : base,
      firstDate: firstDate,
      lastDate: now.add(const Duration(days: 365 * 5)),
    );
    if (pickedDate == null || !ctx.mounted) return null;
    final pickedTime = await showTimePicker(
      context: ctx,
      initialTime: TimeOfDay.fromDateTime(initial ?? base),
    );
    if (pickedTime == null) return null;
    return DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
  }

  Future<void> _notifyIfAlarmRestricted(BuildContext context) async {
    final notif = NotificationService();
    final enabled = await notif.areNotificationsEnabled();
    final exact = await notif.canScheduleExactAlarms();
    if (!context.mounted) return;
    if (!enabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Notifications are disabled in Android settings. Enable them to receive reminders.',
          ),
          backgroundColor: Colors.orange.shade800,
          action: SnackBarAction(
            label: 'Enable',
            textColor: Colors.white,
            onPressed: () => notif.openSystemNotificationSettings(),
          ),
        ),
      );
    } else if (!exact) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Reminder saved (approximate timing). Allow exact alarms for on-the-minute delivery.',
          ),
          backgroundColor: const Color(0xFF0D5CE5),
          action: SnackBarAction(
            label: 'Allow',
            textColor: Colors.white,
            onPressed: () => notif.requestExactAlarmPermissionIfNeeded(),
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Reminder scheduled with Android notifications.'),
          backgroundColor: Color(0xFF10B981),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<AppProvider>(context);
    final tasks = provider.todoTasks.where((t) => !t.isPriorityMatrixOnly).toList();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? AppTheme.darkBg : AppTheme.background,
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 20,
            color: isDark ? Colors.white : AppTheme.textPrimary,
          ),
          onPressed: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context);
            } else if (onNavigateToHome != null) {
              onNavigateToHome!();
            }
          },
        ),
        title: Text(
          'To-Do List',
          style: TextStyle(
            color: isDark ? Colors.white : AppTheme.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        centerTitle: false,
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'todo_fab',
        backgroundColor: isDark ? AppTheme.darkPrimary : AppTheme.primaryAccent,
        elevation: 4,
        shape: const CircleBorder(),
        child: const Icon(Icons.add, color: Colors.white, size: 28),
        onPressed: () => _showAddTaskDialog(context),
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'ACTIVE TASKS',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: Color(0xFF94A3B8),
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: tasks.isEmpty
                  ? Center(
                      child: Text(
                        'No tasks yet. Tap + to add one!',
                        style: TextStyle(
                          color: isDark ? Colors.white60 : Colors.black45,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: tasks.length,
                      itemBuilder: (context, index) {
                        final task = tasks[index];
                        return _buildTaskCard(context, provider, task);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTaskCard(BuildContext context, AppProvider provider, dynamic task) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final DateTime? deadline = TaskReminderService.resolveTaskDeadline(task);
    final isHighlighted =
        highlightTaskId != null && highlightTaskId == task.id;

    return Dismissible(
      key: Key(task.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) {
        provider.deleteTodoTask(task.id);
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.redAccent.withOpacity(0.9),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Icon(Icons.delete_outline, color: Colors.white, size: 26),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: task.isCompleted
              ? (isDark ? const Color(0xFF1E1F2B).withOpacity(0.5) : const Color(0xFFF1F5F9))
              : (isDark ? const Color(0xFF1E1F2B) : Colors.white),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isHighlighted
                ? const Color(0xFF0D5CE5)
                : (task.isCompleted
                    ? Colors.transparent
                    : (isDark ? Colors.white10 : const Color(0xFFE2E8F0))),
            width: isHighlighted ? 2 : 1,
          ),
          boxShadow: [
            if (!task.isCompleted && !isDark)
              BoxShadow(
                color: Colors.black.withOpacity(0.02),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
          ],
        ),
        child: Row(
          children: [
            GestureDetector(
              onTap: () => provider.toggleTodoTaskCompletion(task.id),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: task.isCompleted
                      ? (isDark ? AppTheme.darkIconGlow : AppTheme.personalGrowthIcon)
                      : Colors.transparent,
                  border: Border.all(
                    color: task.isCompleted
                        ? (isDark ? AppTheme.darkIconGlow : AppTheme.personalGrowthIcon)
                        : const Color(0xFF94A3B8),
                    width: 2,
                  ),
                ),
                child: task.isCompleted
                    ? const Icon(Icons.check, size: 16, color: Colors.white)
                    : null,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      decoration: task.isCompleted
                          ? TextDecoration.lineThrough
                          : TextDecoration.none,
                      color: task.isCompleted
                          ? const Color(0xFF94A3B8)
                          : (isDark ? Colors.white : const Color(0xFF1E293B)),
                    ),
                  ),
                  const SizedBox(height: 4),
                  FutureBuilder<DateTime?>(
                    future: task.isCompleted
                        ? Future.value(null)
                        : TaskReminderService()
                            .getCustomReminder(ReminderModule.todo, task.id as String),
                    builder: (context, snap) {
                      final customReminder = snap.data;
                      return Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            task.category,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: task.isCompleted
                                  ? const Color(0xFFCBD5E1)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                          if (deadline != null && !task.isCompleted)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.event_rounded,
                                  size: 13,
                                  color: Color(0xFFE87552),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  DateFormat('MMM d, h:mm a').format(deadline),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFFE87552),
                                  ),
                                ),
                              ],
                            ),
                          if (customReminder != null &&
                              customReminder.isAfter(DateTime.now()) &&
                              !task.isCompleted)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.notifications_active_rounded,
                                  size: 13,
                                  color: Color(0xFF0D5CE5),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  DateFormat('MMM d, h:mm a').format(customReminder),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0D5CE5),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: Icon(
                Icons.more_vert_rounded,
                size: 20,
                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              onSelected: (val) {
                if (val == 'edit') {
                  _showEditTaskDialog(context, provider, task);
                } else if (val == 'complete') {
                  provider.toggleTodoTaskCompletion(task.id);
                } else if (val == 'delete') {
                  provider.deleteTodoTask(task.id);
                }
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Row(
                    children: [
                      Icon(Icons.edit_outlined,
                          size: 18,
                          color: isDark
                              ? AppTheme.darkPrimary
                              : const Color(0xFF0D5CE5)),
                      const SizedBox(width: 8),
                      const Text('Edit'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'complete',
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_outline_rounded,
                          size: 18, color: Color(0xFF10B981)),
                      SizedBox(width: 8),
                      Text('Complete'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline_rounded,
                          size: 18, color: Colors.redAccent),
                      SizedBox(width: 8),
                      Text('Delete',
                          style: TextStyle(color: Colors.redAccent)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditTaskDialog(
    BuildContext context,
    AppProvider provider,
    dynamic task,
  ) async {
    final titleCtrl = TextEditingController(text: task.title as String);
    DateTime? selectedDeadline = TaskReminderService.resolveTaskDeadline(task);
    DateTime? selectedCustomReminder = await TaskReminderService()
        .getCustomReminder(ReminderModule.todo, task.id as String);

    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateDialog) => AlertDialog(
          title: const Text('Edit Task', style: TextStyle(fontWeight: FontWeight.bold)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Task Title',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.event_rounded, size: 16),
                        label: Text(
                          selectedDeadline != null
                              ? 'Due: ${DateFormat('MMM d, h:mm a').format(selectedDeadline!)}'
                              : 'Set Deadline (Optional)',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () async {
                          final picked = await _pickDateTime(
                            ctx,
                            initial: selectedDeadline,
                            allowPastDay: true,
                          );
                          if (picked != null) {
                            setStateDialog(() => selectedDeadline = picked);
                          }
                        },
                      ),
                    ),
                    if (selectedDeadline != null)
                      IconButton(
                        tooltip: 'Clear deadline',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () =>
                            setStateDialog(() => selectedDeadline = null),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.notifications_active_outlined, size: 16),
                        label: Text(
                          selectedCustomReminder != null
                              ? 'Remind: ${DateFormat('MMM d, h:mm a').format(selectedCustomReminder!)}'
                              : 'Custom Reminder (Optional)',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () async {
                          final picked = await _pickDateTime(
                            ctx,
                            initial: selectedCustomReminder ??
                                DateTime.now().add(const Duration(minutes: 10)),
                            allowPastDay: false,
                          );
                          if (picked != null) {
                            setStateDialog(() => selectedCustomReminder = picked);
                          }
                        },
                      ),
                    ),
                    if (selectedCustomReminder != null)
                      IconButton(
                        tooltip: 'Clear custom reminder',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () =>
                            setStateDialog(() => selectedCustomReminder = null),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                FocusScope.of(ctx).unfocus();
                Navigator.pop(ctx);
              },
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                FocusScope.of(ctx).unfocus();
                if (titleCtrl.text.trim().isNotEmpty) {
                  final hasReminder =
                      selectedDeadline != null || selectedCustomReminder != null;
                  if (selectedDeadline != null) {
                    final dt = selectedDeadline!;
                    provider.editTodoTask(
                      task.id as String,
                      titleCtrl.text.trim(),
                      task.priority as int? ?? 1,
                      task.category as String? ?? 'To-Do',
                      dueDate: dt,
                      dueTime: _formatTimeOfDay(TimeOfDay.fromDateTime(dt)),
                      dueDateLabel: _formatDeadlineLabel(dt),
                      customReminderAt: selectedCustomReminder,
                      updateCustomReminder: true,
                    );
                  } else {
                    provider.editTodoTask(
                      task.id as String,
                      titleCtrl.text.trim(),
                      task.priority as int? ?? 1,
                      task.category as String? ?? 'To-Do',
                      dueTime: '',
                      dueDateLabel: 'No Deadline',
                      customReminderAt: selectedCustomReminder,
                      updateCustomReminder: true,
                    );
                  }
                  Navigator.pop(ctx);
                  if (hasReminder && context.mounted) {
                    await _notifyIfAlarmRestricted(context);
                  }
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddTaskDialog(BuildContext context) {
    final titleController = TextEditingController();
    String category = 'To-Do';
    DateTime? selectedDeadline;
    DateTime? selectedCustomReminder;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppTheme.darkCardBg : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
                top: 24,
                left: 20,
                right: 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Add New Task',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: titleController,
                      autofocus: true,
                      style: TextStyle(color: isDark ? Colors.white : AppTheme.textPrimary),
                      decoration: InputDecoration(
                        hintText: 'Task Title',
                        hintStyle: TextStyle(color: isDark ? Colors.white60 : Colors.black45),
                        filled: true,
                        fillColor: isDark ? const Color(0xFF1E2235) : const Color(0xFFF1F5F9),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      value: category,
                      dropdownColor: isDark ? AppTheme.darkCardBg : Colors.white,
                      decoration: const InputDecoration(
                        labelText: 'Category',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'To-Do', child: Text('To-Do')),
                        DropdownMenuItem(value: 'General', child: Text('General')),
                        DropdownMenuItem(value: 'Career Roadmap', child: Text('Career Roadmap')),
                        DropdownMenuItem(value: 'Studies', child: Text('Studies')),
                        DropdownMenuItem(value: 'Personal Growth', child: Text('Personal Growth')),
                      ],
                      onChanged: (val) {
                        if (val != null) setState(() => category = val);
                      },
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.event_rounded, size: 18),
                            label: Text(
                              selectedDeadline != null
                                  ? 'Deadline: ${DateFormat('MMM d, h:mm a').format(selectedDeadline!)}'
                                  : 'Add Deadline (Optional)',
                              overflow: TextOverflow.ellipsis,
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () async {
                              final picked = await _pickDateTime(
                                ctx,
                                initial: selectedDeadline ??
                                    DateTime.now().add(const Duration(hours: 2)),
                                allowPastDay: false,
                              );
                              if (picked != null) {
                                setState(() => selectedDeadline = picked);
                              }
                            },
                          ),
                        ),
                        if (selectedDeadline != null)
                          IconButton(
                            tooltip: 'Remove deadline',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () =>
                                setState(() => selectedDeadline = null),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.alarm_add_rounded, size: 18),
                            label: Text(
                              selectedCustomReminder != null
                                  ? 'Custom Alert: ${DateFormat('MMM d, h:mm a').format(selectedCustomReminder!)}'
                                  : 'Custom Reminder Time (Optional)',
                              overflow: TextOverflow.ellipsis,
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () async {
                              final picked = await _pickDateTime(
                                ctx,
                                initial: selectedCustomReminder ??
                                    DateTime.now().add(const Duration(minutes: 10)),
                                allowPastDay: false,
                              );
                              if (picked != null) {
                                setState(() => selectedCustomReminder = picked);
                              }
                            },
                          ),
                        ),
                        if (selectedCustomReminder != null)
                          IconButton(
                            tooltip: 'Remove custom reminder',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () =>
                                setState(() => selectedCustomReminder = null),
                          ),
                      ],
                    ),
                    if (selectedDeadline != null || selectedCustomReminder != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, left: 4),
                        child: Text(
                          selectedDeadline != null && selectedCustomReminder != null
                              ? 'Alerts will fire at your custom time plus 1h & 30m before deadline (deduplicated).'
                              : (selectedDeadline != null
                                  ? 'Smart reminders will fire 1 hour & 30 minutes before deadline.'
                                  : 'An alert will fire at your exact custom reminder time.'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? AppTheme.darkTextSecondary : AppTheme.textSecondary,
                          ),
                        ),
                      ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0D5CE5),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                          FocusScope.of(ctx).unfocus();
                          if (titleController.text.trim().isNotEmpty) {
                            final hasReminder =
                                selectedDeadline != null || selectedCustomReminder != null;
                            if (selectedDeadline != null) {
                              final dt = selectedDeadline!;
                              Provider.of<AppProvider>(context, listen: false)
                                  .addTodoTask(
                                titleController.text.trim(),
                                category,
                                _formatDeadlineLabel(dt),
                                dueDate: dt,
                                dueTime: _formatTimeOfDay(TimeOfDay.fromDateTime(dt)),
                                customReminderAt: selectedCustomReminder,
                              );
                            } else {
                              Provider.of<AppProvider>(context, listen: false)
                                  .addTodoTask(
                                titleController.text.trim(),
                                category,
                                'No Deadline',
                                dueTime: '',
                                customReminderAt: selectedCustomReminder,
                              );
                            }
                            Navigator.pop(ctx);
                            if (hasReminder && context.mounted) {
                              await _notifyIfAlarmRestricted(context);
                            }
                          }
                        },
                        child: const Text(
                          'Save Task',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).then((_) {
      if (context.mounted) {
        FocusScope.of(context).unfocus();
      }
    });
  }
}
