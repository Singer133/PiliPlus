import 'dart:async';

import 'package:PiliPlus/bili_hub/bili_hub_config.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

/// `/api/filter/batch` 返回的单条判定
class BiliHubDecision {
  const BiliHubDecision({
    required this.action,
    this.layer,
    this.score,
    this.category,
    this.reason,
  });

  factory BiliHubDecision.fromJson(Map<String, dynamic> json) {
    final score = json['score'];
    return BiliHubDecision(
      action: json['action']?.toString() ?? 'allow',
      layer: json['layer']?.toString(),
      score: score is num ? score.round() : null,
      category: json['category']?.toString(),
      reason: json['reason']?.toString(),
    );
  }

  final String action;
  final String? layer;
  final int? score;
  final String? category;
  final String? reason;

  bool get isBlock => action == 'block';
}

/// 与私有中枢通信的独立客户端。
///
/// 刻意不共用上游 `Request()` 的 Dio：中枢是私有服务，不应带上 B 站 Cookie、
/// 重试拦截器等；同时超时、熔断、缓存都由这里独占控制。
abstract final class BiliHubClient {
  static const Duration connectTimeout = Duration(milliseconds: 800);
  static const Duration receiveTimeout = Duration(milliseconds: 1200);

  /// 单次远程过滤的总预算，超时即静默放行
  static const Duration totalTimeout = Duration(milliseconds: 1500);

  /// 判定缓存：容量 1000 条，TTL 30 分钟
  static const int _cacheCapacity = 1000;
  static const Duration _cacheTtl = Duration(minutes: 30);

  /// 一次失败后的熔断冷却期
  static const Duration _cooldown = Duration(seconds: 60);

  static final Map<String, ({BiliHubDecision decision, DateTime at})> _cache = {};

  static DateTime? _cooldownUntil;

  static Dio? _dio;
  static Dio get _client => _dio ??= Dio(
    BaseOptions(
      connectTimeout: connectTimeout,
      receiveTimeout: receiveTimeout,
      headers: const {'Content-Type': 'application/json'},
    ),
  );

