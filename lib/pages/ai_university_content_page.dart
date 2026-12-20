import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../widgets/material_tts_button.dart';

class AiUniversityContentPage extends StatefulWidget {
  final String? facultyCode;
  final String? facultyName;
  final String? facultyEmoji;
  final String? departmentCode;
  final String? departmentName;
  final String? departmentEmoji;
  final String? providerCode;
  final String? providerName;
  final Future<List<dynamic>> Function()? publicLoader;

  const AiUniversityContentPage({
    super.key,
    this.facultyCode,
    this.facultyName,
    this.facultyEmoji,
    this.departmentCode,
    this.departmentName,
    this.departmentEmoji,
    this.providerCode,
    this.providerName,
    this.publicLoader,
  });

  @override
  State<AiUniversityContentPage> createState() =>
      _AiUniversityContentPageState();
}

class _AiUniversityContentPageState extends State<AiUniversityContentPage> {
  bool _loading = false;
  List<dynamic> _items = [];
  List<dynamic> _filtered = [];
  String? _error;
  String _searchQuery = '';

  bool get _hasFacultyFilter =>
      widget.facultyCode != null && widget.facultyCode!.isNotEmpty;
  bool get _hasDeptFilter =>
      widget.departmentCode != null && widget.departmentCode!.isNotEmpty;
  String get _providerFilterValue =>
      widget.providerName ?? widget.providerCode ?? '';
  bool get _hasProviderFilter => _providerFilterValue.isNotEmpty;

