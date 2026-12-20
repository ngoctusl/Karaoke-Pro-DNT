import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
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
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final rateCtrl = TextEditingController(
      text: existing != null ? existing.hourlyRate.round().toString() : '',
    );
    final unitCtrl = TextEditingController(text: existing?.unit ?? 'giờ');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Thêm phòng mới' : 'Chỉnh sửa phòng'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Tên phòng *', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: rateCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Giá theo giờ (VNĐ) *', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: unitCtrl,
                decoration: const InputDecoration(labelText: 'Đơn vị tính', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Ghi chú', border: OutlineInputBorder()),
              ),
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
      final rate = double.tryParse(rateCtrl.text.replaceAll(',', '').trim()) ?? 0;
      await DatabaseService.instance.saveRoom(KaraokeRoom(
        id: existing?.id,
        name: nameCtrl.text.trim(),
        hourlyRate: rate,
        unit: unitCtrl.text.trim().isEmpty ? 'giờ' : unitCtrl.text.trim(),
        note: noteCtrl.text.trim(),
      ));
      widget.onRefresh();
    }
  }

  Future<void> _editStaff([StaffMember? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final rateCtrl = TextEditingController(
      text: existing != null ? existing.hourlyRate.round().toString() : '',
    );
    final unitCtrl = TextEditingController(text: existing?.unit ?? 'giờ');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Thêm nhân viên' : 'Chỉnh sửa nhân viên'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Tên nhân viên *', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: rateCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Giá theo giờ (VNĐ) *', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: unitCtrl,
                decoration: const InputDecoration(labelText: 'Đơn vị tính', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Số điện thoại', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Ghi chú', border: OutlineInputBorder()),
              ),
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
      final rate = double.tryParse(rateCtrl.text.replaceAll(',', '').trim()) ?? 0;
      await DatabaseService.instance.saveStaff(StaffMember(
        id: existing?.id,
        name: nameCtrl.text.trim(),
        hourlyRate: rate,
        unit: unitCtrl.text.trim().isEmpty ? 'giờ' : unitCtrl.text.trim(),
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
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Tên đồ ăn / đồ dùng *', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Giá bán (VNĐ) *', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: unitCtrl,
                      decoration: const InputDecoration(labelText: 'Đơn vị tính', border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Số lượng tồn', border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Ghi chú', border: OutlineInputBorder()),
              ),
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
      final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
      await DatabaseService.instance.saveMenuItem(MenuItemModel(
        id: existing?.id,
        name: nameCtrl.text.trim(),
        unitPrice: price,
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

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TabBar(
          controller: _tabCtrl,
          tabs: [
            Tab(text: 'Phòng (${widget.rooms.length})'),
            Tab(text: 'Nhân viên (${widget.staff.length})'),
            Tab(text: 'Đồ ăn/dùng (${widget.menuItems.length})'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              // Rooms CRUD
              _buildListWrapper(
                onAdd: () => _editRoom(),
                addLabel: 'Thêm phòng',
                itemCount: widget.rooms.length,
                itemBuilder: (_, i) {
                  final r = widget.rooms[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.meeting_room_rounded)),
                      title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('${formatVnd(r.hourlyRate)} / ${r.unit}${r.note.isNotEmpty ? ' • ${r.note}' : ''}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(icon: const Icon(Icons.edit_rounded), onPressed: () => _editRoom(r)),
                          IconButton(
                            icon: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
                            onPressed: () => _confirmDelete(r.name, () => DatabaseService.instance.deleteRoom(r.id!)),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              // Staff CRUD
              _buildListWrapper(
                onAdd: () => _editStaff(),
                addLabel: 'Thêm nhân viên',
                itemCount: widget.staff.length,
                itemBuilder: (_, i) {
                  final s = widget.staff[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.person_rounded)),
                      title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        '${formatVnd(s.hourlyRate)} / ${s.unit}'
                        '${s.phone.isNotEmpty ? ' • ${s.phone}' : ''}'
                        '${s.note.isNotEmpty ? ' • ${s.note}' : ''}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(icon: const Icon(Icons.edit_rounded), onPressed: () => _editStaff(s)),
                          IconButton(
                            icon: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
                            onPressed: () => _confirmDelete(s.name, () => DatabaseService.instance.deleteStaff(s.id!)),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              // Menu Items CRUD
              _buildListWrapper(
                onAdd: () => _editMenuItem(),
                addLabel: 'Thêm đồ ăn / đồ dùng',
                itemCount: widget.menuItems.length,
                itemBuilder: (_, i) {
                  final m = widget.menuItems[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.local_bar_rounded)),
                      title: Text(m.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('${formatVnd(m.unitPrice)} / ${m.unit}  •  Tồn kho: ${m.stockQuantity} ${m.unit}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(icon: const Icon(Icons.edit_rounded), onPressed: () => _editMenuItem(m)),
                          IconButton(
                            icon: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
                            onPressed: () => _confirmDelete(m.name, () => DatabaseService.instance.deleteMenuItem(m.id!)),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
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