  static Dio? _probeDio;
  static Dio get _probe => _probeDio ??= Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 8),
      headers: const {'Content-Type': 'application/json'},
    ),
  );

  static bool get _coolingDown {
    final until = _cooldownUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  static Map<String, String> get _authHeaders {
    final token = BiliHubConfig.apiToken;
    return token.isEmpty ? const {} : {'Authorization': 'Bearer $token'};
  }

  static BiliHubDecision? _cached(String bvid) {
    final hit = _cache[bvid];
    if (hit == null) return null;
    if (DateTime.now().difference(hit.at) > _cacheTtl) {
      _cache.remove(bvid);
      return null;
    }
    return hit.decision;
  }

  static void _store(String bvid, BiliHubDecision decision) {
    _cache.remove(bvid);
    _cache[bvid] = (decision: decision, at: DateTime.now());
    if (_cache.length > _cacheCapacity) {
      _cache.remove(_cache.keys.first);
    }
  }

  /// 批量判定；任何异常/超时/未配置都返回已缓存部分（fail-open）
  static Future<Map<String, BiliHubDecision>> batch(
    List<Map<String, Object?>> items,
    String source,
  ) async {
    if (items.isEmpty || !BiliHubConfig.isConfigured) return const {};

    final result = <String, BiliHubDecision>{};
    final pending = <Map<String, Object?>>[];
    for (final item in items) {
      final bvid = item['bvid'];
      if (bvid is! String) continue;
      final cached = _cached(bvid);
      if (cached != null) {
        result[bvid] = cached;
      } else {
        pending.add(item);
      }
    }
    if (pending.isEmpty || _coolingDown) return result;

    final endpoint = BiliHubConfig.endpoint('/api/filter/batch');
    if (endpoint == null) return result;

    try {
      final res = await _client
          .post(
            endpoint,
            data: {'source': source, 'items': pending},
            options: Options(headers: _authHeaders),
          )
          .timeout(totalTimeout);
      final data = res.data;
      if (data is! Map || data['decisions'] is! Map) return result;
      for (final entry in (data['decisions'] as Map).entries) {
        final bvid = entry.key;
        final raw = entry.value;
        if (bvid is! String || raw is! Map) continue;
        final decision = BiliHubDecision.fromJson(raw.cast<String, dynamic>());
        _store(bvid, decision);
        result[bvid] = decision;
      }
      _cooldownUntil = null;
      return result;
    } catch (e) {
      _cooldownUntil = DateTime.now().add(_cooldown);
      if (kDebugMode) debugPrint('BiliHub filter fail-open: $e');
      return result;
    }
  }

  /// 视频详情页「入知识库」入口：不阻塞 UI，结果用 Toast 反馈
  static void ingestAndToast({
    required String bvid,
    String? title,
    String? upName,
  }) {
    unawaited(_ingest(bvid: bvid, title: title, upName: upName));
  }

  static Future<void> _ingest({
    required String bvid,
    String? title,
    String? upName,
  }) async {
    if (!BiliHubConfig.isConfigured) {
      SmartDialog.showToast('未配置私有中枢，请先在设置里填写服务地址');
      return;
    }
    final endpoint = BiliHubConfig.endpoint('/api/kb/ingest');
    if (endpoint == null) {
      SmartDialog.showToast('服务地址无效，请检查设置');
      return;
    }
    try {
      final res = await _client
          .post(
            endpoint,
            data: {
              'input': bvid,
              'bvid': bvid,
              'title': title,
              'up_name': upName,
              'source': 'piliplus',
              'tags': const <String>[],
            },
            options: Options(headers: _authHeaders),
          )
          .timeout(const Duration(seconds: 15));
      final data = res.data;
      final status = data is Map ? data['status']?.toString() : null;
      final jobId = data is Map ? data['job_id']?.toString() : null;
      SmartDialog.showToast(
        switch (status) {
          'queued' || 'pending' || 'running' => '已加入知识库队列${jobId == null ? '' : '（$jobId）'}',
          'done' || 'completed' || 'ok' => '已入库：$bvid',
          _ => '已提交入库：$bvid',
        },
      );
    } on DioException catch (e) {
      SmartDialog.showToast('入库失败：${describeError(e)}');
    } catch (e) {
      SmartDialog.showToast('入库失败：$e');
    }
  }

  /// 设置页「测试连接」：`GET /api/health` 探活 + 鉴权探测
  static Future<({bool ok, String message})> testConnection({
    String? baseUrl,
    String? token,
  }) async {
    final base = BiliHubConfig.normalizeUrl(
      baseUrl ?? BiliHubConfig.serverUrl,
    );
    if (base.isEmpty) {
      return (ok: false, message: '请先填写服务地址');
    }
    final headers = <String, String>{};
    final value = (token ?? BiliHubConfig.apiToken).trim();
    if (value.isNotEmpty) headers['Authorization'] = 'Bearer $value';

    try {
      final health = await _probe
          .get('$base/api/health')
          .timeout(const Duration(seconds: 12));
      final data = health.data;
      if (data is! Map || data['ok'] != true) {
        return (ok: false, message: '服务有响应但状态异常');
      }
      final cookieValid = data['cookie_valid'];
      final suffix = cookieValid == false ? ' · B 站 Cookie 已失效' : '';
      try {
        await _probe
            .get(
              '$base/api/account/status',
              options: Options(headers: headers),
            )
            .timeout(const Duration(seconds: 12));
        return (ok: true, message: '连接成功 · Token 有效$suffix');
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (code == 401 || code == 403) {
          return (ok: false, message: '服务可达，但 Token 无效（HTTP $code）');
        }
        if (code == 404) {
          return (ok: true, message: '连接成功 · 账号接口暂未实现（HTTP 404）$suffix');
        }
        return (ok: false, message: '服务可达，鉴权探测失败：${describeError(e)}');
      }
    } on DioException catch (e) {
      return (ok: false, message: '连接失败：${describeError(e)}');
    } catch (e) {
      return (ok: false, message: '连接失败：$e');
    }
  }

  static String describeError(DioException e) {
    final code = e.response?.statusCode;
    if (code != null) {
      return switch (code) {
        401 || 403 => 'Token 无效或未配置（HTTP $code）',
        _ => 'HTTP $code',
      };
    }
    return switch (e.type) {
      DioExceptionType.connectionTimeout => '连接超时',
      DioExceptionType.receiveTimeout => '响应超时',
      DioExceptionType.sendTimeout => '发送超时',
      DioExceptionType.connectionError => '无法连接服务',
      _ => e.message ?? '网络错误',
    };
  }
}