  Future<void> _fetchPublicContent() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      List<dynamic> all;
      if (widget.publicLoader != null) {
        all = List<dynamic>.from(await widget.publicLoader!());
      } else {
        final client = Supabase.instance.client;
        if (_hasDeptFilter) {
          final selectColumns = _hasFacultyFilter
              ? 'id, university_faculties!inner(faculty_code)'
              : 'id';
          var departmentQuery = client
              .from('university_departments')
              .select(selectColumns)
              .eq('department_code', widget.departmentCode!);
          if (_hasFacultyFilter) {
            departmentQuery = departmentQuery.eq(
              'university_faculties.faculty_code',
              widget.facultyCode!,
            );
          }
          final departments = await departmentQuery.limit(1);
          if (departments.isEmpty) {
            all = [];
          } else {
            final departmentId = departments.first['id']?.toString();
            all = departmentId == null || departmentId.isEmpty
                ? []
                : List<dynamic>.from(
                    await client
                        .from('ai_university_content')
                        .select('*')
                        .eq('is_active', true)
                        .eq('department_id', departmentId)
                        .order('published_at', ascending: false)
                        .limit(500),
                  );
          }
        } else if (_hasFacultyFilter) {
          final faculties = await client
              .from('university_faculties')
              .select('id')
              .eq('faculty_code', widget.facultyCode!)
              .limit(1);
          if (faculties.isEmpty) {
            all = [];
          } else {
            final facultyId = faculties.first['id']?.toString();
            all = facultyId == null || facultyId.isEmpty
                ? []
                : List<dynamic>.from(
                    await client
                        .from('ai_university_content')
                        .select('*')
                        .eq('is_active', true)
                        .eq('faculty_id', facultyId)
                        .order('published_at', ascending: false)
                        .limit(500),
                  );
          }
        } else {
          all = List<dynamic>.from(
            await client
                .from('ai_university_content')
                .select('*')
                .eq('is_active', true)
                .order('published_at', ascending: false)
                .limit(500),
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _items = all;
        _applyFilter();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _items = [];
        _applyFilter();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _fetch() async {
    if (Supabase.instance.client.auth.currentUser == null) {
      await _fetchPublicContent();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final body = <String, dynamic>{
        'action': _hasFacultyFilter
            ? 'university.content_by_faculty'
            : 'university.content_all',
        'limit': 500,
      };
      if (_hasDeptFilter) body['department_code'] = widget.departmentCode;
      if (_hasFacultyFilter && !_hasDeptFilter) {
        body['faculty_code'] = widget.facultyCode;
      }

      final res = await Supabase.instance.client.functions.invoke(
        'ai-hub',
        body: body,
      );
      final data = res.data;
      if (!mounted) return;
      List<dynamic> all;
      if (data is List) {
        all = data;
      } else if (data is Map && data['items'] is List) {
        all = data['items'] as List;
      } else {
        all = [];
      }
      setState(() {
        _items = all;
        _applyFilter();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyFilter() {
    var base = _items;
    if (_hasProviderFilter) {
      // The ai-hub content actions filter by faculty/department only, so
      // the provider layer (Issue #6958) is applied client-side on the
      // provider string each content row already carries.
      final provider = _providerFilterValue.toLowerCase();
      base = base.where((item) {
        final m = item as Map<String, dynamic>? ?? {};
        return m['provider']?.toString().toLowerCase() == provider;
      }).toList();
    }
    if (_searchQuery.isEmpty) {
      _filtered = base;
    } else {
      final q = _searchQuery.toLowerCase();
      _filtered = base.where((item) {
        final m = item as Map<String, dynamic>? ?? {};
        return (m['provider']?.toString().toLowerCase().contains(q) ?? false) ||
            (m['title']?.toString().toLowerCase().contains(q) ?? false) ||
            (m['category']?.toString().toLowerCase().contains(q) ?? false);
      }).toList();
    }
  }

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  String get _pageTitle {
    if (_hasProviderFilter) {
      return _providerFilterValue;
    }
    if (_hasDeptFilter) {
      return '${widget.departmentEmoji ?? ''} ${widget.departmentName ?? '学科'}';
    }
    if (_hasFacultyFilter) {
      return '${widget.facultyEmoji ?? ''} ${widget.facultyName ?? '学部'}';
    }
    return 'AI大学 コンテンツ';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(_pageTitle, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _fetch,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_hasFacultyFilter) _buildBreadcrumb(context, colorScheme),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              decoration: const InputDecoration(
                hintText: '検索...',
                prefixIcon: Icon(Icons.search, size: 20),
                isDense: true,
              ),
              onChanged: (v) => setState(() {
                _searchQuery = v;
                _applyFilter();
              }),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'エラー: $_error',
                              style: const TextStyle(
                                color: Color(0xFFE53935),
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton(
                              onPressed: _fetch,
                              child: const Text('再試行'),
                            ),
                          ],
                        ),
                      )
                    : _filtered.isEmpty
                        ? Center(
                            child: Text(
                              _searchQuery.isNotEmpty
                                  ? '「$_searchQuery」の結果なし'
                                  : 'コンテンツなし',
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(12),
                            itemCount: _filtered.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, i) {
                              final item =
                                  _filtered[i] as Map<String, dynamic>? ?? {};
                              return ListTile(
                                dense: true,
                                onTap: () =>
                                    _showContentDetail(item, colorScheme),
                                leading: Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: colorScheme.primary
                                        .withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(
                                    Icons.school,
                                    size: 18,
                                    color: Color(0xFF6366F1),
                                  ),
                                ),
                                title: Text(
                                  '${item['provider'] ?? ''} — ${item['category'] ?? ''}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                    height: 1.4,
                                  ),
                                ),
                                subtitle: Text(
                                  item['title']?.toString() ?? '',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    height: 1.4,
                                  ),
                                ),
                                trailing: Text(
                                  item['published_at']
                                          ?.toString()
                                          .substring(0, 10) ??
                                      '',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: Color(0xFFB0B0B0),
                                    height: 1.5,
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreadcrumb(BuildContext context, ColorScheme colorScheme) {
    // Issue #6959: the content layer is the fourth layer of the drill-down,
    // so its breadcrumb uses the same single-text form as the faculty,
    // department, and provider layers (Issues #6956-#6958):
    // 'AI大学 › faculty › department › provider'.
    final parts = <String>['AI大学'];
    if (_hasFacultyFilter) {
      parts.add(widget.facultyName ?? '');
    }
    if (_hasDeptFilter) {
      parts.add(widget.departmentName ?? '');
    }
    if (_hasProviderFilter) {
      parts.add(_providerFilterValue);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          const Icon(Icons.school_outlined, size: 16),
          const SizedBox(width: 6),
          Text(
            parts.join(' › '),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.6),
                ),
          ),
        ],
      ),
    );
  }

  void _showContentDetail(Map<String, dynamic> item, ColorScheme colorScheme) {
    final title = item['title']?.toString() ?? '';
    final provider = item['provider']?.toString() ?? '';
    final category = item['category']?.toString() ?? '';
    final publishedValue = item['published_at']?.toString() ?? '';
    final publishedAt = publishedValue.length >= 10
        ? publishedValue.substring(0, 10)
        : publishedValue;
    final content = item['content']?.toString() ?? '';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.86,
          minChildSize: 0.5,
          maxChildSize: 0.96,
          builder: (context, scrollController) {
            return ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        height: 1.35,
                      ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _MetaChip(label: provider),
                    _MetaChip(label: category),
                    if (publishedAt.isNotEmpty) _MetaChip(label: publishedAt),
                  ],
                ),
                const SizedBox(height: 14),
                // Issue #6935: 教材テキストの音声再生 (TTS)
                MaterialTtsButton(title: title, bodyText: content),
                const SizedBox(height: 18),
                MarkdownBody(
                  data: content,
                  styleSheet: MarkdownStyleSheet.fromTheme(
                    Theme.of(context),
                  ).copyWith(
                    p: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          height: 1.65,
                        ),
                    h2: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          height: 1.4,
                        ),
                    codeblockDecoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.75,
                      ),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: colorScheme.outlineVariant.withValues(
                          alpha: 0.7,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colorScheme.primary.withValues(alpha: 0.16)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
