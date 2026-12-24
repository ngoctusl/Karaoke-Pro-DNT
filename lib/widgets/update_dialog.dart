import 'dart:ui';
import 'package:flutter/material.dart';
import '../app_version.dart';
import '../services/update_service.dart';

class UpdateDialog extends StatelessWidget {
  const UpdateDialog({super.key});

  static String _cleanNotes(String raw) {
    return UpdateService.extractLatestReleaseNotes(raw);
  }

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const UpdateDialog(),
    );
  }

  String _formatMb(int bytes) {
    if (bytes <= 0) return '';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _installNow(BuildContext context) async {
    try {
      final res = await UpdateService.instance.installReadyApk();
      if (!context.mounted) return;
      if (res == 'NEED_PERMISSION') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Vui lòng bật "Cho phép cài đặt ứng dụng từ nguồn này" rồi bấm Cài đặt ngay.'),
          ),
        );
      } else if (res == 'MISSING' || res == 'CORRUPT') {
        await UpdateService.instance.redownloadLatestApk();
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không thể mở trình cài đặt: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppUpdateDownloadState>(
      valueListenable: UpdateService.instance.downloadState,
      builder: (context, st, _) {
        Widget body;
        final List<Widget> actions = [];
        final cleanNotes = (st.releaseNotes != null && st.releaseNotes!.isNotEmpty)
            ? _cleanNotes(st.releaseNotes!)
            : '';

        switch (st.status) {
          case UpdateStatus.checking:
            body = const Row(
              children: [
                SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                SizedBox(width: 14),
                Expanded(child: Text('Đang kiểm tra phiên bản mới...')),
              ],
            );
            actions.add(
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Thu gọn'),
              ),
            );
            break;

          case UpdateStatus.downloading:
            final pct = (st.progress * 100).round();
            final sizeInfo = st.expectedSize > 0
                ? '${_formatMb(st.receivedBytes)} / ${_formatMb(st.expectedSize)}'
                : '';
            body = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Đang tải v${st.latestVersion ?? ""}...',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      '$pct%',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    minHeight: 7,
                    value: st.progress > 0 ? st.progress : null,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  sizeInfo.isNotEmpty
                      ? '$sizeInfo • Bạn có thể bấm "Thu gọn" để tiếp tục dùng app trong lúc đang tải nền.'
                      : 'Bạn có thể bấm "Thu gọn" để tiếp tục dùng app trong lúc đang tải nền.',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
                if (cleanNotes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _notesBox(context, cleanNotes),
                ],
              ],
            );
            actions.add(
              TextButton(
                onPressed: () => UpdateService.instance.cancelDownload(),
                child: const Text('Hủy tải'),
              ),
            );
            actions.add(
              FilledButton.tonal(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Thu gọn'),
              ),
            );
            break;

          case UpdateStatus.readyToInstall:
            body = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bản cập nhật v${st.latestVersion ?? ""} đã tải xong và kiểm tra an toàn!',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Dữ liệu phòng, nhân viên và hóa đơn của bạn sẽ được giữ nguyên sau khi cài đặt.',
                  style: TextStyle(fontSize: 13),
                ),
                if (cleanNotes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _notesBox(context, cleanNotes),
                ],
              ],
            );
            actions.add(
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Thu gọn'),
              ),
            );
            actions.add(
              FilledButton.icon(
                onPressed: () => _installNow(context),
                icon: const Icon(Icons.install_mobile_rounded, size: 18),
                label: const Text('Cài đặt ngay'),
              ),
            );
            break;

          case UpdateStatus.available:
            body = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Đã có phiên bản mới v${st.latestVersion ?? ""} (hiện tại: v$kAppVersion).',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                if (st.expectedSize > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Dung lượng gói cài đặt: ${_formatMb(st.expectedSize)}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                  ),
                ],
                if (cleanNotes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _notesBox(context, cleanNotes),
                ],
              ],
            );
            actions.add(
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Thu gọn'),
              ),
            );
            actions.add(
              FilledButton.icon(
                onPressed: () => UpdateService.instance.downloadLatestApk(),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Tải & Cập nhật'),
              ),
            );
            break;

          case UpdateStatus.error:
            body = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(st.errorMessage ?? 'Không thể kiểm tra hoặc tải bản cập nhật lúc này.'),
              ],
            );
            actions.add(
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Đóng'),
              ),
            );
            actions.add(
              TextButton(
                onPressed: () => UpdateService.instance.openDownloadInBrowser(),
                child: const Text('Trình duyệt'),
              ),
            );
            actions.add(
              FilledButton.tonal(
                onPressed: () => UpdateService.instance.redownloadLatestApk(),
                child: const Text('Thử lại'),
              ),
            );
            break;

          case UpdateStatus.upToDate:
          case UpdateStatus.idle:
            body = Text(
              st.errorMessage ?? 'Bạn đang sử dụng phiên bản mới nhất (v$kAppVersion).',
            );
            actions.add(
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Đóng'),
              ),
            );
            actions.add(
              FilledButton.tonal(
                onPressed: () => UpdateService.instance.checkForUpdates(silent: false),
                child: const Text('Kiểm tra lại'),
              ),
            );
            break;
        }

        return AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.system_update_rounded),
              SizedBox(width: 8),
              Text('Cập nhật ứng dụng', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SingleChildScrollView(child: body),
          actions: actions,
        );
      },
    );
  }

  Widget _notesBox(BuildContext context, String notes) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 180),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withAlpha(140),
        borderRadius: BorderRadius.circular(10),
      ),
      child: SingleChildScrollView(
        child: Text(notes, style: const TextStyle(fontSize: 12.5, height: 1.4)),
      ),
    );
  }
}
