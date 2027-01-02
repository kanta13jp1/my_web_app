import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

/// 公開ブログ（/blog・/blog/post）の読み物向け配色と寸法。
///
/// アプリ本体のテーマ（ダーク/ライト）とは切り離し、白地・本文幅を絞った
/// 読みやすさ優先のレイアウトで統一する。
class BlogReadingTheme {
  BlogReadingTheme._();

  static const Color background = Colors.white;
  static const Color ink = Color(0xFF111827);
  static const Color body = Color(0xFF1F2937);
  static const Color sub = Color(0xFF4B5563);
  static const Color mute = Color(0xFF6B7280);
  static const Color line = Color(0xFFE5E7EB);
  static const Color soft = Color(0xFFF7F7F5);

  /// 白地で文字・白抜き文字の両方が WCAG AA を満たす濃いオレンジ。
  static const Color accent = Color(0xFFC2410C);

  static const double listMaxWidth = 720;
  static const double articleMaxWidth = 680;

  static double gutter(double width) => width < 600 ? 16 : 24;

  static MarkdownStyleSheet articleMarkdown(
    BuildContext context, {
    required bool compact,
  }) {
    final bodySize = compact ? 16.0 : 17.0;
    final base = MarkdownStyleSheet.fromTheme(
      Theme.of(context).copyWith(brightness: Brightness.light),
    );
    return base.copyWith(
      h1: TextStyle(
        fontSize: compact ? 24 : 28,
        fontWeight: FontWeight.w800,
        color: ink,
        height: 1.5,
      ),
      // 見出しは「まず区分、次に題名」の視覚階層を作る要。H2 は本文との
      // サイズ差と上の余白を広げ、区間の切れ目が一目で分かるようにする
      // （Zenn / note の見出しリズム）。
      h2: TextStyle(
        fontSize: compact ? 21 : 24,
        fontWeight: FontWeight.w800,
        color: ink,
        height: 1.5,
      ),
      h2Padding: const EdgeInsets.only(top: 40, bottom: 8),
      h3: TextStyle(
        fontSize: compact ? 17 : 18,
        fontWeight: FontWeight.w700,
        color: ink,
        height: 1.6,
      ),
      h3Padding: const EdgeInsets.only(top: 24),
      h4: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: ink,
        height: 1.6,
      ),
      p: TextStyle(fontSize: bodySize, color: body, height: 1.95),
      pPadding: const EdgeInsets.only(bottom: 4),
      listBullet: TextStyle(fontSize: bodySize, color: body, height: 1.95),
      listIndent: 22,
      blockSpacing: 16,
      tableBody: const TextStyle(fontSize: 14, color: body, height: 1.6),
      blockquote: TextStyle(fontSize: bodySize, color: sub, height: 1.9),
      blockquoteDecoration: const BoxDecoration(
        color: soft,
        border: Border(left: BorderSide(color: accent, width: 3)),
      ),
      blockquotePadding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
      a: const TextStyle(
        color: Color(0xFF1D4ED8),
        decoration: TextDecoration.underline,
        decorationColor: Color(0xFF93C5FD),
        height: 1.95,
      ),
      horizontalRuleDecoration: const BoxDecoration(
        border: Border(top: BorderSide(color: line)),
      ),
      code: TextStyle(
        fontFamily: 'monospace',
        fontSize: bodySize - 2,
        color: ink,
        backgroundColor: soft,
      ),
      codeblockDecoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: line),
      ),
      codeblockPadding: const EdgeInsets.all(16),
      tableHead: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: ink,
        height: 1.6,
      ),
      tableBorder: TableBorder.all(color: line),
      strong: const TextStyle(fontWeight: FontWeight.w700, color: ink),
    );
  }
}

/// 両画面で共通の上部バー。サイト名・補助操作・AI体験ボタンを並べる。
///
/// バー内のコンテンツは本文カラムと同じ最大幅・同じガターで中央に揃える。
/// ウィンドウ全幅に広げると、広い画面でタイトルと操作群が本文カラムの
/// 左右端から外れて見えるため、[contentMaxWidth] に各ページの本文幅を渡す。
class BlogTopBar extends StatelessWidget implements PreferredSizeWidget {
  final List<Widget> actions;
  final bool showBack;

  /// 本文カラムの最大幅（ガターを含まない）。既定は記事一覧の幅。
  final double contentMaxWidth;

  /// AI体験ボタンを押した直後（遷移前）に呼ぶ。記事ページの計測に使う。
  final VoidCallback? onTrialTap;

