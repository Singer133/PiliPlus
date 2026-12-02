import 'package:PiliPlus/utils/storage.dart';

/// 「私有中枢（BiliHub）」客户端配置的读/写。
///
/// 全部复用项目已有的设置箱 [GStorage.setting]，不新增 Hive 适配器，
/// 也不改动上游的 `SettingBoxKey` / `Pref`，以保证与上游合并时零冲突。
abstract final class BiliHubConfig {
  static const String _keyUrl = 'biliHubUrl';
  static const String _keyToken = 'biliHubToken';
  static const String _keyFilterEnabled = 'biliHubFilterEnabled';

  /// 服务地址，如 `https://bili.lebiao.cc`（已去掉末尾斜杠）
  static String get serverUrl => normalizeUrl(_readString(_keyUrl));

  static String get apiToken => _readString(_keyToken);

  /// 「远程营销号过滤」开关
  static bool get filterEnabled {
    final Object? value = GStorage.setting.get(_keyFilterEnabled);
    return value is bool && value;
  }

  static String _readString(String key) {
    final Object? value = GStorage.setting.get(key);
    return value is String ? value.trim() : '';
  }

  /// 是否已填写服务地址
  static bool get isConfigured => serverUrl.isNotEmpty;

  /// 推荐流/搜索结果的远程过滤是否应当生效
  static bool get shouldFilter => filterEnabled && isConfigured;

  /// 设置页入口的副标题
  static String get entrySubtitle {
    if (!isConfigured) return '未配置 · 点此填写服务地址与 Token';
    if (!filterEnabled) return '已连接 · 仅知识库入库（远程过滤未开启）';
    return '已连接 · 远程营销号过滤 + 知识库入库';
  }

  static Future<void> save({
    required String serverUrl,
    required String apiToken,
    required bool filterEnabled,
  }) async {
    await GStorage.setting.put(_keyUrl, normalizeUrl(serverUrl));
    await GStorage.setting.put(_keyToken, apiToken.trim());
    await GStorage.setting.put(_keyFilterEnabled, filterEnabled);
  }

  /// 统一收尾：去空格、去末尾斜杠，避免拼出 `//api/filter/batch`
  static String normalizeUrl(String url) {
    var value = url.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  /// 拼接完整接口地址，未配置时返回 null
  static String? endpoint(String path) {
    final base = serverUrl;
    if (base.isEmpty) return null;
    return '$base$path';
  }
}
