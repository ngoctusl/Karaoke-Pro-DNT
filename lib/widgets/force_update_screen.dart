import 'dart:ui';
import 'package:flutter/material.dart';
import '../app_version.dart';
import '../services/update_service.dart';

/// Full-screen non-dismissible gate that blocks app usage whenever a newer
/// version has been detected until the user installs it (even if offline).
class ForceUpdateScreen extends StatelessWidget {
  const ForceUpdateScreen({super.key});

  static String _cleanNotes(String raw) {
    return raw
        .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
        .replaceAll('**', '')
        .replaceAll('`', '')
        .trim();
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gói APK cũ bị lỗi hoặc thiếu. Đang tự động tải lại gói mới...'),
          ),
        );
        await UpdateService.instance.redownloadLatestApk();
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không mở được trình cài đặt: $e. Hãy thử "Tải lại APK" hoặc "Tải qua trình duyệt".')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FB),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(15),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Image.asset(
                          'assets/icon/app_icon.png',
                          width: 78,
                          height: 78,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'Buộc cập nhật ứng dụng',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 10),
                      ValueListenableBuilder<UpdateState>(
                        valueListenable: UpdateService.instance.state,
                        builder: (context, updateState, _) {
                          final isChecking = updateState.status == UpdateStatus.checking;
                          final isDownloading = updateState.status == UpdateStatus.downloading;
                          final isReady = updateState.status == UpdateStatus.readyToInstall;
                          final isError = updateState.status == UpdateStatus.error;
                          final pct = (updateState.progress * 100).round();

                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _verPill('Hiện tại: v$kAppVersion', const Color(0xFFF3F4F6), const Color(0xFF4B5563)),
                                  const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 6),
                                    child: Icon(Icons.arrow_forward_rounded, size: 16, color: Color(0xFF9CA3AF)),
                                  ),
                                  _verPill(
                                    'Bản mới: v${updateState.latestVersion ?? ""}',
                                    const Color(0xFFDCFCE7),
                                    const Color(0xFF15803D),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Text(
                                isReady
                                    ? 'Bản cập nhật mới nhất đã được tải sẵn về máy. Bạn cần cài đặt để tiếp tục sử dụng (toàn bộ dữ liệu được giữ nguyên).'
                                    : isDownloading
                                        ? 'Đang tải bản cập nhật mới nhất về máy. Nếu tải chậm hoặc đứng yên, bạn có thể bấm Hủy tải để thử lại.'
                                        : isChecking
                                            ? 'Đang kiểm tra thông tin bản cập nhật mới nhất...'
                                            : 'Ứng dụng đã có phiên bản mới buộc cập nhật. Vui lòng kết nối mạng và tải bản cập nhật để tiếp tục sử dụng.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 13.5, color: Color(0xFF4B5563), height: 1.45),
                              ),
                              if (updateState.releaseNotes != null && updateState.releaseNotes!.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF9FAFB),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFE5E7EB)),
                                  ),
                                  child: Text(
                                    _cleanNotes(updateState.releaseNotes!),
                                    style: const TextStyle(fontSize: 12.5, color: Color(0xFF374151), height: 1.4),
                                  ),
                                ),
                              ],
                              if (isDownloading) ...[
                                const SizedBox(height: 18),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: LinearProgressIndicator(
                                    minHeight: 8,
                                    value: updateState.progress > 0 ? updateState.progress : null,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '$pct%',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                    color: cs.primary,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                              if (isChecking) ...[
                                const SizedBox(height: 18),
                                const SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: CircularProgressIndicator(strokeWidth: 3),
                                ),
                              ],
                              if (updateState.errorMessage != null && !isDownloading && !isChecking) ...[
                                const SizedBox(height: 14),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF2F2),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: const Color(0xFFFECACA)),
                                  ),
                                  child: Text(
                                    updateState.errorMessage!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 12.5, color: Color(0xFFB91C1C)),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 20),
                              if (isReady) ...[
                                SizedBox(
                                  width: double.infinity,
                                  height: 50,
                                  child: FilledButton.icon(
                                    onPressed: () => _installNow(context),
                                    icon: const Icon(Icons.install_mobile_rounded),
                                    label: Text(
                                      'Cài đặt ngay (v${updateState.latestVersion ?? ""})',
                                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 8,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => UpdateService.instance.redownloadLatestApk(),
                                      icon: const Icon(Icons.refresh_rounded, size: 18),
                                      label: const Text('Tải lại APK'),
                                    ),
                                    TextButton.icon(
                                      onPressed: () => UpdateService.instance.openDownloadInBrowser(),
                                      icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                                      label: const Text('Tải qua trình duyệt'),
                                    ),
                                  ],
                                ),
                              ] else if (isDownloading || isChecking) ...[
                                SizedBox(
                                  width: double.infinity,
                                  height: 46,
                                  child: OutlinedButton.icon(
                                    onPressed: () => UpdateService.instance.cancelDownload(),
                                    icon: const Icon(Icons.close_rounded, size: 18),
                                    label: Text(
                                      isDownloading ? 'Hủy tải để thử lại' : 'Hủy kiểm tra',
                                      style: const TextStyle(fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                TextButton.icon(
                                  onPressed: () => UpdateService.instance.openDownloadInBrowser(),
                                  icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                                  label: const Text('Hoặc tải trực tiếp qua trình duyệt'),
                                ),
                              ] else ...[
                                SizedBox(
                                  width: double.infinity,
                                  height: 50,
                                  child: FilledButton.icon(
                                    onPressed: () => isError
                                        ? UpdateService.instance.redownloadLatestApk()
                                        : UpdateService.instance.downloadLatestApk(),
                                    icon: Icon(isError ? Icons.refresh_rounded : Icons.download_rounded),
                                    label: Text(
                                      isError ? 'Tải lại bản cập nhật' : 'Tải bản cập nhật ngay',
                                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextButton.icon(
                                  onPressed: () => UpdateService.instance.openDownloadInBrowser(),
                                  icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                                  label: const Text('Tải trực tiếp qua trình duyệt'),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _verPill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
    );
  }
}
