import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AiUniversityProviderSelectPage extends StatefulWidget {
  final String facultyCode;
  final String facultyName;
  final String facultyEmoji;
  final String departmentCode;
  final String departmentName;
  final String departmentEmoji;

  const AiUniversityProviderSelectPage({
    super.key,
    required this.facultyCode,
    required this.facultyName,
    required this.facultyEmoji,
    required this.departmentCode,
    required this.departmentName,
    required this.departmentEmoji,
  });

  @override
  State<AiUniversityProviderSelectPage> createState() =>
      _AiUniversityProviderSelectPageState();
}

class _AiUniversityProviderSelectPageState
    extends State<AiUniversityProviderSelectPage> {
  bool _loading = true;
  List<Map<String, dynamic>> _providers = [];

  // Provider lists per department, derived from the provider examples in
  // docs/AI_UNIVERSITY_FACULTY_DEPARTMENT_DESIGN.md. Used when the live
  // content query returns no rows (or fails), mirroring the built-in
  // fallback lists of the faculty/department select pages.
  static const Map<String, List<String>> _fallbackByDepartment = {
    'llm': ['OpenAI', 'Anthropic', 'Meta', 'Mistral', 'Cohere', 'DeepSeek'],
    'image': [
      'Stability AI',
      'Midjourney',
      'DALL-E',
      'Adobe Firefly',
      'Leonardo',
      'Ideogram',
    ],
    'voice': ['ElevenLabs', 'Suno', 'Udio', 'Whisper'],
    'video': ['Runway', 'Pika', 'Sora', 'D-ID', 'HeyGen'],
    'agent': ['LangChain', 'CrewAI', 'AutoGPT', 'DSPy', 'LlamaIndex'],
    'embedding': ['Pinecone', 'Weaviate', 'Qdrant', 'Voyage'],
    'framework': ['HuggingFace', 'NVIDIA NeMo', 'DeepLearning.ai', 'Promptfoo'],
    'aws': ['EC2', 'S3', 'Lambda', 'SageMaker', 'Bedrock', 'RDS', 'DynamoDB'],
    'gcp': ['Compute Engine', 'Cloud Run', 'Vertex AI', 'BigQuery', 'Firebase'],
    'azure': [
      'Azure VM',
      'Azure Functions',
      'Azure OpenAI Service',
      'Cosmos DB',
      'Azure Synapse',
    ],
    'oracle': ['OCI', 'Autonomous DB', 'Oracle AI'],
    'edge': ['Cloudflare Workers', 'Vercel', 'Fly.io', 'Railway', 'Render'],
    'iac': ['Terraform', 'Pulumi', 'CDK', 'Bicep'],
    'cicd': ['GitHub Actions', 'GitLab CI', 'CircleCI', 'ArgoCD'],
    'container': ['Docker', 'Kubernetes', 'Helm'],
    'monitoring': [
      'Datadog',
      'Grafana',
      'Prometheus',
      'New Relic',
      'Honeycomb',
    ],
    'database': ['PostgreSQL', 'MySQL', 'Supabase', 'PlanetScale'],
    'warehouse': ['BigQuery', 'Snowflake', 'Redshift', 'Databricks'],
    'stream': ['Kafka', 'Pulsar', 'Kinesis', 'Pub/Sub'],
    'benchmark': ['MMLU', 'HumanEval', 'SWE-bench', 'WebArena', 'GSM8K'],
    'paper': ['Transformer', 'RLHF', 'Diffusion'],
    'lab': ['OpenAI Research', 'Anthropic Research', 'Stanford', 'MIT'],
  };

  List<Map<String, dynamic>> get _fallback => [
        for (final name in _fallbackByDepartment[widget.departmentCode] ?? [])
          <String, dynamic>{'provider': name},
      ];

  @override
  void initState() {
    super.initState();
    _loadProviders();
  }

  Future<void> _loadProviders() async {
    try {
      final rows = await Supabase.instance.client
          .from('ai_university_content')
          .select(
            'provider, university_departments!inner(department_code)',
          )
          .eq('is_active', true)
          .eq('university_departments.department_code', widget.departmentCode);
      if (mounted) {
        final counts = <String, int>{};
        for (final row in List<Map<String, dynamic>>.from(rows)) {
          final provider = row['provider'] as String?;
          if (provider == null || provider.isEmpty) continue;
          counts[provider] = (counts[provider] ?? 0) + 1;
        }
        final result = [
          for (final entry in counts.entries)
            <String, dynamic>{
              'provider': entry.key,
              'content_count': entry.value,
            },
        ]..sort(
            (a, b) =>
                (a['provider'] as String).compareTo(b['provider'] as String),
          );
        setState(() {
          _providers = result.isEmpty ? _fallback : result;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _providers = _fallback;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${widget.departmentEmoji} ${widget.departmentName}',
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      const Icon(Icons.school_outlined, size: 16),
                      const SizedBox(width: 6),
                      Text(
                        'AI大学 › ${widget.facultyName} › ${widget.departmentName}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color:
                                  colorScheme.onSurface.withValues(alpha: 0.6),
                            ),
                      ),
                    ],
                  ),
                ),
                if (_providers.isEmpty)
                  const Expanded(
                    child: Center(child: Text('プロバイダデータなし')),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: _providers.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, indent: 72),
                      itemBuilder: (context, i) {
                        final p = _providers[i];
                        final provider = p['provider'] as String? ?? '';
                        final count = p['content_count'] as int?;
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          leading: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color:
                                  colorScheme.tertiary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Center(
                              child: Text(
                                provider.isEmpty
                                    ? 'P'
                                    : provider.substring(0, 1).toUpperCase(),
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: colorScheme.tertiary,
                                ),
                              ),
                            ),
                          ),
                          title: Text(
                            provider,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              height: 1.4,
                            ),
                          ),
                          subtitle: count != null
                              ? Text(
                                  '$count 件のコンテンツ',
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.5,
                                    color: colorScheme.onSurface
                                        .withValues(alpha: 0.6),
                                  ),
                                )
                              : null,
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.pushNamed(
                            context,
                            '/ai-university-content',
                            arguments: <String, dynamic>{
                              'faculty_code': widget.facultyCode,
                              'faculty_name': widget.facultyName,
                              'faculty_emoji': widget.facultyEmoji,
                              'department_code': widget.departmentCode,
                              'department_name': widget.departmentName,
                              'department_emoji': widget.departmentEmoji,
                              'provider_code': provider,
                              'provider_name': provider,
                            },
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
    );
  }
}
