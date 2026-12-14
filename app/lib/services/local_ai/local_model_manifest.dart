class LocalArtifactSpec {
  final String id;
  final String repoPath;
  final int bytes;
  final double mib;
  final String sha256;

  const LocalArtifactSpec({
    required this.id,
    required this.repoPath,
    required this.bytes,
    required this.mib,
    required this.sha256,
  });

  factory LocalArtifactSpec.fromJson(String id, Map<String, dynamic> json) {
    return LocalArtifactSpec(
      id: id,
      repoPath: json['path']?.toString() ?? '',
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      mib: (json['mib'] as num?)?.toDouble() ?? 0,
      sha256: (json['sha256']?.toString() ?? '').trim().toLowerCase(),
    );
  }
}

class LocalBundleSpec {
  final String id;
  final String quant;
  final String ditPath;
  final String textEncoderPath;
  final String vaePath;
  final double totalMib;
  final double totalGib;

  const LocalBundleSpec({
    required this.id,
    required this.quant,
    required this.ditPath,
    required this.textEncoderPath,
    required this.vaePath,
    required this.totalMib,
    required this.totalGib,
  });

  factory LocalBundleSpec.fromJson(String id, Map<String, dynamic> json) {
    final ditPath = json['dit']?.toString() ?? '';
    return LocalBundleSpec(
      id: id,
      quant: _extractQuant(id, ditPath),
      ditPath: ditPath,
      textEncoderPath: json['text_encoder']?.toString() ?? '',
      vaePath: json['vae']?.toString() ?? '',
      totalMib: (json['total_mib'] as num?)?.toDouble() ?? 0,
      totalGib: (json['total_gib'] as num?)?.toDouble() ?? 0,
    );
  }

  static String _extractQuant(String id, String ditPath) {
    final upper = '$ditPath $id'.toUpperCase();
    if (upper.contains('Q8_0')) return 'Q8_0';
    if (upper.contains('Q5_K_M')) return 'Q5_K_M';
    if (upper.contains('Q4_K_M')) return 'Q4_K_M';
    if (upper.contains('Q3_K_M')) return 'Q3_K_M';
    return id;
  }
}

class LocalModelManifest {
  static const String defaultRepoId = 'ghitatruongle/GHM_V1_Preview-GGUF';
  static const String defaultResolveBaseUrl = 'https://huggingface.co/$defaultRepoId/resolve/main';
  static const String defaultManifestUrl = '$defaultResolveBaseUrl/model_info.json';

  final String repoId;
  final String version;
  final String resolveBaseUrl;
  final Map<String, LocalArtifactSpec> artifactsByPath;
  final List<LocalBundleSpec> bundles;

  const LocalModelManifest({
    required this.repoId,
    required this.version,
    required this.resolveBaseUrl,
    required this.artifactsByPath,
    required this.bundles,
  });

  String resolveDownloadUrl(String repoPath) {
    final cleanBase = resolveBaseUrl.endsWith('/')
        ? resolveBaseUrl.substring(0, resolveBaseUrl.length - 1)
        : resolveBaseUrl;
    final cleanPath = repoPath.startsWith('/') ? repoPath.substring(1) : repoPath;
    return '$cleanBase/$cleanPath';
  }

  LocalBundleSpec? bundleById(String id) {
    for (final b in bundles) {
      if (b.id == id) return b;
    }
    return null;
  }

  List<LocalArtifactSpec> artifactsForBundle(LocalBundleSpec bundle) {
    final out = <LocalArtifactSpec>[];
    for (final path in [bundle.vaePath, bundle.textEncoderPath, bundle.ditPath]) {
      final spec = artifactsByPath[path];
      if (spec != null) {
        out.add(spec);
      }
    }
    return out;
  }

