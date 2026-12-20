import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';
import 'native_bridge.dart';

const String kVipServerUrl = 'https://karaoke-pro-vip.ngoctuk50.workers.dev';
const int kFreeMaxRooms = 1;
const int kFreeMaxStaff = 1;

/// Maximum offline grace period (72 hours) before cached VIP must re-verify online.
const int _kMaxOfflineGraceMs = 72 * 3600 * 1000;

/// Allowed clock skew (5 minutes) before treating a backward jump as clock tampering.
const int _kClockRollbackToleranceMs = 5 * 60 * 1000;

class VipState {
  final bool isVip;
  final bool isOwner;
  final String plan; // 'free' | 'monthly' | 'yearly' | 'owner'
  final DateTime? expiresAt;
  final int daysLeft;
  final bool isLoading;

  const VipState({
    this.isVip = false,
    this.isOwner = false,
    this.plan = 'free',
    this.expiresAt,
    this.daysLeft = 0,
    this.isLoading = false,
  });

  String get planTitle {
    if (isOwner) return 'VIP Chủ sở hữu (Vĩnh viễn)';
    if (!isVip) return 'Bản miễn phí (Free)';
    if (plan == 'yearly') return 'VIP 1 Năm';
    return 'VIP 1 Tháng';
  }

  VipState copyWith({
    bool? isVip,
    bool? isOwner,
    String? plan,
    DateTime? expiresAt,
    int? daysLeft,
    bool? isLoading,
  }) {
    return VipState(
      isVip: isVip ?? this.isVip,
      isOwner: isOwner ?? this.isOwner,
      plan: plan ?? this.plan,
      expiresAt: expiresAt ?? this.expiresAt,
      daysLeft: daysLeft ?? this.daysLeft,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

class VipOrder {
  final String code;
  final String plan;
  final String planLabel;
  final int amount;
  final int days;
  final String bankCode;
  final String accountNumber;
  final String accountName;
  final String qrUrl;

  const VipOrder({
    required this.code,
    required this.plan,
    required this.planLabel,
    required this.amount,
    required this.days,
    required this.bankCode,
    required this.accountNumber,
    required this.accountName,
    required this.qrUrl,
  });

  factory VipOrder.fromJson(Map<String, dynamic> j) {
    return VipOrder(
      code: (j['code'] ?? '').toString(),
      plan: (j['plan'] ?? 'monthly').toString(),
      planLabel: (j['planLabel'] ?? 'VIP').toString(),
      amount: (j['amount'] as num?)?.toInt() ?? 0,
      days: (j['days'] as num?)?.toInt() ?? 30,
      bankCode: (j['bankCode'] ?? 'MB').toString(),
      accountNumber: (j['accountNumber'] ?? '0345511996').toString(),
      accountName: (j['accountName'] ?? 'DUONG NGOC TU').toString(),
      qrUrl: (j['qrUrl'] ?? '').toString(),
    );
  }
}

class VipService {
  static final VipService instance = VipService._();
  VipService._();

  static const String _prefEmail = 'vip_cached_email';
  static const String _prefIsVip = 'vip_cached_is_vip';
  static const String _prefIsOwner = 'vip_cached_is_owner';
  static const String _prefPlan = 'vip_cached_plan';
  static const String _prefExpiresAt = 'vip_cached_expires_at';
  static const String _prefLastVerifiedMs = 'vip_last_verified_utc_ms';
  static const String _prefHighWaterMs = 'vip_high_water_utc_ms';
  static const String _prefCacheSig = 'vip_cache_integrity_sig';

  final ValueNotifier<VipState> state = ValueNotifier(const VipState());
  Timer? _verifyTimer;
  bool? _signatureOk;

  /// Deterministic multi-round integrity digest to detect SharedPreferences tampering.
  String _computeIntegritySig({
    required String email,
    required bool isVip,
    required bool isOwner,
    required String plan,
    required String expIso,
    required int lastVerifiedMs,
  }) {
    final payload = 'KRDNT_V2|$email|${isVip ? 1 : 0}|${isOwner ? 1 : 0}|$plan|$expIso|$lastVerifiedMs|9f8a7b6c';
    int h1 = 0x811c9dc5;
    int h2 = 0x9e3779b9;
    final bytes = utf8.encode(payload);
    for (int round = 0; round < 3; round++) {
      for (final b in bytes) {
        h1 ^= (b + round * 31) & 0xFF;
        h1 = (h1 * 0x01000193) & 0xFFFFFFFF;
        h2 ^= ((b << 3) ^ h1) & 0xFFFFFFFF;
        h2 = ((h2 << 7) | (h2 >> 25)) & 0xFFFFFFFF;
        h2 = (h2 * 0x85ebca6b) & 0xFFFFFFFF;
      }
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  }

  Future<bool> _ensureValidSignature() async {
    _signatureOk ??= await NativeBridge.verifyAppSignature();
    if (_signatureOk != true) {
      state.value = const VipState();
      return false;
    }
    return true;
  }

  Future<void> init() async {
    if (!await _ensureValidSignature()) return;
    await _loadCache();
    await refreshStatus(silent: true);
  }

  void startPeriodicVerification() {
    _verifyTimer?.cancel();
    _verifyTimer = Timer.periodic(const Duration(minutes: 15), (_) {
      refreshStatus(silent: true);
    });
  }

  void stopPeriodicVerification() {
    _verifyTimer?.cancel();
    _verifyTimer = null;
  }

  Future<void> clearOnSignOut() async {
    stopPeriodicVerification();
    state.value = const VipState();
    final p = await SharedPreferences.getInstance();
    await p.remove(_prefEmail);
    await p.remove(_prefIsVip);
    await p.remove(_prefIsOwner);
    await p.remove(_prefPlan);
    await p.remove(_prefExpiresAt);
    await p.remove(_prefLastVerifiedMs);
    await p.remove(_prefCacheSig);
  }

  Future<void> _loadCache() async {
    final email = AuthService.instance.currentUser?.email.trim().toLowerCase() ?? '';
    if (email.isEmpty) {
      state.value = const VipState();
      return;
    }
    final p = await SharedPreferences.getInstance();
    final cachedEmail = p.getString(_prefEmail) ?? '';
    if (cachedEmail != email) {
      state.value = const VipState();
      return;
    }

    final cachedIsVip = p.getBool(_prefIsVip) ?? false;
    final isOwner = p.getBool(_prefIsOwner) ?? false;
    final plan = p.getString(_prefPlan) ?? 'free';
    final expIso = p.getString(_prefExpiresAt) ?? '';
    final lastVerifiedMs = p.getInt(_prefLastVerifiedMs) ?? 0;
    final savedSig = p.getString(_prefCacheSig) ?? '';

    // 1. Verify integrity signature (blocks SharedPreferences XML edits on rooted devices)
    final expectedSig = _computeIntegritySig(
      email: email,
      isVip: cachedIsVip,
      isOwner: isOwner,
      plan: plan,
      expIso: expIso,
      lastVerifiedMs: lastVerifiedMs,
    );
    if (savedSig != expectedSig || lastVerifiedMs <= 0) {
      state.value = const VipState();
      return;
    }

    // 2. Check monotonic high-water mark (blocks setting device clock backward while offline)
    final nowUtcMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final highWaterMs = p.getInt(_prefHighWaterMs) ?? lastVerifiedMs;
    if (nowUtcMs < highWaterMs - _kClockRollbackToleranceMs) {
      state.value = const VipState();
      return;
    }
    if (nowUtcMs > highWaterMs) {
      await p.setInt(_prefHighWaterMs, nowUtcMs);
    }

    // 3. Enforce max offline grace period (72h) so revoked/expired VIP cannot stay offline forever
    final effectiveNowMs = nowUtcMs > highWaterMs ? nowUtcMs : highWaterMs;
    if (effectiveNowMs - lastVerifiedMs > _kMaxOfflineGraceMs) {
      state.value = const VipState();
      return;
    }

    if (isOwner) {
      state.value = const VipState(isVip: true, isOwner: true, plan: 'owner', daysLeft: 9999);
      return;
    }

    final exp = expIso.isNotEmpty ? DateTime.tryParse(expIso)?.toLocal() : null;
    final effectiveNow = DateTime.fromMillisecondsSinceEpoch(effectiveNowMs, isUtc: true).toLocal();
    final valid = cachedIsVip && exp != null && exp.isAfter(effectiveNow);
    final daysLeft = valid ? (exp.difference(effectiveNow).inHours / 24).ceil().clamp(1, 9999) : 0;
    state.value = VipState(
      isVip: valid,
      isOwner: false,
      plan: valid ? plan : 'free',
      expiresAt: exp,
      daysLeft: daysLeft,
    );
  }

  Future<void> _saveCache(String email, VipState st, {int? serverTimeMs}) async {
    final p = await SharedPreferences.getInstance();
    final verifiedMs = serverTimeMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    final expIso = st.expiresAt != null ? st.expiresAt!.toUtc().toIso8601String() : '';
    final sig = _computeIntegritySig(
      email: email,
      isVip: st.isVip,
      isOwner: st.isOwner,
      plan: st.plan,
      expIso: expIso,
      lastVerifiedMs: verifiedMs,
    );

    await p.setString(_prefEmail, email);
    await p.setBool(_prefIsVip, st.isVip);
    await p.setBool(_prefIsOwner, st.isOwner);
    await p.setString(_prefPlan, st.plan);
    await p.setInt(_prefLastVerifiedMs, verifiedMs);
    await p.setString(_prefCacheSig, sig);

    final prevHighWater = p.getInt(_prefHighWaterMs) ?? 0;
    if (verifiedMs > prevHighWater) {
      await p.setInt(_prefHighWaterMs, verifiedMs);
    }

    if (expIso.isNotEmpty) {
      await p.setString(_prefExpiresAt, expIso);
    } else {
      await p.remove(_prefExpiresAt);
    }
  }

  Future<VipState> refreshStatus({bool silent = true}) async {
    if (!await _ensureValidSignature()) return state.value;
    final email = AuthService.instance.currentUser?.email.trim().toLowerCase() ?? '';
    if (email.isEmpty) {
      state.value = const VipState();
      return state.value;
    }

    if (!silent) {
      state.value = state.value.copyWith(isLoading: true);
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('$kVipServerUrl/api/vip?email=${Uri.encodeQueryComponent(email)}');
      final req = await client.getUrl(uri);
      final resp = await req.close();
      if (resp.statusCode != 200) {
        if (!silent) state.value = state.value.copyWith(isLoading: false);
        await _loadCache();
        return state.value;
      }
      final body = await utf8.decodeStream(resp);
      final map = jsonDecode(body) as Map<String, dynamic>;
      final expIso = map['expiresAt']?.toString();
      final exp = expIso != null && expIso.isNotEmpty ? DateTime.tryParse(expIso)?.toLocal() : null;
      final serverIso = map['serverTime']?.toString();
      final serverMs = serverIso != null ? DateTime.tryParse(serverIso)?.toUtc().millisecondsSinceEpoch : null;

      final next = VipState(
        isVip: map['isVip'] == true,
        isOwner: map['isOwner'] == true,
        plan: (map['plan'] ?? 'free').toString(),
        expiresAt: exp,
        daysLeft: (map['daysLeft'] as num?)?.toInt() ?? 0,
        isLoading: false,
      );
      state.value = next;
      await _saveCache(email, next, serverTimeMs: serverMs);
      return next;
    } catch (_) {
      // Offline: verify integrity + clock rollback + 72h grace period
      await _loadCache();
      return state.value;
    } finally {
      client.close(force: true);
    }
  }

  Future<VipOrder> createOrder(String plan) async {
    final email = AuthService.instance.currentUser?.email.trim().toLowerCase() ?? '';
    if (email.isEmpty) {
      throw Exception('Vui lòng đăng nhập bằng Google trước khi nâng cấp VIP.');
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse('$kVipServerUrl/api/order');
      final req = await client.postUrl(uri);
      req.headers.set('Content-Type', 'application/json; charset=UTF-8');
      req.add(utf8.encode(jsonEncode({'email': email, 'plan': plan})));
      final resp = await req.close();
      final body = await utf8.decodeStream(resp);
      final map = jsonDecode(body) as Map<String, dynamic>;
      if (resp.statusCode != 200 || map['ok'] != true) {
        throw Exception(map['error'] ?? 'Không tạo được đơn thanh toán (mã ${resp.statusCode}).');
      }
      return VipOrder.fromJson(map);
    } finally {
      client.close(force: true);
    }
  }

  /// Checks if an order has been paid via SePay webhook. Returns true once paid.
  Future<bool> checkOrderPaid(String code) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse('$kVipServerUrl/api/order?code=${Uri.encodeQueryComponent(code)}');
      final req = await client.getUrl(uri);
      final resp = await req.close();
      if (resp.statusCode != 200) return false;
      final body = await utf8.decodeStream(resp);
      final map = jsonDecode(body) as Map<String, dynamic>;
      if (map['status'] == 'paid') {
        await refreshStatus(silent: true);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _callAdminVip(Map<String, dynamic> payload) async {
    final headers = await AuthService.instance.getGoogleAuthHeaders();
    final auth = headers?['Authorization'] ?? headers?['authorization'];
    if (auth == null || auth.isEmpty) {
      throw Exception('Không lấy được phiên đăng nhập Google. Vui lòng kiểm tra mạng hoặc đăng nhập lại.');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse('$kVipServerUrl/api/admin/vip');
      final req = await client.postUrl(uri);
      req.headers.set('Content-Type', 'application/json; charset=UTF-8');
      req.headers.set('Authorization', auth);
      req.add(utf8.encode(jsonEncode(payload)));
      final resp = await req.close();
      final body = await utf8.decodeStream(resp);
      final map = jsonDecode(body) as Map<String, dynamic>;
      if (resp.statusCode == 404) {
        throw Exception('Máy chủ Cloudflare Worker chưa có tính năng quản trị VIP (/api/admin/vip). Hãy dán tệp cloudflare/worker.js lên Cloudflare và bấm Deploy.');
      }
      if (resp.statusCode != 200 || map['ok'] != true) {
        throw Exception(map['error'] ?? 'Lỗi máy chủ quản trị VIP (mã ${resp.statusCode}).');
      }
      return map;
    } finally {
      client.close(force: true);
    }
  }

  VipState _parseVipState(Map<String, dynamic> map) {
    final expIso = map['expiresAt']?.toString();
    final exp = expIso != null && expIso.isNotEmpty ? DateTime.tryParse(expIso)?.toLocal() : null;
    return VipState(
      isVip: map['isVip'] == true,
      isOwner: map['isOwner'] == true,
      plan: (map['plan'] ?? 'free').toString(),
      expiresAt: exp,
      daysLeft: (map['daysLeft'] as num?)?.toInt() ?? 0,
      isLoading: false,
    );
  }

  Future<VipState> adminCheckVip(String email) async {
    final map = await _callAdminVip({'action': 'check', 'email': email});
    return _parseVipState(map);
  }

  Future<VipState> adminGrantVip({
    required String email,
    required int days,
    String plan = 'monthly',
    String mode = 'extend',
  }) async {
    final map = await _callAdminVip({
      'action': 'grant',
      'email': email,
      'days': days,
      'plan': plan,
      'mode': mode,
    });
    return _parseVipState(map);
  }

  Future<VipState> adminRevokeVip(String email) async {
    final map = await _callAdminVip({'action': 'revoke', 'email': email});
    return _parseVipState(map);
  }
}
