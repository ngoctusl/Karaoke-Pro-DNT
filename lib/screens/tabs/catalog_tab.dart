import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/vip_service.dart';
import '../vip_upgrade_screen.dart';
import '../../utils/formatters.dart';

class CatalogTab extends StatefulWidget {
  final List<KaraokeRoom> rooms;
  final List<StaffMember> staff;
  final List<MenuItemModel> menuItems;
  final VoidCallback onRefresh;

  const CatalogTab({
    super.key,
    required this.rooms,
    required this.staff,
    required this.menuItems,
    required this.onRefresh,
  });

  @override
  State<CatalogTab> createState() => _CatalogTabState();
}

class _CatalogTabState extends State<CatalogTab> with SingleTickerProviderStateMixin {
  static const List<String> _unitOptions = [
    'giờ',
    'phút',
    'block 15 phút',
    'block 30 phút',
    'lượt',
  ];
  late final TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _editRoom([KaraokeRoom? existing]) async {
    if (existing == null && !VipService.instance.state.value.isVip && widget.rooms.length >= kFreeMaxRooms) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Bản miễn phí chỉ cho phép tối đa $kFreeMaxRooms phòng. Nâng cấp VIP để thêm không giới hạn số phòng!',
      );
      return;
    }
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final rateCtrl = TextEditingController(
      text: existing != null ? existing.hourlyRate.round().toString() : '',
    );
    final deprCtrl = TextEditingController(
      text: existing != null && existing.depreciationRatePerHour > 0
          ? existing.depreciationRatePerHour.round().toString()
          : '',
    );
    String selectedUnit = existing != null && _unitOptions.contains(existing.unit)
        ? existing.unit
        : 'giờ';
    final noteCtrl = TextEditingController(text: existing?.note ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'Thêm phòng mới' : 'Chỉnh sửa phòng'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Tên phòng *')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: selectedUnit,
                  decoration: const InputDecoration(labelText: 'Đơn vị tính'),
                  items: _unitOptions
                      .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => selectedUnit = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: rateCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: 'Giá thu khách / $selectedUnit (VNĐ) *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: deprCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Giá khấu hao phòng / $selectedUnit (VNĐ)',
                    hintText: 'VD: 30000 (để tính lãi báo cáo)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(controller: noteCtrl, decoration: const InputDecoration(labelText: 'Ghi chú')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Hủy')),
            FilledButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                Navigator.of(ctx).pop(true);
              },
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      final rate = double.tryParse(rateCtrl.text.replaceAll(',', '').trim()) ?? 0;
      final depr = double.tryParse(deprCtrl.text.replaceAll(',', '').trim()) ?? 0;
      await DatabaseService.instance.saveRoom(KaraokeRoom(
        id: existing?.id,
        name: nameCtrl.text.trim(),
        hourlyRate: rate,
        depreciationRatePerHour: depr,
        unit: selectedUnit,
        note: noteCtrl.text.trim(),
      ));
      widget.onRefresh();
    }
  }

  Future<void> _editStaff([StaffMember? existing]) async {
    if (existing == null && !VipService.instance.state.value.isVip && widget.staff.length >= kFreeMaxStaff) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Bản miễn phí chỉ cho phép tối đa $kFreeMaxStaff nhân viên. Nâng cấp VIP để thêm không giới hạn nhân viên!',
      );
      return;
    }
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final rateCtrl = TextEditingController(
      text: existing != null ? existing.hourlyRate.round().toString() : '',
    );
    final hireCtrl = TextEditingController(
      text: existing != null && existing.hireRatePerHour > 0
          ? existing.hireRatePerHour.round().toString()
          : '',
    );
    String selectedUnit = existing != null && _unitOptions.contains(existing.unit)
        ? existing.unit
        : 'giờ';
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'Thêm nhân viên' : 'Chỉnh sửa nhân viên'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Tên nhân viên *')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: selectedUnit,
                  decoration: const InputDecoration(labelText: 'Đơn vị tính'),
                  items: _unitOptions
                      .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => selectedUnit = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: rateCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: 'Giá thu khách / $selectedUnit (VNĐ) *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: hireCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Giá thuê nhân viên / $selectedUnit (VNĐ)',
                    hintText: 'VD: 120000 (chi phí trả NV)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Số điện thoại')),
                const SizedBox(height: 10),
                TextField(controller: noteCtrl, decoration: const InputDecoration(labelText: 'Ghi chú')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Hủy')),
            FilledButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                Navigator.of(ctx).pop(true);
              },
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      final rate = double.tryParse(rateCtrl.text.replaceAll(',', '').trim()) ?? 0;
      final hire = double.tryParse(hireCtrl.text.replaceAll(',', '').trim()) ?? 0;
      await DatabaseService.instance.saveStaff(StaffMember(
        id: existing?.id,
        name: nameCtrl.text.trim(),
        hourlyRate: rate,
        hireRatePerHour: hire,
        unit: selectedUnit,
        phone: phoneCtrl.text.trim(),
        note: noteCtrl.text.trim(),
      ));
      widget.onRefresh();
    }
  }

  Future<void> _editMenuItem([MenuItemModel? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final priceCtrl = TextEditingController(
      text: existing != null ? existing.unitPrice.round().toString() : '',
    );
    final costCtrl = TextEditingController(
      text: existing != null && existing.costPrice > 0
          ? existing.costPrice.round().toString()
          : '',
    );
    final unitCtrl = TextEditingController(text: existing?.unit ?? 'lon');
    final qtyCtrl = TextEditingController(text: (existing?.stockQuantity ?? 50).toString());
    final noteCtrl = TextEditingController(text: existing?.note ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Thêm đồ ăn / đồ dùng' : 'Chỉnh sửa đồ ăn / đồ dùng'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Tên đồ ăn / đồ dùng *')),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: TextField(controller: priceCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Giá bán (VNĐ) *'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: costCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Giá gốc (VNĐ)'))),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: TextField(controller: unitCtrl, decoration: const InputDecoration(labelText: 'Đơn vị tính'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: qtyCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Số lượng tồn'))),
                ],
              ),
              const SizedBox(height: 10),
              TextField(controller: noteCtrl, decoration: const InputDecoration(labelText: 'Ghi chú')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Hủy')),
          FilledButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              Navigator.of(ctx).pop(true);
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );

    if (saved == true) {
      final price = double.tryParse(priceCtrl.text.replaceAll(',', '').trim()) ?? 0;
      final cost = double.tryParse(costCtrl.text.replaceAll(',', '').trim()) ?? 0;
      final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
      await DatabaseService.instance.saveMenuItem(MenuItemModel(
        id: existing?.id,
        name: nameCtrl.text.trim(),
        unitPrice: price,
        costPrice: cost,
        unit: unitCtrl.text.trim().isEmpty ? 'phần' : unitCtrl.text.trim(),
        stockQuantity: qty,
        note: noteCtrl.text.trim(),
      ));
      widget.onRefresh();
    }
  }

  Future<void> _confirmDelete(String title, Future<void> Function() onDelete) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận xóa'),
        content: Text('Bạn có chắc muốn xóa "$title" khỏi danh mục?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Hủy')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await onDelete();
      widget.onRefresh();
    }
  }

  Widget _catalogCard({
    required IconData icon,
    required Color iconBg,
    required Color iconFg,
    required String title,
    required String subtitle,
    required VoidCallback onEdit,
    required VoidCallback onDelete,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: ListTile(
        leading: CircleAvatar(backgroundColor: iconBg, child: Icon(icon, color: iconFg, size: 20)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280))),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(icon: const Icon(Icons.edit_outlined, size: 20), onPressed: onEdit),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Color(0xFFDC2626)),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VipState>(
      valueListenable: VipService.instance.state,
      builder: (context, vip, _) => Column(
      children: [
        Container(
          color: Colors.white,
          child: TabBar(
            controller: _tabCtrl,
            labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
            tabs: [
              Tab(text: 'Phòng (${widget.rooms.length})'),
              Tab(text: 'Nhân viên (${widget.staff.length})'),
              Tab(text: 'Đồ dùng (${widget.menuItems.length})'),
            ],
          ),
        ),
        if (!vip.isVip)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: const BoxDecoration(
              color: Color(0xFFFFFBEB),
              border: Border(bottom: BorderSide(color: Color(0xFFFDE68A))),
            ),
            child: Row(
              children: [
                const Icon(Icons.workspace_premium_rounded, size: 18, color: Color(0xFFD97706)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    vip.expiresAt != null && (widget.rooms.length > kFreeMaxRooms || widget.staff.length > kFreeMaxStaff)
                        ? 'Gói VIP đã hết hạn. Gia hạn VIP để mở khóa toàn bộ phòng & nhân viên.'
                        : 'Mở VIP để mở khóa nhiều chức năng khác.',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF92400E)),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => VipUpgradeScreen.show(context),
                  child: const Text('Nâng cấp VIP', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                ),
              ],
            ),
          ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildListWrapper(
                onAdd: () => _editRoom(),
                addLabel: 'Thêm phòng',
                itemCount: widget.rooms.length,
                itemBuilder: (_, i) {
                  final r = widget.rooms[i];
                  final locked = !vip.isVip && i >= kFreeMaxRooms;
                  return _catalogCard(
                    icon: locked ? Icons.lock_rounded : Icons.meeting_room_rounded,
                    iconBg: locked ? const Color(0xFFFEF3C7) : const Color(0xFFEEF2FF),
                    iconFg: locked ? const Color(0xFFD97706) : const Color(0xFF4F46E5),
                    title: locked ? '${r.name} (Khóa - VIP)' : r.name,
                    subtitle: '${formatVnd(r.hourlyRate)} / ${r.unit}'
                        '${r.depreciationRatePerHour > 0 ? ' • Khấu hao: ${formatVnd(r.depreciationRatePerHour)}/${r.unit}' : ''}'
                        '${r.note.isNotEmpty ? ' • ${r.note}' : ''}',
                    onEdit: () => locked
                        ? VipUpgradeScreen.show(context, reason: 'Phòng thứ ${i + 1} đang tạm khóa ở gói Free. Nâng cấp VIP để mở lại toàn bộ!')
                        : _editRoom(r),
                    onDelete: () => _confirmDelete(r.name, () => DatabaseService.instance.deleteRoom(r.id!)),
                  );
                },
              ),
              _buildListWrapper(
                onAdd: () => _editStaff(),
                addLabel: 'Thêm nhân viên',
                itemCount: widget.staff.length,
                itemBuilder: (_, i) {
                  final s = widget.staff[i];
                  final locked = !vip.isVip && i >= kFreeMaxStaff;
                  return _catalogCard(
                    icon: locked ? Icons.lock_rounded : Icons.person_rounded,
                    iconBg: locked ? const Color(0xFFFEF3C7) : const Color(0xFFFEF3C7),
                    iconFg: const Color(0xFFD97706),
                    title: locked ? '${s.name} (Khóa - VIP)' : s.name,
                    subtitle: '${formatVnd(s.hourlyRate)} / ${s.unit}'
                        '${s.hireRatePerHour > 0 ? ' • Thuê: ${formatVnd(s.hireRatePerHour)}/${s.unit}' : ''}'
                        '${s.phone.isNotEmpty ? ' • ${s.phone}' : ''}'
                        '${s.note.isNotEmpty ? ' • ${s.note}' : ''}',
                    onEdit: () => locked
                        ? VipUpgradeScreen.show(context, reason: 'Nhân viên thứ ${i + 1} đang tạm khóa ở gói Free. Nâng cấp VIP để mở lại toàn bộ!')
                        : _editStaff(s),
                    onDelete: () => _confirmDelete(s.name, () => DatabaseService.instance.deleteStaff(s.id!)),
                  );
                },
              ),
              _buildListWrapper(
                onAdd: () => _editMenuItem(),
                addLabel: 'Thêm đồ ăn / dùng',
                itemCount: widget.menuItems.length,
                itemBuilder: (_, i) {
                  final m = widget.menuItems[i];
                  return _catalogCard(
                    icon: Icons.local_bar_rounded,
                    iconBg: const Color(0xFFDCFCE7),
                    iconFg: const Color(0xFF15803D),
                    title: m.name,
                    subtitle: '${formatVnd(m.unitPrice)} / ${m.unit}'
                        '${m.costPrice > 0 ? ' • Gốc: ${formatVnd(m.costPrice)}' : ''}'
                        '  •  Tồn: ${m.stockQuantity} ${m.unit}',
                    onEdit: () => _editMenuItem(m),
                    onDelete: () => _confirmDelete(m.name, () => DatabaseService.instance.deleteMenuItem(m.id!)),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    ),
    );
  }

  Widget _buildListWrapper({
    required VoidCallback onAdd,
    required String addLabel,
    required int itemCount,
    required Widget Function(BuildContext, int) itemBuilder,
  }) {
    return Stack(
      children: [
        ListView.builder(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 88),
          itemCount: itemCount,
          itemBuilder: itemBuilder,
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded),
            label: Text(addLabel),
          ),
        ),
      ],
    );
  }
}
