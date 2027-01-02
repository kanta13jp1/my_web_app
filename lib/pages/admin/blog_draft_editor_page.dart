// lib/pages/admin/blog_draft_editor_page.dart
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:image_picker/image_picker.dart';
import '../../services/blog_service.dart';
import '../../widgets/blog_cover_image.dart';

class BlogDraftEditorPage extends StatefulWidget {
  final String? postId;
  const BlogDraftEditorPage({super.key, this.postId});

  @override
  State<BlogDraftEditorPage> createState() => _BlogDraftEditorPageState();
}

class _BlogDraftEditorPageState extends State<BlogDraftEditorPage> {
  final _service = BlogService();
  final _titleCtrl = TextEditingController();
  final _contentCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  final _coverAltCtrl = TextEditingController();

  /// 見出し画像。読み込み時・保存時の値から変わったときだけ保存内容に含める。
  final _cover = BlogCoverDraft();

  /// 画像を選んでからアップロードが終わるまで true。この間は保存・公開しない。
  bool _isUploadingCover = false;

  bool _isLoading = false;

  /// 既存記事の読み込みに失敗した (または見つからない)。空の欄で上書き保存
  /// しないよう、再読み込みに成功するまで保存・公開・画像操作を止める。
  String? _loadError;
  bool _isSaving = false;
  bool _isPublishing = false;
  bool _showPreview = false;
  List<String> _targetPlatforms = ['qiita', 'devto'];
  String? _savedPostId;

  static const _bg = Color(0xFF0A0A0A);
  static const _card = Color(0xFF1A1A2E);
  static const _orange = Color(0xFFFF6B35);
  static const _green = Color(0xFF4CAF50);
  static const _red = Color(0xFFE53935);

  bool get _isEditMode => widget.postId != null || _savedPostId != null;
  String? get _activePostId => widget.postId ?? _savedPostId;

  @override
  void initState() {
    super.initState();
    if (widget.postId != null) _fetchPost();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _contentCtrl.dispose();
    _notesCtrl.dispose();
    _tagsCtrl.dispose();
    _coverAltCtrl.dispose();
    super.dispose();
  }

  /// 既存記事の読み込み中、または読み込みに失敗している。
  bool get _isLoadLocked => _isLoading || _loadError != null;

  /// 保存・公開中、画像のアップロード中、または記事の読み込みが済んでいない。
  bool get _isBusy =>
      _isSaving || _isPublishing || _isUploadingCover || _isLoadLocked;

