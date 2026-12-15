import 'package:web/web.dart' as web;

/// 履歴を積まずにアドレスバーの URL だけを置き換える。
///
/// Flutter Web は history.state に自分の情報を持つので、state はそのまま渡す。
void replaceBrowserUrl(String relativeUrl) {
  final history = web.window.history;
  history.replaceState(history.state, '', relativeUrl);
}
