import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../providers/app_provider.dart';
import '../services/task_reminder_service.dart';
import '../widgets/pro_upgrade_dialog.dart';
import '../widgets/premium_lock_banner.dart';
import '../widgets/upgrade_pro_modal.dart';
import '../theme/app_theme.dart';
import 'subject_details_screen.dart';
import 'subject_planner_screen.dart';

/// Studies Screen for WrindhaOS
/// 
/// Academic Organizer featuring:
/// - Academic Overview: Completed, Pending, Needs Attention
/// - Subjects List with progress (Max 2 subjects for Free users)
/// - Assignments, Exams & Study Tasks
/// - Live progress calculations
class StudiesScreen extends StatefulWidget {
  final String? highlightStudyItemId;
  const StudiesScreen({super.key, this.highlightStudyItemId});

  @override
  State<StudiesScreen> createState() => _StudiesScreenState();
}

class _StudiesScreenState extends State<StudiesScreen> {
  String _selectedFilter = 'ALL'; // 'ALL', 'ASSIGNMENT', 'EXAM', 'TASK'

  Color _getTypeColor(String type) {
    switch (type.toUpperCase()) {
      case 'EXAM':
        return Colors.redAccent;
      case 'ASSIGNMENT':
        return const Color(0xFF3B82F6);
      case 'TASK':
      default:
        return const Color(0xFF10B981);
    }
  }

