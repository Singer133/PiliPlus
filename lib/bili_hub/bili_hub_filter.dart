import 'package:PiliPlus/bili_hub/bili_hub_client.dart';
import 'package:PiliPlus/bili_hub/bili_hub_config.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/models/search/result.dart';

/// 把上游推荐流/搜索结果映射成 `/api/filter/batch` 的入参，
/// 并在拿到判定后剔除命中项。
///
/// 全程 fail-open：未配置、网络异常、超时、响应异常一律原样返回，
/// 绝不抛异常、绝不阻塞或阻断正常刷视频。
abstract final class BiliHubFilter {
  static const String _sourceRcmd = 'piliplus_rcmd';
  static const String _sourceSearch = 'piliplus_search';

  /// 首页推荐（App / Web / 桌面端三种来源共用 [BaseRcmdVideoItemModel]）
  static Future<LoadingState<List<BaseRcmdVideoItemModel>>> patchRcmd(
    LoadingState<List<BaseRcmdVideoItemModel>> res,
  ) async {
    if (res is! Success<List<BaseRcmdVideoItemModel>>) return res;
    final filtered = await _filterList(res.response, _sourceRcmd);
    return filtered == null
        ? res
        : Success<List<BaseRcmdVideoItemModel>>(filtered);
  }

  /// 搜索面板的视频结果
  static Future<LoadingState<SearchVideoData>> patchSearch(
    LoadingState<SearchVideoData> res,
  ) async {
    if (res is! Success<SearchVideoData>) return res;
    final data = res.response;
    final list = data.list;
    if (list == null || list.isEmpty) return res;
    final filtered = await _filterList(list, _sourceSearch);
    if (filtered == null) return res;
    data.list = filtered;
    return res;
  }

  /// 返回 null 表示「无变化，沿用原列表」
  static Future<List<T>?> _filterList<T extends BaseVideoItemModel>(
    List<T> list,
    String source,
  ) async {
    if (!BiliHubConfig.shouldFilter) return null;
    try {
      final items = <Map<String, Object?>>[];
      final seen = <String>{};
      for (final item in list) {
        final bvid = item.bvid;
        if (bvid == null || bvid.isEmpty || !seen.add(bvid)) continue;
        items.add(_toPayload(item, bvid));
      }
      if (items.isEmpty) return null;

      final decisions = await BiliHubClient.batch(items, source);
      if (decisions.isEmpty) return null;

      final kept = <T>[];
      for (final item in list) {
        final bvid = item.bvid;
        final decision = bvid == null ? null : decisions[bvid];
        if (decision != null && decision.isBlock) continue;
        kept.add(item);
      }
      return kept.length == list.length ? null : kept;
    } catch (_) {
      // fail-open：过滤层自身出任何问题都放行
      return null;
    }
  }

  static Map<String, Object?> _toPayload(
    BaseVideoItemModel video,
    String bvid,
  ) {
    return {
      'bvid': bvid,
      'mid': video.owner.mid,
      'up_name': video.owner.name,
      'title': video.title,
      'desc': video.desc,
      'duration': video.duration,
      'pubdate': video.pubdate,
      'view': video.stat.view,
      'like': video.stat.like,
    };
  }
}