  /// 保存・公開を始めてよいか。アップロード中や代替テキストの超過時は止める。
  bool _canSubmit() {
    if (_isBusy) {
      if (_loadError != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('記事を読み込めていないため保存できません')),
        );
      } else if (_isUploadingCover) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('見出し画像のアップロードが終わるまでお待ちください')),
        );
      }
      return false;
    }
    if (_cover.url != null &&
        blogCoverAltLength(_coverAltCtrl.text) > blogCoverAltMaxLength) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('代替テキストは$blogCoverAltMaxLength文字以内にしてください'),
        ),
      );
      return false;
    }
    return true;
  }

  Future<void> _pickCoverImage() async {
    if (_isBusy) return;
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2400,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      // 選択画面の表示中に保存・公開が始まっていたら何もしない。
      if (_isBusy) return;
      // 選んだ時点から (readAsBytes を含めて) 保存・公開を止める。
      setState(() => _isUploadingCover = true);
      final ext =
          BlogService.headingImageExtension(picked.name, picked.mimeType);
      final bytes = await picked.readAsBytes();
      final url = await _service.uploadHeadingImage(bytes, extension: ext);
      if (!mounted) return;
      setState(() {
        _cover.url = url;
        // 別の画像の説明が残らないよう、差し替えに成功したら代替テキストを空にする。
        _coverAltCtrl.clear();
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ 画像のアップロード失敗: $e'),
            backgroundColor: _red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingCover = false);
    }
  }

  void _removeCoverImage() {
    if (_isBusy) return;
    setState(() {
      _cover.url = null;
      _coverAltCtrl.clear();
    });
  }

  List<String> _parseTags(String raw) => raw
      .split(',')
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .take(5)
      .toList();

  Future<void> _fetchPost() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final post = await _service.fetchPost(widget.postId!);
      if (!mounted) return;
      if (post == null) {
        setState(() => _loadError = '記事が見つかりません (削除された可能性があります)');
      } else {
        setState(() {
          _titleCtrl.text = post['title'] as String? ?? '';
          _contentCtrl.text = post['content'] as String? ?? '';
          _notesCtrl.text = post['notes'] as String? ?? '';
          final platforms = post['target_platforms'];
          if (platforms is List) {
            _targetPlatforms = List<String>.from(platforms);
          }
          final rawTags = post['tags'];
          if (rawTags is List && rawTags.isNotEmpty) {
            _tagsCtrl.text = rawTags.join(', ');
          }
          final coverAlt = post['cover_image_alt'] as String? ?? '';
          _cover.load(blogCoverImageUrl(post), coverAlt);
          _coverAltCtrl.text = coverAlt;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loadError = '記事の読み込みに失敗しました: $e');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ 読み込み失敗: $e'), backgroundColor: _red),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<String?> _ensureSaved() async {
    if (_activePostId != null) {
      // 既存記事は本文を自動保存しない (従来どおり) が、見出し画像は公開先
      // (dev.to main_image / OGP) に載るため、公開前に画像欄だけ反映する。
      // 画像欄を変更していなければ何も送らない。
      final change = _cover.pendingChange(_coverAltCtrl.text);
      if (change != null) {
        await _service.updatePost(
          id: _activePostId!,
          coverImageUrl: change.url,
          coverImageAlt: change.url == null ? null : change.alt,
          clearCoverImage: change.url == null,
        );
        _cover.markSaved(change);
      }
      return _activePostId;
    }
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('タイトルを入力してください')),
        );
      }
      return null;
    }
    final cover = BlogCoverChange(
      _cover.url,
      _cover.url == null ? '' : _coverAltCtrl.text.trim(),
    );
    final saved = await _service.insertPost(
      title: title,
      content: _contentCtrl.text,
      targetPlatforms: _targetPlatforms,
      tags: _parseTags(_tagsCtrl.text),
      notes: _notesCtrl.text.trim(),
      coverImageUrl: cover.url,
      coverImageAlt: cover.alt,
    );
    final post = saved['post'];
    final id = saved['id']?.toString() ??
        (post is Map ? post['id']?.toString() : null) ??
        '';
    if (id.isNotEmpty) {
      setState(() {
        _savedPostId = id;
        _cover.markSaved(cover);
      });
    }
    return id.isEmpty ? null : id;
  }

  Future<void> _saveDraft() async {
    if (!_canSubmit()) return;
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('タイトルを入力してください')),
      );
      return;
    }
    setState(() => _isSaving = true);
    try {
      if (_activePostId != null) {
        // 画像欄を変更していなければ cover 項目は送らない (他で消した画像を戻さない)。
        final change = _cover.pendingChange(_coverAltCtrl.text);
        await _service.updatePost(
          id: _activePostId!,
          title: title,
          content: _contentCtrl.text,
          targetPlatforms: _targetPlatforms,
          tags: _parseTags(_tagsCtrl.text),
          notes: _notesCtrl.text.trim(),
          coverImageUrl: change?.url,
          coverImageAlt: change?.url == null ? null : change!.alt,
          clearCoverImage: change != null && change.url == null,
        );
        if (change != null) _cover.markSaved(change);
      } else {
        final cover = BlogCoverChange(
          _cover.url,
          _cover.url == null ? '' : _coverAltCtrl.text.trim(),
        );
        final saved = await _service.insertPost(
          title: title,
          content: _contentCtrl.text,
          targetPlatforms: _targetPlatforms,
          tags: _parseTags(_tagsCtrl.text),
          notes: _notesCtrl.text.trim(),
          coverImageUrl: cover.url,
          coverImageAlt: cover.alt,
        );
        final post = saved['post'];
        final id = saved['id']?.toString() ??
            (post is Map ? post['id']?.toString() : null) ??
            '';
        if (id.isNotEmpty) {
          setState(() {
            _savedPostId = id;
            _cover.markSaved(cover);
          });
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ 下書きを保存しました'),
            backgroundColor: _green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ 保存失敗: $e'), backgroundColor: _red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _publishNow() async {
    if (!_canSubmit()) return;
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('タイトルを入力してください')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _card,
        title: const Text(
          '今すぐ公開',
          style: TextStyle(color: Colors.white, height: 1.5),
        ),
        content: const Text(
          '選択中の投稿先に記事を公開します。よろしいですか？',
          style: TextStyle(color: Colors.white70, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('キャンセル', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _orange),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('投稿', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || !_canSubmit()) return;
    setState(() => _isPublishing = true);
    try {
      final postId = await _ensureSaved();
      if (postId == null || !mounted) {
        setState(() => _isPublishing = false);
        return;
      }
      final res = await _service.publishPost(postId);
      if (!mounted) return;
      final results = res['results'] as Map<String, dynamic>? ?? {};
      final appOk = (results['app'] as Map?)?['ok'] == true;
      final qiitaOk = (results['qiita'] as Map?)?['ok'] == true;
      final devtoOk = (results['devto'] as Map?)?['ok'] == true;
      final platforms = [
        if (appOk) '公式ブログ',
        if (qiitaOk) 'Qiita',
        if (devtoOk) 'dev.to',
      ].join(' + ');
      if (platforms.isNotEmpty && res['status_updated'] != true) {
        // 外部へは投稿できたが、記事の行が posted にならなかった
        // (公開処理中に削除されたなど)。成功と表示して画面を閉じない。
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '⚠️ $platforms へ投稿しましたが、記事の状態を「公開済み」に更新できませんでした。'
              '記事が削除されていないか確認してください',
            ),
            backgroundColor: _red,
          ),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text(platforms.isNotEmpty ? '✅ 投稿完了 $platforms' : '⚠️ 投稿先なし'),
          backgroundColor: platforms.isNotEmpty ? _green : _red,
        ),
      );
      if (platforms.isNotEmpty) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ 投稿失敗: $e'), backgroundColor: _red),
        );
      }
    } finally {
      if (mounted) setState(() => _isPublishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _card,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          _isEditMode ? '下書き編集' : '新規下書き',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => setState(() => _showPreview = !_showPreview),
            icon: Icon(
              _showPreview ? Icons.edit : Icons.preview,
              color: Colors.white70,
              size: 18,
            ),
            label: Text(
              _showPreview ? '編集' : 'プレビュー',
              style: const TextStyle(color: Colors.white70, height: 1.5),
            ),
          ),
          _isPublishing
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _orange,
                    ),
                  ),
                )
              : TextButton.icon(
                  onPressed: _isSaving || _isUploadingCover || _isLoadLocked
                      ? null
                      : _publishNow,
                  icon: const Icon(Icons.send, color: _orange, size: 18),
                  label: const Text(
                    '公開',
                    style: TextStyle(color: _orange, height: 1.5),
                  ),
                ),
          _isSaving
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white54,
                    ),
                  ),
                )
              : TextButton.icon(
                  onPressed:
                      _isPublishing || _isUploadingCover || _isLoadLocked
                          ? null
                          : _saveDraft,
                  icon: const Icon(Icons.save, color: Colors.white70, size: 18),
                  label: const Text(
                    '保存',
                    style: TextStyle(color: Colors.white70, height: 1.5),
                  ),
                ),
          const SizedBox(width: 8),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: _orange))
          : _loadError != null
          ? _buildLoadError()
          : _showPreview
              ? _buildPreview()
              : _buildEditor(),
    );
  }

  Widget _buildLoadError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _loadError!,
              key: const Key('blog_editor_load_error'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, height: 1.5),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: _fetchPost,
              child: const Text('再読み込み'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditor() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _titleCtrl,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
              height: 1.5,
            ),
            decoration: _inputDeco('タイトル *'),
          ),
          const SizedBox(height: 12),
          BlogHeadingImageField(
            url: _cover.url,
            altController: _coverAltCtrl,
            uploading: _isUploadingCover,
            enabled: !_isSaving && !_isPublishing,
            onPick: _pickCoverImage,
            onRemove: _removeCoverImage,
            dark: true,
          ),
          const SizedBox(height: 12),
          _buildPlatformSelector(),
          const SizedBox(height: 12),
          TextField(
            controller: _tagsCtrl,
            style: const TextStyle(color: Colors.white, height: 1.5),
            decoration: _inputDeco('タグ (カンマ区切り、最大5個): Flutter, Supabase, Dart'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notesCtrl,
            style: const TextStyle(color: Colors.white, height: 1.5),
            decoration: _inputDeco('メモ'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _contentCtrl,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontFamily: 'monospace',
              height: 1.6,
            ),
            decoration: _inputDeco('本文 (Markdown) *'),
            maxLines: null,
            minLines: 20,
            maxLength: 100000,
            keyboardType: TextInputType.multiline,
          ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _buildPreview() {
    final content = _contentCtrl.text;
    if (content.isEmpty) {
      return const Center(
        child: Text(
          'プレビューする内容がありません',
          style: TextStyle(color: Colors.white38, height: 1.5),
        ),
      );
    }
    return Markdown(
      data: content,
      padding: const EdgeInsets.all(20),
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: const TextStyle(color: Colors.white70, height: 1.7),
        h1: const TextStyle(
          color: Colors.white,
          fontSize: 24,
          fontWeight: FontWeight.bold,
          height: 1.5,
        ),
        h2: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.bold,
          height: 1.5,
        ),
        h3: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.bold,
          height: 1.5,
        ),
        code: const TextStyle(
          color: Color(0xFFFF6B35),
          fontFamily: 'monospace',
          height: 1.5,
        ),
        codeblockDecoration: BoxDecoration(
          color: const Color(0xFF1A1A2E),
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }

  Widget _buildPlatformSelector() {
    return Row(
      children: [
        const Text(
          '投稿先:',
          style: TextStyle(color: Colors.white54, height: 1.5),
        ),
        const SizedBox(width: 12),
        for (final p in ['app', 'qiita', 'devto'])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              label: Text(
                p == 'app' ? '公式ブログ' : (p == 'devto' ? 'dev.to' : 'Qiita'),
                style: const TextStyle(height: 1.5),
              ),
              selected: _targetPlatforms.contains(p),
              onSelected: (v) {
                setState(() {
                  if (v) {
                    _targetPlatforms.add(p);
                  } else {
                    _targetPlatforms.remove(p);
                  }
                });
              },
              selectedColor: _orange,
              checkmarkColor: Colors.white,
              labelStyle: TextStyle(
                color: _targetPlatforms.contains(p)
                    ? Colors.white
                    : Colors.white54,
              ),
              backgroundColor: Colors.white10,
            ),
          ),
      ],
    );
  }

  InputDecoration _inputDeco(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white38, height: 1.5),
        filled: true,
        fillColor: Colors.white10,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Colors.white24),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Colors.white24),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: _orange),
        ),
        counterStyle: const TextStyle(color: Colors.white38),
      );
}