  Widget _buildOverviewMetricCard(
    String title,
    String count,
    Color color,
    IconData icon,
    bool isDark,
    Color cardBg,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: isDark ? AppTheme.darkCardBorder : AppTheme.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 16, color: color),
              ),
              Text(
                count,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: isDark ? Colors.white : AppTheme.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String key, String label, bool isSelected, Color primaryColor) {
    return GestureDetector(
      onTap: () => setState(() => _selectedFilter = key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? primaryColor : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? primaryColor : Colors.grey.withOpacity(0.3),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            color: isSelected ? Colors.white : Colors.grey,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final provider = Provider.of<AppProvider>(context);
    final isPremium = provider.user.isPremium;
    final textPrimary = isDark ? AppTheme.darkTextPrimary : AppTheme.textPrimary;
    final textSecondary = isDark ? AppTheme.darkTextSecondary : AppTheme.textSecondary;
    final cardBg = isDark ? AppTheme.darkCardBg : AppTheme.cardSurface;
    final primaryColor = isDark ? AppTheme.darkPrimary : AppTheme.primaryAccent;

    final subjects = provider.subjects;
    final allStudyItems = provider.studyItems;

    final completedCount = allStudyItems.where((i) => i.isCompleted).length;
    final pendingCount = allStudyItems.where((i) => !i.isCompleted).length;
    final now = DateTime.now();
    final needsAttentionCount = allStudyItems
        .where((i) => !i.isCompleted && (i.dueDate.isBefore(now) || i.dueDate.difference(now).inDays <= 2))
        .length;

    final filteredItems = allStudyItems.where((item) {
      if (_selectedFilter == 'ALL') return true;
      return item.type.toUpperCase() == _selectedFilter;
    }).toList();

    return Scaffold(
      backgroundColor: isDark ? AppTheme.darkBg : AppTheme.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Academic Studies',
          style: TextStyle(color: textPrimary, fontWeight: FontWeight.w800),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Top Academic Overview Grid
            Row(
              children: [
                Expanded(
                  child: _buildOverviewMetricCard(
                    'Completed',
                    '$completedCount',
                    const Color(0xFF10B981),
                    Icons.check_circle_outline_rounded,
                    isDark,
                    cardBg,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildOverviewMetricCard(
                    'Pending',
                    '$pendingCount',
                    const Color(0xFF3B82F6),
                    Icons.pending_actions_rounded,
                    isDark,
                    cardBg,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildOverviewMetricCard(
                    'Attention',
                    '$needsAttentionCount',
                    const Color(0xFFF59E0B),
                    Icons.warning_amber_rounded,
                    isDark,
                    cardBg,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // 2. Subjects Section
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Your Subjects',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Tap any subject to view & add Units & Topics',
                        style: TextStyle(fontSize: 11, color: textSecondary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: () {
                    if (!provider.canAddSubject) {
                      ProUpgradeDialog.showSubjectLimitDialog(context);
                    } else {
                      _showAddSubjectDialog(context);
                    }
                  },
                  icon: Icon(!provider.canAddSubject ? Icons.lock_rounded : Icons.add_rounded, size: 16),
                  label: Text(
                    !provider.canAddSubject ? 'Add (Pro)' : 'Add Subject',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    minimumSize: const Size(0, 36),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    elevation: 1,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (subjects.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: isDark ? AppTheme.darkCardBorder : AppTheme.borderLight),
                ),
                child: Center(
                  child: Text('No subjects added yet. Tap (+ Add Subject) to start!', style: TextStyle(color: textSecondary)),
                ),
              )
            else
              Column(
                children: subjects.map((sub) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => SubjectDetailsScreen(
                            subjectName: sub.name,
                            subjectId: sub.id,
                          ),
                        ),
                      );
                    },
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: isDark ? AppTheme.darkCardBorder : AppTheme.borderLight),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: Color(sub.colorValue),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    sub.name,
                                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: textPrimary),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(Icons.arrow_forward_ios_rounded, size: 12, color: Colors.grey),
                                ],
                              ),
                              PopupMenuButton<String>(
                                icon: Icon(Icons.more_vert_rounded, size: 18, color: textSecondary),
                                onSelected: (val) {
                                  if (val == 'delete') {
                                    provider.deleteSubject(sub.id);
                                  }
                                },
                                itemBuilder: (ctx) => [
                                  const PopupMenuItem(
                                    value: 'delete',
                                    child: Row(children: [Icon(Icons.delete_outline, color: Colors.redAccent, size: 16), SizedBox(width: 8), Text('Delete')]),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Progress (Tap to open Units)', style: TextStyle(fontSize: 12, color: textSecondary, fontWeight: FontWeight.w500)),
                              Text('${(sub.progress * 100).round()}%', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textPrimary)),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: sub.progress,
                              minHeight: 6,
                              backgroundColor: isDark ? Colors.white10 : Colors.black12,
                              valueColor: AlwaysStoppedAnimation<Color>(Color(sub.colorValue)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            const SizedBox(height: 24),

            // 3. Study Items Header & Filter Chips
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Assignments & Exams',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: textPrimary),
                ),
                IconButton(
                  icon: Icon(Icons.add_circle_outline_rounded, color: primaryColor, size: 24),
                  onPressed: () {
                    if (subjects.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Please add a subject first before adding assignments/exams.')),
                      );
                    } else {
                      _showAddStudyItemDialog(context, subjects);
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Filter Chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip('ALL', 'All Items', _selectedFilter == 'ALL', primaryColor),
                  const SizedBox(width: 8),
                  _buildFilterChip('ASSIGNMENT', 'Assignments', _selectedFilter == 'ASSIGNMENT', primaryColor),
                  const SizedBox(width: 8),
                  _buildFilterChip('EXAM', 'Exams & Tests', _selectedFilter == 'EXAM', primaryColor),
                  const SizedBox(width: 8),
                  _buildFilterChip('TASK', 'Study Tasks', _selectedFilter == 'TASK', primaryColor),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 4. Study Items List
            if (filteredItems.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: isDark ? AppTheme.darkCardBorder : AppTheme.borderLight),
                ),
                child: Center(
                  child: Text('No study items found.', style: TextStyle(color: textSecondary)),
                ),
              )
            else
              Column(
                children: filteredItems.map((item) {
                  final isOverdue = !item.isCompleted && item.dueDate.isBefore(now);
                  final isDueSoon = !item.isCompleted && item.dueDate.difference(now).inDays <= 2;
                  final isHighlighted = widget.highlightStudyItemId != null &&
                      widget.highlightStudyItemId == item.id;

                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isHighlighted
                            ? const Color(0xFF0D5CE5)
                            : (isOverdue
                                ? Colors.redAccent.withOpacity(0.5)
                                : (isDark ? AppTheme.darkCardBorder : AppTheme.borderLight)),
                        width: isHighlighted ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: () => provider.toggleStudyItem(item.id),
                          child: Icon(
                            item.isCompleted ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                            color: item.isCompleted ? const Color(0xFF10B981) : Colors.grey,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  decoration: item.isCompleted ? TextDecoration.lineThrough : null,
                                  color: textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: _getTypeColor(item.type).withOpacity(0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      item.type,
                                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: _getTypeColor(item.type)),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      '${item.subjectName} • Due ${DateFormat('MMM d, h:mm a').format(item.dueDate.toLocal())}',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: isOverdue ? Colors.redAccent : (isDueSoon ? const Color(0xFFF59E0B) : textSecondary),
                                        fontWeight: isOverdue ? FontWeight.bold : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                  if (!item.isCompleted && item.dueDate.isAfter(now)) ...[
                                    const SizedBox(width: 4),
                                    const Icon(Icons.alarm_rounded, size: 13, color: Color(0xFF0D5CE5)),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Edit item & reminder',
                          icon: Icon(Icons.edit_outlined, size: 18, color: textSecondary),
                          onPressed: () => _showEditStudyItemDialog(context, subjects, item),
                        ),
                        IconButton(
                          icon: Icon(Icons.delete_outline_rounded, size: 18, color: textSecondary),
                          onPressed: () => provider.deleteStudyItem(item.id),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  void _showAddSubjectDialog(BuildContext context) {
    final nameCtrl = TextEditingController();
    int colorValue = const Color(0xFF0D5CE5).value;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Add Academic Subject', style: TextStyle(fontWeight: FontWeight.w800)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Subject Name (e.g. Mathematics, AI)', border: OutlineInputBorder()),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isNotEmpty) {
                  final provider = Provider.of<AppProvider>(context, listen: false);
                  if (!provider.canAddSubject) {
                    Navigator.pop(ctx);
                    ProUpgradeDialog.showSubjectLimitDialog(context);
                    return;
                  }
                  provider.addSubject(
                    StudySubject(
                      id: generateUuidV4(),
                      name: name,
                      colorValue: colorValue,
                    ),
                  );
                  Navigator.pop(ctx);
                }
              },
              child: const Text('Add Subject'),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddStudyItemDialog(BuildContext context, List<StudySubject> subjects) {
    final titleCtrl = TextEditingController();
    String type = 'ASSIGNMENT';
    String selectedSubId = subjects.first.id;
    DateTime dueDate = DateTime.now().add(const Duration(days: 3));
    DateTime? customReminderAt;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Add Study Item', style: TextStyle(fontWeight: FontWeight.w800)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Title / Description', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedSubId,
                  decoration: const InputDecoration(labelText: 'Subject', border: OutlineInputBorder()),
                  items: subjects.map((s) => DropdownMenuItem(value: s.id, child: Text(s.name))).toList(),
                  onChanged: (val) {
                    if (val != null) setDlgState(() => selectedSubId = val);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: type,
                  decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'ASSIGNMENT', child: Text('Assignment / Project')),
                    DropdownMenuItem(value: 'EXAM', child: Text('Exam / Quiz / Test')),
                    DropdownMenuItem(value: 'TASK', child: Text('Study Task / Revision')),
                  ],
                  onChanged: (val) {
                    if (val != null) setDlgState(() => type = val);
                  },
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () async {
                    final now = DateTime.now();
                    final first = now.subtract(const Duration(days: 30));
                    final last = now.add(const Duration(days: 365 * 2));
                    final init = dueDate.isBefore(first) ? now : (dueDate.isAfter(last) ? now : dueDate);
                    final pickedDate = await showDatePicker(
                      context: ctx,
                      initialDate: init,
                      firstDate: first,
                      lastDate: last,
                    );
                    if (pickedDate != null && ctx.mounted) {
                      final pickedTime = await showTimePicker(
                        context: ctx,
                        initialTime: TimeOfDay.fromDateTime(dueDate),
                      );
                      setDlgState(() {
                        dueDate = DateTime(
                          pickedDate.year,
                          pickedDate.month,
                          pickedDate.day,
                          pickedTime?.hour ?? dueDate.hour,
                          pickedTime?.minute ?? dueDate.minute,
                        );
                      });
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade400),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Row(
                            children: [
                              const Icon(Icons.event_available_rounded, size: 20, color: Color(0xFF0D5CE5)),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  DateFormat('MMM d, yyyy • h:mm a').format(dueDate),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down_rounded),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.notifications_active_outlined, size: 16),
                        label: Text(
                          customReminderAt != null
                              ? 'Alert: ${DateFormat('MMM d, h:mm a').format(customReminderAt!)}'
                              : 'Custom Alert (Optional)',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () async {
                          final now = DateTime.now();
                          final base = customReminderAt ?? now.add(const Duration(minutes: 10));
                          final pickedDate = await showDatePicker(
                            context: ctx,
                            initialDate: base.isBefore(now) ? now : base,
                            firstDate: DateTime(now.year, now.month, now.day),
                            lastDate: now.add(const Duration(days: 365 * 2)),
                          );
                          if (pickedDate == null || !ctx.mounted) return;
                          final pickedTime = await showTimePicker(
                            context: ctx,
                            initialTime: TimeOfDay.fromDateTime(base),
                          );
                          if (pickedTime == null) return;
                          setDlgState(() {
                            customReminderAt = DateTime(
                              pickedDate.year,
                              pickedDate.month,
                              pickedDate.day,
                              pickedTime.hour,
                              pickedTime.minute,
                            );
                          });
                        },
                      ),
                    ),
                    if (customReminderAt != null)
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => setDlgState(() => customReminderAt = null),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Smart reminders are automatically scheduled 1 hour & 30 minutes before the due time.',
                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final title = titleCtrl.text.trim();
                if (title.isNotEmpty) {
                  final provider = Provider.of<AppProvider>(context, listen: false);
                  final chosenSub = subjects.firstWhere((s) => s.id == selectedSubId);
                  provider.addStudyItem(
                    StudyItem(
                      id: generateUuidV4(),
                      subjectId: chosenSub.id,
                      subjectName: chosenSub.name,
                      title: title,
                      type: type,
                      dueDate: dueDate,
                    ),
                    customReminderAt: customReminderAt,
                  );
                  Navigator.pop(ctx);
                }
              },
              child: const Text('Add Item'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditStudyItemDialog(
    BuildContext context,
    List<StudySubject> subjects,
    StudyItem item,
  ) async {
    final titleCtrl = TextEditingController(text: item.title);
    String type = item.type.toUpperCase();
    if (!['ASSIGNMENT', 'EXAM', 'TASK'].contains(type)) type = 'ASSIGNMENT';
    String selectedSubId = subjects.any((s) => s.id == item.subjectId)
        ? item.subjectId
        : (subjects.isNotEmpty ? subjects.first.id : item.subjectId);
    DateTime dueDate = item.dueDate.isUtc ? item.dueDate.toLocal() : item.dueDate;
    DateTime? customReminderAt = await TaskReminderService()
        .getCustomReminder(ReminderModule.studies, item.id);

    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Edit Study Item', style: TextStyle(fontWeight: FontWeight.w800)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                if (subjects.isNotEmpty)
                  DropdownButtonFormField<String>(
                    value: selectedSubId,
                    decoration: const InputDecoration(labelText: 'Subject', border: OutlineInputBorder()),
                    items: subjects.map((s) => DropdownMenuItem(value: s.id, child: Text(s.name))).toList(),
                    onChanged: (val) {
                      if (val != null) setDlgState(() => selectedSubId = val);
                    },
                  ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: type,
                  decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'ASSIGNMENT', child: Text('Assignment / Project')),
                    DropdownMenuItem(value: 'EXAM', child: Text('Exam / Quiz / Test')),
                    DropdownMenuItem(value: 'TASK', child: Text('Study Task / Revision')),
                  ],
                  onChanged: (val) {
                    if (val != null) setDlgState(() => type = val);
                  },
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.event_available_rounded, size: 18),
                  label: Text(DateFormat('MMM d, yyyy • h:mm a').format(dueDate)),
                  onPressed: () async {
                    final now = DateTime.now();
                    final first = now.subtract(const Duration(days: 30));
                    final last = now.add(const Duration(days: 365 * 2));
                    final init = dueDate.isBefore(first) ? now : (dueDate.isAfter(last) ? now : dueDate);
                    final pickedDate = await showDatePicker(
                      context: ctx,
                      initialDate: init,
                      firstDate: first,
                      lastDate: last,
                    );
                    if (pickedDate != null && ctx.mounted) {
                      final pickedTime = await showTimePicker(
                        context: ctx,
                        initialTime: TimeOfDay.fromDateTime(dueDate),
                      );
                      setDlgState(() {
                        dueDate = DateTime(
                          pickedDate.year,
                          pickedDate.month,
                          pickedDate.day,
                          pickedTime?.hour ?? dueDate.hour,
                          pickedTime?.minute ?? dueDate.minute,
                        );
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.notifications_active_outlined, size: 16),
                        label: Text(
                          customReminderAt != null
                              ? 'Alert: ${DateFormat('MMM d, h:mm a').format(customReminderAt!)}'
                              : 'Custom Alert (Optional)',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () async {
                          final now = DateTime.now();
                          final base = customReminderAt ?? now.add(const Duration(minutes: 10));
                          final pickedDate = await showDatePicker(
                            context: ctx,
                            initialDate: base.isBefore(now) ? now : base,
                            firstDate: DateTime(now.year, now.month, now.day),
                            lastDate: now.add(const Duration(days: 365 * 2)),
                          );
                          if (pickedDate == null || !ctx.mounted) return;
                          final pickedTime = await showTimePicker(
                            context: ctx,
                            initialTime: TimeOfDay.fromDateTime(base),
                          );
                          if (pickedTime == null) return;
                          setDlgState(() {
                            customReminderAt = DateTime(
                              pickedDate.year,
                              pickedDate.month,
                              pickedDate.day,
                              pickedTime.hour,
                              pickedTime.minute,
                            );
                          });
                        },
                      ),
                    ),
                    if (customReminderAt != null)
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => setDlgState(() => customReminderAt = null),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final title = titleCtrl.text.trim();
                if (title.isNotEmpty) {
                  final provider = Provider.of<AppProvider>(context, listen: false);
                  final subMatch = subjects.where((s) => s.id == selectedSubId).firstOrNull;
                  provider.editStudyItem(
                    item.id,
                    title: title,
                    type: type,
                    subjectId: subMatch?.id ?? item.subjectId,
                    subjectName: subMatch?.name ?? item.subjectName,
                    dueDate: dueDate,
                    customReminderAt: customReminderAt,
                    updateCustomReminder: true,
                  );
                  Navigator.pop(ctx);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
