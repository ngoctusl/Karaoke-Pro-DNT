import 'package:flutter/material.dart';
import '../utils/formatters.dart';

/// Compact inline selector allowing the owner to set a custom start DateTime
/// (past or future) immediately when opening a room or assigning a staff member.
/// `selectedTime == null` means "Bây giờ" (uses `DateTime.now()` on submit).
class StartTimePickerCard extends StatelessWidget {
  final String label;
  final DateTime? selectedTime;
  final ValueChanged<DateTime?> onChanged;
  final String? subtitleHint;

  const StartTimePickerCard({
    super.key,
    required this.label,
    required this.selectedTime,
    required this.onChanged,
    this.subtitleHint,
  });

  DateTime _stripSeconds(DateTime dt) =>
      DateTime(dt.year, dt.month, dt.day, dt.hour, dt.minute);

  Future<void> _pickTime(BuildContext context) async {
    final base = selectedTime ?? DateTime.now();
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t != null) {
      onChanged(DateTime(base.year, base.month, base.day, t.hour, t.minute));
    }
  }

  Future<void> _pickDate(BuildContext context) async {
    final base = selectedTime ?? DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d != null) {
      onChanged(DateTime(d.year, d.month, d.day, base.hour, base.minute));
    }
  }

  void _shiftMinutes(int delta) {
    final base = selectedTime ?? DateTime.now();
    onChanged(_stripSeconds(base.add(Duration(minutes: delta))));
  }

  @override
  Widget build(BuildContext context) {
    final isCustom = selectedTime != null;
    final displayText = isCustom
        ? formatDateTime(selectedTime!)
        : 'Bây giờ (${formatTime(DateTime.now())})';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: isCustom ? const Color(0xFFEEF2FF) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCustom ? const Color(0xFFA5B4FC) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.schedule_rounded,
                size: 18,
                color: isCustom ? const Color(0xFF4F46E5) : const Color(0xFF475569),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      displayText,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: isCustom
                            ? const Color(0xFF3730A3)
                            : const Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Chọn ngày',
                onPressed: () => _pickDate(context),
                icon: const Icon(Icons.calendar_today_rounded, size: 18),
                visualDensity: VisualDensity.compact,
              ),
              FilledButton.tonalIcon(
                onPressed: () => _pickTime(context),
                icon: const Icon(Icons.access_time_rounded, size: 16),
                label: const Text('Chọn giờ'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
            ],
          ),
          if (subtitleHint != null) ...[
            const SizedBox(height: 3),
            Text(
              subtitleHint!,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
          ],
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Bây giờ', style: TextStyle(fontSize: 12)),
                  selected: !isCustom,
                  onSelected: (_) => onChanged(null),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                const SizedBox(width: 6),
                for (final delta in const [-30, -15, -10, -5, 5, 10, 15]) ...[
                  ActionChip(
                    label: Text(
                      delta > 0 ? '+${delta}p' : '${delta}p',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: () => _shiftMinutes(delta),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
