import 'dart:convert';

class LocalModelFamilySpec {
  final String id;
  final String name;
  final String repoId;
  final String manifestUrl;
  final List<String> mirrorBaseUrls;
  final bool available;

  const LocalModelFamilySpec({
    required this.id,
    required this.name,
    required this.repoId,
    required this.manifestUrl,
    this.mirrorBaseUrls = const [],
    this.available = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'repo_id': repoId,
        'manifest_url': manifestUrl,
        if (mirrorBaseUrls.isNotEmpty) 'mirror_base_urls': mirrorBaseUrls,
        'available': available,
      };

  factory LocalModelFamilySpec.fromJson(Map<String, dynamic> json) {
    final repoId = json['repo_id']?.toString().trim() ?? LocalModelManifest.defaultRepoId;
    final id = json['id']?.toString().trim().isNotEmpty == true
        ? json['id'].toString().trim()
        : repoId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final name = json['name']?.toString().trim().isNotEmpty == true
        ? json['name'].toString().trim()
        : id;
    final rawMirrors = json['mirror_base_urls'];
    final mirrors = <String>[
      if (rawMirrors is List)
        for (final m in rawMirrors)
          if (m.toString().trim().isNotEmpty) m.toString().trim(),
    ];
    final manifestUrl = json['manifest_url']?.toString().trim().isNotEmpty == true
        ? json['manifest_url'].toString().trim()
        : 'https://huggingface.co/$repoId/resolve/main/model_info.json';
    return LocalModelFamilySpec(
      id: id,
      name: name,
      repoId: repoId,
      manifestUrl: manifestUrl,
      mirrorBaseUrls: mirrors,
      available: json['available'] is bool ? json['available'] as bool : true,
    );
  }
}

class LocalArtifactSpec {
  final String id;
  final String repoPath;
  final int bytes;
  final double mib;
  final String sha256;
  final bool shared;
  final String role;
  final List<String> mirrorUrls;

  const LocalArtifactSpec({
    required this.id,
    required this.repoPath,
    required this.bytes,
    required this.mib,
    required this.sha256,
    this.shared = false,
    this.role = '',
    this.mirrorUrls = const [],
  });

  static String inferRole(String id, String repoPath) {
    final low = '$id $repoPath'.toLowerCase();
    if (repoPath.toLowerCase().startsWith('vae/') || low.contains('vae')) return 'vae';
    if (repoPath.toLowerCase().startsWith('text_encoder/') ||
        repoPath.toLowerCase().startsWith('te/') ||
        low.contains('text_encoder') ||
        low.contains('qwen3')) {
      return 'text_encoder';
    }
    if (repoPath.toLowerCase().startsWith('dit/') || low.contains('dit')) return 'dit';
    return 'aux';
  }

  static bool inferShared(String repoPath, String role) {
    final low = repoPath.toLowerCase();
    return role == 'vae' ||
        role == 'text_encoder' ||
        low.startsWith('vae/') ||
        low.startsWith('text_encoder/') ||
        low.startsWith('te/');
  }

  Map<String, dynamic> toJson() => {
        'path': repoPath,
        'bytes': bytes,
        'mib': mib,
        'sha256': sha256,
        'shared': shared,
        if (role.isNotEmpty) 'role': role,
        if (mirrorUrls.isNotEmpty) 'mirror_urls': mirrorUrls,
      };

