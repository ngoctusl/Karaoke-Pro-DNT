import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';

const String kVipServerUrl = 'https://karaoke-pro-vip.ngoctuk50.workers.dev';
const int kFreeMaxRooms = 1;
const int kFreeMaxStaff = 1;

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

  final ValueNotifier<VipState> state = ValueNotifier(const VipState());

  Future<void> init() async {
    await _loadCache();
    await refreshStatus(silent: true);
  }

  Future<void> clearOnSignOut() async {
    state.value = const VipState();
    final p = await SharedPreferences.getInstance();
    await p.remove(_prefEmail);
    await p.remove(_prefIsVip);
    await p.remove(_prefIsOwner);
    await p.remove(_prefPlan);
    await p.remove(_prefExpiresAt);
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

    final isOwner = p.getBool(_prefIsOwner) ?? false;
    final plan = p.getString(_prefPlan) ?? 'free';
    final expIso = p.getString(_prefExpiresAt);
    final exp = expIso != null && expIso.isNotEmpty ? DateTime.tryParse(expIso)?.toLocal() : null;
    final now = DateTime.now();

    if (isOwner) {
      state.value = const VipState(isVip: true, isOwner: true, plan: 'owner', daysLeft: 9999);
      return;
    }

    final valid = (p.getBool(_prefIsVip) ?? false) && exp != null && exp.isAfter(now);
    final daysLeft = valid ? (exp.difference(now).inHours / 24).ceil().clamp(1, 9999) : 0;
    state.value = VipState(
      isVip: valid,
      isOwner: false,
      plan: valid ? plan : 'free',
      expiresAt: exp,
      daysLeft: daysLeft,
    );
  }

  Future<void> _saveCache(String email, VipState st) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_prefEmail, email);
    await p.setBool(_prefIsVip, st.isVip);
    await p.setBool(_prefIsOwner, st.isOwner);
    await p.setString(_prefPlan, st.plan);
    if (st.expiresAt != null) {
      await p.setString(_prefExpiresAt, st.expiresAt!.toUtc().toIso8601String());
    } else {
      await p.remove(_prefExpiresAt);
    }
  }

  Future<VipState> refreshStatus({bool silent = true}) async {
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
        return state.value;
      }
      final body = await utf8.decodeStream(resp);
      final map = jsonDecode(body) as Map<String, dynamic>;
      final expIso = map['expiresAt']?.toString();
      final exp = expIso != null && expIso.isNotEmpty ? DateTime.tryParse(expIso)?.toLocal() : null;
      final next = VipState(
        isVip: map['isVip'] == true,
        isOwner: map['isOwner'] == true,
        plan: (map['plan'] ?? 'free').toString(),
        expiresAt: exp,
        daysLeft: (map['daysLeft'] as num?)?.toInt() ?? 0,
        isLoading: false,
      );
      state.value = next;
      await _saveCache(email, next);
      return next;
    } catch (_) {
      // Offline: keep valid cached status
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
