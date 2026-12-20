import 'dart:ui';
import 'package:flutter/material.dart';
import '../app_version.dart';
import '../services/update_service.dart';

class UpdateDialog extends StatelessWidget {
  const UpdateDialog({super.key});

  static String _cleanNotes(String raw) {
    return raw
        .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
        .replaceAll('**', '')
        .replaceAll('`', '')
        .trim();
  }

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const UpdateDialog(),
    );
  }

  Future<void> _installNow(BuildContext context) async {
    try {
      final res = await UpdateService.instance.installReadyApk();
      if (!context.mounted) return;
      if (res == 'NEED_PERMISSION') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Vui lòng bật "Cho phép cài đặt ứng dụng từ nguồn này" rồi bấm Cài đặt lại.'),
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
    return ValueListenableBuilder<UpdateState>(
      valueListenable: UpdateService.instance.state,
      builder: (context, st, _) {
        Widget body;
        final List<Widget> actions = [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Đóng'),
          ),
        ];

        switch (st.status) {
          case UpdateStatus.checking:
            body = const Row(
              children: [
                SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                SizedBox(width: 14),
                Expanded(child: Text('Đang kiểm tra bản cập nhật mới...')),
              ],
            );
            break;

          case UpdateStatus.downloading:
            final pct = (st.progress * 100).round();
            body = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Đang tải bản mới v${st.latestVersion ?? ""}...',
                      style: const TextStyle(fontWeight: FontWeight.w600),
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
                const SizedBox(height: 12),
                LinearProgressIndicator(value: st.progress > 0 ? st.progress : null),
              ],
            );
            actions.add(
              TextButton(
                onPressed: () => UpdateService.instance.cancelDownload(),
                child: const Text('Hủy tải'),
              ),
            );
            break;

          case UpdateStatus.readyToInstall:
            body = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Phiên bản v${st.latestVersion ?? ""} đã tải xong và sẵn sàng cài đặt!',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Dữ liệu phòng, nhân viên và hóa đơn của bạn sẽ được giữ nguyên sau khi cập nhật.',
                  style: TextStyle(fontSize: 13),
                ),
                if (st.releaseNotes != null && st.releaseNotes!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest.withAlpha(140),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(_cleanNotes(st.releaseNotes!), style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ],
            );
            actions.add(
              TextButton(
                onPressed: () => UpdateService.instance.redownloadLatestApk(),
                child: const Text('Tải lại'),
              ),
            );
            actions.add(
              FilledButton.icon(
                onPressed: () => _installNow(context),
                icon: const Icon(Icons.system_update_rounded, size: 18),
                label: const Text('Cập nhật ngay'),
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
                if (st.releaseNotes != null && st.releaseNotes!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(_cleanNotes(st.releaseNotes!), style: const TextStyle(fontSize: 12)),
                ],
              ],
            );
            actions.add(
              FilledButton.icon(
                onPressed: () => UpdateService.instance.downloadLatestApk(),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Tải bản mới'),
              ),
            );
            break;

          case UpdateStatus.error:
            body = Text(st.errorMessage ?? 'Không thể kiểm tra bản cập nhật lúc này.');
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
          content: body,
          actions: actions,
        );
      },
    );
  }
}