  factory LocalModelManifest.fromModelInfoJson(
    Map<String, dynamic> json, {
    String? resolveBaseUrlOverride,
  }) {
    final repoId = json['repo_id']?.toString().trim().isNotEmpty == true
        ? json['repo_id'].toString().trim()
        : defaultRepoId;
    final version = json['version']?.toString() ?? 'v1-preview-p3-epoch30-ema-gguf';
    final baseUrl = resolveBaseUrlOverride ?? 'https://huggingface.co/$repoId/resolve/main';

    final artifactsMap = <String, LocalArtifactSpec>{};
    final rawArtifacts = json['artifacts'];
    if (rawArtifacts is Map) {
      rawArtifacts.forEach((key, value) {
        if (value is Map) {
          final spec = LocalArtifactSpec.fromJson(
            key.toString(),
            value.map((k, v) => MapEntry(k.toString(), v)),
          );
          if (spec.repoPath.isNotEmpty) {
            artifactsMap[spec.repoPath] = spec;
          }
        }
      });
    }

    final bundleList = <LocalBundleSpec>[];
    final rawBundles = json['recommended_bundles'];
    if (rawBundles is Map) {
      rawBundles.forEach((key, value) {
        if (value is Map) {
          bundleList.add(
            LocalBundleSpec.fromJson(
              key.toString(),
              value.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      });
    }

    return LocalModelManifest(
      repoId: repoId,
      version: version,
      resolveBaseUrl: baseUrl,
      artifactsByPath: artifactsMap,
      bundles: bundleList,
    );
  }

  factory LocalModelManifest.embeddedFallback({String? resolveBaseUrlOverride}) {
    return LocalModelManifest.fromModelInfoJson(
      {
        'repo_id': defaultRepoId,
        'version': 'v1-preview-p3-epoch30-ema-gguf',
        'artifacts': {
          'dit_q8_0': {
            'path': 'dit/ghm-v1-preview-Q8_0.gguf',
            'bytes': 2549527936,
            'mib': 2431.42,
            'sha256': '1e7915d2182c5a645f4ba588afdce550f8e38af3e164ae72fd230bf9fcda27c2',
          },
          'dit_q5_k_m': {
            'path': 'dit/ghm-v1-preview-Q5_K_M.gguf',
            'bytes': 1700140160,
            'mib': 1621.38,
            'sha256': '9b41663b6613112d667522c1d4427c1a76de9a20f749d9f893888801989a47a2',
          },
          'dit_q4_k_m': {
            'path': 'dit/ghm-v1-preview-Q4_K_M.gguf',
            'bytes': 1445710208,
            'mib': 1378.74,
            'sha256': '74e3d9f81b9f0e89d441925ab0e3fbc83d6df157ff15cee4b31646a6ead3db5b',
          },
          'dit_q3_k_m': {
            'path': 'dit/ghm-v1-preview-Q3_K_M.gguf',
            'bytes': 1129421280,
            'mib': 1077.1,
            'sha256': '04e0c254f9cdf708627478b7667af15028ca44f5b47f8dae568dd731b178f2ad',
          },
          'text_encoder_q5_k_m_embq6': {
            'path': 'text_encoder/Qwen3-Embedding-0.6B-Q5_K_M-embQ6.gguf',
            'bytes': 443576896,
            'mib': 423.03,
            'sha256': '5057aae4119d182eb33b0386122d44dc8084c73bd771d33004c92c1b29b22350',
          },
          'text_encoder_q4_k_m_embq6': {
            'path': 'text_encoder/Qwen3-Embedding-0.6B-Q4_K_M-embQ6.gguf',
            'bytes': 395866688,
            'mib': 377.53,
            'sha256': 'b91f87f577d4bc6f5ccd06e574489b7e5692cfd118571b35661faeb67a6d0ee5',
          },
          'vae_bf16': {
            'path': 'vae/vae-BF16.gguf',
            'bytes': 337420928,
            'mib': 321.79,
            'sha256': '0599862ac5d15cd308e1d2e368373aea6c02e25ebd1737ad4a4562a0901b0ef8',
          },
        },
        'recommended_bundles': {
          'high_precision_q8_q5_embq6': {
            'dit': 'dit/ghm-v1-preview-Q8_0.gguf',
            'text_encoder': 'text_encoder/Qwen3-Embedding-0.6B-Q5_K_M-embQ6.gguf',
            'vae': 'vae/vae-BF16.gguf',
            'total_mib': 3176.24,
            'total_gib': 3.102,
          },
          'candidate_1_quality_first': {
            'dit': 'dit/ghm-v1-preview-Q5_K_M.gguf',
            'text_encoder': 'text_encoder/Qwen3-Embedding-0.6B-Q5_K_M-embQ6.gguf',
            'vae': 'vae/vae-BF16.gguf',
            'total_mib': 2366.2,
            'total_gib': 2.311,
          },
          'candidate_2_compact_speed': {
            'dit': 'dit/ghm-v1-preview-Q4_K_M.gguf',
            'text_encoder': 'text_encoder/Qwen3-Embedding-0.6B-Q4_K_M-embQ6.gguf',
            'vae': 'vae/vae-BF16.gguf',
            'total_mib': 2078.06,
            'total_gib': 2.029,
          },
          'ultra_compact_q3_q4_embq6': {
            'dit': 'dit/ghm-v1-preview-Q3_K_M.gguf',
            'text_encoder': 'text_encoder/Qwen3-Embedding-0.6B-Q4_K_M-embQ6.gguf',
            'vae': 'vae/vae-BF16.gguf',
            'total_mib': 1776.42,
            'total_gib': 1.735,
          },
        },
      },
      resolveBaseUrlOverride: resolveBaseUrlOverride,
    );
  }
}