  const BlogTopBar({
    super.key,
    this.actions = const [],
    this.showBack = false,
    this.contentMaxWidth = BlogReadingTheme.listMaxWidth,
    this.onTrialTap,
  });

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 600;
    final gutter = BlogReadingTheme.gutter(width);
    return Material(
      color: BlogReadingTheme.background,
      child: SafeArea(
        bottom: false,
        child: Container(
          height: 60,
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: BlogReadingTheme.line)),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: contentMaxWidth + gutter * 2,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: Row(
                  children: [
                    if (showBack)
                      IconButton(
                        tooltip: '記事一覧へ',
                        color: BlogReadingTheme.ink,
                        icon: const Icon(Icons.arrow_back, size: 20),
                        onPressed: () => Navigator.pushNamedAndRemoveUntil(
                          context,
                          '/blog',
                          (route) => false,
                        ),
                      )
                    else if (!compact)
                      const SizedBox(width: 4),
                    Expanded(
                      // サイト名はトップページ（/）へ戻るリンクを兼ねる。
                      // タップ範囲は文字幅に留め、高さだけ 44px を確保する。
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Semantics(
                          header: true,
                          button: true,
                          label: 'トップページへ戻る',
                          child: InkWell(
                            key: const Key('blog_top_home_link'),
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => Navigator.pushNamedAndRemoveUntil(
                              context,
                              '/',
                              (route) => false,
                            ),
                            child: SizedBox(
                              height: 44,
                              child: Center(
                                widthFactor: 1,
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      const TextSpan(
                                        text: '自分株式会社',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      if (!compact)
                                        TextSpan(
                                          text: '  ブログ',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w500,
                                            color: BlogReadingTheme.mute,
                                            fontSize: compact ? 13 : 14,
                                          ),
                                        ),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: compact ? 15 : 16,
                                    color: BlogReadingTheme.ink,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    ...actions,
                    const SizedBox(width: 4),
                    BlogTrialButton(compact: compact, onTap: onTrialTap),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ブログの体験導線の遷移先。
///
/// トップへ戻すだけだと LP の冒頭（ヒーロー）に着地し、体験入力欄まで
/// 自分でスクロールする必要があった。`lp_intent=trial` で体験セクションへ
/// 直接スクロールさせ、UTM で LP 側の計測にもブログ経由と分かるようにする。
const String blogTrialRoute = '/?lp_intent=trial'
    '&utm_source=blog&utm_medium=cta&utm_campaign=blog_trial';

/// 体験導線の置き場所ごとの `utm_content`。
///
/// どの導線（記事途中・記事末尾・ページ末尾・一覧など）から体験・有料化に
/// つながったかを課金側の流入記録（`utm_content` / `variant`）で比べられる
/// ようにする。遷移先そのものは [blogTrialRoute] と同じ体験セクション。
abstract final class BlogTrialPlacement {
  static const String topBar = 'blog_top_bar';
  static const String listHeader = 'blog_list_header';
  static const String listFooter = 'blog_list_footer';
  static const String postInline = 'blog_post_inline';
  static const String postEnd = 'blog_post_end';
  static const String postFooter = 'blog_post_footer';
}

/// [placement] を `utm_content` に付けた体験導線の遷移先。
String blogTrialRouteFor(String placement) =>
    '$blogTrialRoute&utm_content=${Uri.encodeQueryComponent(placement)}';

/// 体験ボタンの直前に置く、押す前の確認ポイント（登録不要・無料で1件・約1分）。
///
/// 押す前の不安（登録・費用・所要時間）をボタンの直前で短く解消する。
/// 記事末尾と一覧末尾の導線で同じ文言を使い、案内の食い違いを防ぐ。
class BlogTrialCtaPoints extends StatelessWidget {
  const BlogTrialCtaPoints({super.key});

  static const List<String> points = ['登録不要', '無料で1件', '約1分で完了'];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        for (final point in points)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.check_circle,
                size: 16,
                color: BlogReadingTheme.accent,
              ),
              const SizedBox(width: 4),
              Text(
                point,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: BlogReadingTheme.ink,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// 「無料で1件AI体験」導線ボタン。狭幅では短いラベルにする。
///
/// 狭幅（スマホ）の短いラベルでも、他の導線（記事途中・記事末尾・一覧）と
/// 同じく「無料」で試せることが伝わる文言にする。
class BlogTrialButton extends StatelessWidget {
  final bool compact;
  final VoidCallback? onTap;
  const BlogTrialButton({super.key, this.compact = false, this.onTap});

  /// 広い画面のラベル。
  static const String wideLabel = '無料で1件AI体験';

  /// 狭幅（スマホ）のラベル。短くても「無料」を残す。
  static const String compactLabel = '無料で試す';

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      key: const Key('blog_top_trial_button'),
      onPressed: () {
        onTap?.call();
        Navigator.pushNamed(
          context,
          blogTrialRouteFor(BlogTrialPlacement.topBar),
        );
      },
      style: FilledButton.styleFrom(
        backgroundColor: BlogReadingTheme.ink,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 44),
        padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      icon: const Icon(Icons.auto_awesome, size: 16),
      label: Text(compact ? compactLabel : wideLabel),
    );
  }
}

/// 記事ページ上端に固定する読書進捗バー（Medium / Substack 型）。
///
/// [progress] は 0.0〜1.0（範囲外は丸める）。土台の線の上に
/// [BlogReadingTheme.accent] の帯が進捗分だけ伸びる。
class BlogReadingProgressBar extends StatelessWidget {
  final double progress;

  const BlogReadingProgressBar({super.key, required this.progress});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('blog_reading_progress_bar'),
      height: 3,
      color: BlogReadingTheme.line,
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: progress.clamp(0.0, 1.0),
          child: Container(
            key: const Key('blog_reading_progress_fill'),
            color: BlogReadingTheme.accent,
          ),
        ),
      ),
    );
  }
}