  factory LocalArtifactSpec.fromJson(String id, Map<String, dynamic> json) {
    final repoPath = json['path']?.toString() ?? '';
    final role = json['role']?.toString().trim().isNotEmpty == true
        ? json['role'].toString().trim()
        : inferRole(id, repoPath);
    final shared = json['shared'] is bool
        ? json['shared'] as bool
        : inferShared(repoPath, role);
    final rawMirrors = json['mirror_urls'];
    final mirrorUrls = <String>[
      if (rawMirrors is List)
        for (final m in rawMirrors)
          if (m.toString().trim().isNotEmpty) m.toString().trim(),
    ];
    return LocalArtifactSpec(
      id: id,
      repoPath: repoPath,
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      mib: (json['mib'] as num?)?.toDouble() ?? 0,
      sha256: (json['sha256']?.toString() ?? '').trim().toLowerCase(),
      shared: shared,
      role: role,
      mirrorUrls: mirrorUrls,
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
  final String modelId;
  final String modelName;
  final List<String> artifactPaths;

  LocalBundleSpec({
    required this.id,
    required this.quant,
    required this.ditPath,
    required this.textEncoderPath,
    required this.vaePath,
    required this.totalMib,
    required this.totalGib,
    this.modelId = 'ghm_v1_preview',
    this.modelName = 'GHM V1 Preview',
    List<String>? artifactPaths,
  }) : artifactPaths = _normalizeArtifactPaths(
          artifactPaths,
          vaePath: vaePath,
          textEncoderPath: textEncoderPath,
          ditPath: ditPath,
        );

  static List<String> _normalizeArtifactPaths(
    List<String>? explicit, {
    required String vaePath,
    required String textEncoderPath,
    required String ditPath,
  }) {
    final seen = <String>{};
    final out = <String>[];
    final src = (explicit != null && explicit.isNotEmpty)
        ? explicit
        : [
            if (vaePath.isNotEmpty) vaePath,
            if (textEncoderPath.isNotEmpty) textEncoderPath,
            if (ditPath.isNotEmpty) ditPath,
          ];
    for (final p in src) {
      final clean = p.trim();
      if (clean.isNotEmpty && seen.add(clean)) {
        out.add(clean);
      }
    }
    return List.unmodifiable(out);
  }

  Map<String, dynamic> toJson() => {
        'dit': ditPath,
        'text_encoder': textEncoderPath,
        'vae': vaePath,
        'total_mib': totalMib,
        'total_gib': totalGib,
        'model_id': modelId,
        'model_name': modelName,
        'artifacts': artifactPaths,
      };

  factory LocalBundleSpec.fromJson(
    String id,
    Map<String, dynamic> json, {
    String defaultModelId = 'ghm_v1_preview',
    String defaultModelName = 'GHM V1 Preview',
  }) {
    final ditPath = json['dit']?.toString() ?? '';
    final textEncoderPath = json['text_encoder']?.toString() ?? '';
    final vaePath = json['vae']?.toString() ?? '';
    final rawArtifacts = json['artifacts'];
    final explicitArtifacts = <String>[
      if (rawArtifacts is List)
        for (final item in rawArtifacts)
          if (item.toString().trim().isNotEmpty) item.toString().trim(),
    ];
    return LocalBundleSpec(
      id: id,
      quant: _extractQuant(id, ditPath),
      ditPath: ditPath,
      textEncoderPath: textEncoderPath,
      vaePath: vaePath,
      totalMib: (json['total_mib'] as num?)?.toDouble() ?? 0,
      totalGib: (json['total_gib'] as num?)?.toDouble() ?? 0,
      modelId: json['model_id']?.toString().trim().isNotEmpty == true
          ? json['model_id'].toString().trim()
          : defaultModelId,
      modelName: json['model_name']?.toString().trim().isNotEmpty == true
          ? json['model_name'].toString().trim()
          : defaultModelName,
      artifactPaths: explicitArtifacts.isNotEmpty ? explicitArtifacts : null,
    );
  }

  static String _extractQuant(String id, String ditPath) {
    final upper = '$ditPath $id'.toUpperCase();
    if (upper.contains('Q8_0')) return 'Q8_0';
    if (upper.contains('Q6_K')) return 'Q6_K';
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

  static const List<LocalModelFamilySpec> knownFamilies = [
    LocalModelFamilySpec(
      id: 'ghm_v1_preview',
      name: 'GHM V1 Preview',
      repoId: 'ghitatruongle/GHM_V1_Preview-GGUF',
      manifestUrl: 'https://huggingface.co/ghitatruongle/GHM_V1_Preview-GGUF/resolve/main/model_info.json',
      available: true,
    ),
    LocalModelFamilySpec(
      id: 'ghm_v1',
      name: 'GHM V1',
      repoId: 'ghitatruongle/GHM_V1-GGUF',
      manifestUrl: 'https://huggingface.co/ghitatruongle/GHM_V1-GGUF/resolve/main/model_info.json',
      available: false,
    ),
  ];

  final String repoId;
  final String version;
  final String resolveBaseUrl;
  final Map<String, LocalArtifactSpec> artifactsByPath;
  final List<LocalBundleSpec> bundles;
  final String modelId;
  final String modelName;
  final List<String> mirrorBaseUrls;
  final List<LocalModelFamilySpec> families;
  final Map<String, String> artifactBaseUrls;

  const LocalModelManifest({
    required this.repoId,
    required this.version,
    required this.resolveBaseUrl,
    required this.artifactsByPath,
    required this.bundles,
    this.modelId = 'ghm_v1_preview',
    this.modelName = 'GHM V1 Preview',
    this.mirrorBaseUrls = const [],
    this.families = const [],
    this.artifactBaseUrls = const {},
  });

  String _cleanBase(String raw) =>
      raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;

  String resolveDownloadUrl(String repoPath) {
    final base = artifactBaseUrls[repoPath] ?? resolveBaseUrl;
    final cleanBase = _cleanBase(base);
    final cleanPath = repoPath.startsWith('/') ? repoPath.substring(1) : repoPath;
    return '$cleanBase/$cleanPath';
  }

  List<String> resolveDownloadUrls(String repoPath) {
    final seen = <String>{};
    final out = <String>[];
    void addUrl(String u) {
      final clean = u.trim();
      if (clean.isNotEmpty && seen.add(clean)) {
        out.add(clean);
      }
    }

    final primary = resolveDownloadUrl(repoPath);
    addUrl(primary);

    final spec = artifactsByPath[repoPath];
    if (spec != null) {
      for (final m in spec.mirrorUrls) {
        addUrl(m);
      }
    }

    final cleanPath = repoPath.startsWith('/') ? repoPath.substring(1) : repoPath;
    for (final mirrorBase in mirrorBaseUrls) {
      addUrl('${_cleanBase(mirrorBase)}/$cleanPath');
    }

    if (primary.startsWith('https://huggingface.co/')) {
      addUrl('https://hf-mirror.com/${primary.substring('https://huggingface.co/'.length)}');
    }
    return out;
  }

  LocalBundleSpec? bundleById(String id) {
    for (final b in bundles) {
      if (b.id == id) return b;
    }
    return null;
  }

  List<LocalArtifactSpec> artifactsForBundle(LocalBundleSpec bundle) {
    final seen = <String>{};
    final out = <LocalArtifactSpec>[];
    for (final path in bundle.artifactPaths) {
      if (!seen.add(path)) continue;
      final spec = artifactsByPath[path];
      if (spec != null) {
        out.add(spec);
      }
    }
    return out;
  }

  List<String> get availableModelIds {
    final seen = <String>{};
    final out = <String>[];
    for (final b in bundles) {
      if (b.modelId.isNotEmpty && seen.add(b.modelId)) {
        out.add(b.modelId);
      }
    }
    return out;
  }

  LocalModelManifest mergeWith(LocalModelManifest other) {
    final mergedArtifacts = Map<String, LocalArtifactSpec>.from(artifactsByPath);
    final mergedBases = <String, String>{
      for (final p in artifactsByPath.keys) p: artifactBaseUrls[p] ?? resolveBaseUrl,
    };
    other.artifactsByPath.forEach((path, spec) {
      mergedArtifacts[path] = spec;
      mergedBases[path] = other.artifactBaseUrls[path] ?? other.resolveBaseUrl;
    });

    final bundleMap = <String, LocalBundleSpec>{
      for (final b in bundles) b.id: b,
    };
    for (final b in other.bundles) {
      bundleMap[b.id] = b;
    }

    final familyMap = <String, LocalModelFamilySpec>{
      for (final f in families) f.id: f,
    };
    for (final f in other.families) {
      familyMap[f.id] = f;
    }

    final mirrorSet = <String>{...mirrorBaseUrls, ...other.mirrorBaseUrls};

    return LocalModelManifest(
      repoId: repoId,
      version: version,
      resolveBaseUrl: resolveBaseUrl,
      artifactsByPath: mergedArtifacts,
      bundles: bundleMap.values.toList(),
      modelId: modelId,
      modelName: modelName,
      mirrorBaseUrls: mirrorSet.toList(),
      families: familyMap.values.toList(),
      artifactBaseUrls: mergedBases,
    );
  }

  Map<String, dynamic> toJson() => {
        'repo_id': repoId,
        'version': version,
        'resolve_base_url': resolveBaseUrl,
        'model_id': modelId,
        'model_name': modelName,
        if (mirrorBaseUrls.isNotEmpty) 'mirror_base_urls': mirrorBaseUrls,
        if (families.isNotEmpty) 'families': families.map((f) => f.toJson()).toList(),
        if (artifactBaseUrls.isNotEmpty) 'artifact_base_urls': artifactBaseUrls,
        'artifacts': {
          for (final e in artifactsByPath.entries) e.value.id: e.value.toJson(),
        },
        'recommended_bundles': {
          for (final b in bundles) b.id: b.toJson(),
        },
      };

  static LocalModelManifest? tryFromJsonString(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = decoded.map((k, v) => MapEntry(k.toString(), v));
      final baseOverride = map['resolve_base_url']?.toString().trim();
      final parsed = LocalModelManifest.fromModelInfoJson(
        map,
        resolveBaseUrlOverride:
            baseOverride != null && baseOverride.isNotEmpty ? baseOverride : null,
      );
      if (parsed.bundles.isEmpty || parsed.artifactsByPath.isEmpty) {
        return null;
      }
      return parsed;
    } catch (_) {
      return null;
    }
  }

  factory LocalModelManifest.fromModelInfoJson(
    Map<String, dynamic> json, {
    String? resolveBaseUrlOverride,
  }) {
    final rawModels = json['models'];
    if (rawModels is List && rawModels.isNotEmpty) {
      LocalModelManifest? combined;
      for (final entry in rawModels) {
        if (entry is! Map) continue;
        final sub = LocalModelManifest.fromModelInfoJson(
          entry.map((k, v) => MapEntry(k.toString(), v)),
          resolveBaseUrlOverride: resolveBaseUrlOverride,
        );
        if (sub.bundles.isEmpty && sub.artifactsByPath.isEmpty) continue;
        combined = combined == null ? sub : combined.mergeWith(sub);
      }
      if (combined != null) {
        final rawFamilies = json['families'];
        if (rawFamilies is List) {
          final parsedFamilies = <LocalModelFamilySpec>[
            for (final f in rawFamilies)
              if (f is Map)
                LocalModelFamilySpec.fromJson(
                  f.map((k, v) => MapEntry(k.toString(), v)),
                ),
          ];
          return LocalModelManifest(
            repoId: combined.repoId,
            version: combined.version,
            resolveBaseUrl: combined.resolveBaseUrl,
            artifactsByPath: combined.artifactsByPath,
            bundles: combined.bundles,
            modelId: combined.modelId,
            modelName: combined.modelName,
            mirrorBaseUrls: combined.mirrorBaseUrls,
            families: parsedFamilies.isNotEmpty ? parsedFamilies : combined.families,
            artifactBaseUrls: combined.artifactBaseUrls,
          );
        }
        return combined;
      }
    }

    final repoId = json['repo_id']?.toString().trim().isNotEmpty == true
        ? json['repo_id'].toString().trim()
        : defaultRepoId;
    final version = json['version']?.toString() ?? 'v1-preview-p3-epoch30-ema-gguf';
    final baseUrl = resolveBaseUrlOverride ?? 'https://huggingface.co/$repoId/resolve/main';
    final modelId = json['model_id']?.toString().trim().isNotEmpty == true
        ? json['model_id'].toString().trim()
        : (repoId.toLowerCase().contains('ghm_v1_preview')
            ? 'ghm_v1_preview'
            : (repoId.toLowerCase().contains('ghm_v1') ? 'ghm_v1' : 'ghm_v1_preview'));
    final modelName = json['model_name']?.toString().trim().isNotEmpty == true
        ? json['model_name'].toString().trim()
        : (modelId == 'ghm_v1' ? 'GHM V1' : 'GHM V1 Preview');

    final rawMirrorBases = json['mirror_base_urls'];
    final mirrorBaseUrls = <String>[
      if (rawMirrorBases is List)
        for (final m in rawMirrorBases)
          if (m.toString().trim().isNotEmpty) m.toString().trim(),
    ];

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
              defaultModelId: modelId,
              defaultModelName: modelName,
            ),
          );
        }
      });
    }

    final rawFamilies = json['families'];
    final families = <LocalModelFamilySpec>[
      if (rawFamilies is List)
        for (final f in rawFamilies)
          if (f is Map)
            LocalModelFamilySpec.fromJson(
              f.map((k, v) => MapEntry(k.toString(), v)),
            ),
    ];

    final rawBases = json['artifact_base_urls'];
    final artifactBaseUrls = <String, String>{};
    if (rawBases is Map) {
      rawBases.forEach((k, v) {
        final s = v?.toString().trim() ?? '';
        if (s.isNotEmpty) {
          artifactBaseUrls[k.toString()] = s;
        }
      });
    }

    return LocalModelManifest(
      repoId: repoId,
      version: version,
      resolveBaseUrl: baseUrl,
      artifactsByPath: artifactsMap,
      bundles: bundleList,
      modelId: modelId,
      modelName: modelName,
      mirrorBaseUrls: mirrorBaseUrls,
      families: families,
      artifactBaseUrls: artifactBaseUrls,
    );
  }

  factory LocalModelManifest.embeddedFallback({String? resolveBaseUrlOverride}) {
    return LocalModelManifest.fromModelInfoJson(
      {
        'repo_id': defaultRepoId,
        'version': 'v1-preview-p3-epoch30-ema-gguf',
        'model_id': 'ghm_v1_preview',
        'model_name': 'GHM V1 Preview',
        'families': knownFamilies.map((f) => f.toJson()).toList(),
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
