import 'package:PiliPlus/bili_hub/bili_hub_client.dart';
import 'package:PiliPlus/bili_hub/bili_hub_config.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 「私有中枢（BiliHub）」设置页：服务地址、API Token、远程过滤开关、连通性测试
class BiliHubSettingPage extends StatefulWidget {
  const BiliHubSettingPage({super.key});

  @override
  State<BiliHubSettingPage> createState() => _BiliHubSettingPageState();
}

class _BiliHubSettingPageState extends State<BiliHubSettingPage> {
  final TextEditingController _urlCtr = TextEditingController(
    text: BiliHubConfig.serverUrl,
  );
  final TextEditingController _tokenCtr = TextEditingController(
    text: BiliHubConfig.apiToken,
  );
  bool _filterEnabled = BiliHubConfig.filterEnabled;
  bool _obscureText = BiliHubConfig.apiToken.isNotEmpty;

  @override
  void dispose() {
    _urlCtr.dispose();
    _tokenCtr.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final url = BiliHubConfig.normalizeUrl(_urlCtr.text);
    if (url.isNotEmpty &&
        !url.startsWith('http://') &&
        !url.startsWith('https://')) {
      SmartDialog.showToast('服务地址需以 http:// 或 https:// 开头');
      return;
    }
    await BiliHubConfig.save(
      serverUrl: url,
      apiToken: _tokenCtr.text,
      filterEnabled: _filterEnabled,
    );
    if (!mounted) return;
    setState(() {
      _urlCtr.text = url;
      _tokenCtr.text = BiliHubConfig.apiToken;
    });
    SmartDialog.showToast('已保存');
  }

  Future<void> _testConnection() async {
    SmartDialog.showLoading(msg: '正在测试连接');
    final res = await BiliHubClient.testConnection(
      baseUrl: _urlCtr.text,
      token: _tokenCtr.text,
    );
    SmartDialog.dismiss(status: SmartStatus.loading);
    SmartDialog.showToast(
      res.message,
      displayTime: const Duration(seconds: 4),
    );
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.viewPaddingOf(context);
    final theme = Theme.of(context);
    return SimpleScaffold(
      appBar: AppBar(title: const Text('私有中枢（BiliHub）')),
      body: ViewInsetsSafeArea(
        child: ListView(
          padding: padding.copyWith(
            top: 20,
            left: 20 + padding.left,
            right: 20 + padding.right,
            bottom: padding.bottom + 100,
          ),
          children: [
            TextField(
              controller: _urlCtr,
              decoration: const InputDecoration(
                labelText: '服务地址',
                hintText: 'https://bili.lebiao.cc',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _tokenCtr,
              obscureText: _obscureText,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: 'API Token',
                hintText: '中枢鉴权用 Bearer Token',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscureText = !_obscureText),
                  icon: _obscureText
                      ? const Icon(Icons.visibility)
                      : const Icon(Icons.visibility_off),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Expanded(
                  child: Text('远程营销号过滤', style: TextStyle(fontSize: 16)),
                ),
                Switch(
                  value: _filterEnabled,
                  onChanged: (value) => setState(() => _filterEnabled = value),
                ),
              ],
            ),
            Text(
              '开启后，首页推荐与搜索视频结果会在加载后异步请求中枢判定，'
              '命中营销号规则的视频自动隐藏；中枢不可达或超时会静默放行，不影响正常刷视频。',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: _testConnection,
                    child: const Text('测试连接'),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: FilledButton.tonal(onPressed: _save, child: const Text('保存')),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text(
              '说明：知识库入库按钮在视频详情页的操作栏（「入库」）。'
              '中枢地址与 Token 只保存在本机设置中。',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.outline),
            ),
          ],
        ),
      ),
    );
  }
}
