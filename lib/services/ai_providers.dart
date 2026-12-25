import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_keys.dart';
import '../config/app_config.dart';

class ChatTurn {
  final String role; // user | assistant
  final String text;
  const ChatTurn(this.role, this.text);
}

class AiException implements Exception {
  final int? statusCode;
  final String message;
  const AiException(this.message, {this.statusCode});

  /// Rate-limited, out of quota or bad key: skip this provider for a while.
  bool get shouldCoolDown =>
      statusCode == 429 || statusCode == 401 || statusCode == 403 || statusCode == 402;

  @override
  String toString() => 'AiException(${statusCode ?? '-'}): $message';
}

/// Keys and endpoints. Values saved in the app win over lib/config/api_keys.dart.
class AiSettings {
  final String gemini;
  final String groq;
  final String openRouter;
  final String customBaseUrl;
  final String customApiKey;
  final String customModel;

  const AiSettings({
    this.gemini = ApiKeys.gemini,
    this.groq = ApiKeys.groq,
    this.openRouter = ApiKeys.openRouter,
    this.customBaseUrl = ApiKeys.customBaseUrl,
    this.customApiKey = ApiKeys.customApiKey,
    this.customModel = ApiKeys.customModel,
  });

  static String _pick(SharedPreferences prefs, String key, String fallback) {
    final v = prefs.getString(key);
    return (v != null && v.trim().isNotEmpty) ? v.trim() : fallback;
  }

  factory AiSettings.fromPrefs(SharedPreferences prefs) => AiSettings(
        gemini: _pick(prefs, 'ai_gemini', ApiKeys.gemini),
        groq: _pick(prefs, 'ai_groq', ApiKeys.groq),
        openRouter: _pick(prefs, 'ai_openrouter', ApiKeys.openRouter),
        customBaseUrl: _pick(prefs, 'ai_custom_url', ApiKeys.customBaseUrl),
        customApiKey: _pick(prefs, 'ai_custom_key', ApiKeys.customApiKey),
        customModel: _pick(prefs, 'ai_custom_model', ApiKeys.customModel),
      );

  bool get hasAny =>
      gemini.isNotEmpty ||
      groq.isNotEmpty ||
      openRouter.isNotEmpty ||
      (customBaseUrl.isNotEmpty && customModel.isNotEmpty);
}

abstract class AiProvider {
  String get name;
  bool get enabled;
  Future<String> complete({
    required String system,
    required List<ChatTurn> turns,
    double temperature = 0.7,
    int maxTokens = 450,
  });
}

/// Merge consecutive same-role turns, make sure it starts and ends with "user".
List<ChatTurn> normalizeTurns(List<ChatTurn> turns) {
  final merged = <ChatTurn>[];
  for (final t in turns) {
    if (t.text.trim().isEmpty) continue;
    if (merged.isNotEmpty && merged.last.role == t.role) {
      merged[merged.length - 1] = ChatTurn(t.role, '${merged.last.text}\n${t.text}');
    } else {
      merged.add(t);
    }
  }
  while (merged.isNotEmpty && merged.first.role != 'user') {
    merged.removeAt(0);
  }
  while (merged.isNotEmpty && merged.last.role != 'user') {
    merged.removeLast();
  }
  return merged;
}

const _timeout = Duration(seconds: AppConfig.aiTimeoutSeconds);

class GeminiProvider implements AiProvider {
  final String apiKey;
  final String model;
  GeminiProvider(this.apiKey, this.model);

  @override
  String get name => 'gemini';

  @override
  bool get enabled => apiKey.isNotEmpty;

  @override
  Future<String> complete({
    required String system,
    required List<ChatTurn> turns,
    double temperature = 0.7,
    int maxTokens = 450,
  }) async {
    final contents = normalizeTurns(turns)
        .map((t) => {
              'role': t.role == 'user' ? 'user' : 'model',
              'parts': [
                {'text': t.text}
              ],
            })
        .toList();
    final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent');
    final res = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json', 'x-goog-api-key': apiKey},
          body: jsonEncode({
            'systemInstruction': {
              'parts': [
                {'text': system}
              ]
            },
            'contents': contents,
            'generationConfig': {'temperature': temperature, 'maxOutputTokens': maxTokens},
          }),
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw AiException(_short(res.body), statusCode: res.statusCode);
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final cands = data['candidates'] as List?;
    if (cands == null || cands.isEmpty) throw const AiException('Gemini returned no candidates');
    final parts = ((cands.first as Map<String, dynamic>)['content']?['parts']) as List?;
    final text = (parts ?? const [])
        .map((p) => (p as Map<String, dynamic>)['text']?.toString() ?? '')
        .join()
        .trim();
    if (text.isEmpty) throw const AiException('Gemini returned empty text');
    return text;
  }
}

/// Works for Groq, OpenRouter and local servers (Ollama, LM Studio) because
/// they all speak the OpenAI "chat/completions" format.
class OpenAiCompatProvider implements AiProvider {
  @override
  final String name;
  final String baseUrl; // without trailing /chat/completions
  final String apiKey;
  final List<String> models;
  final Map<String, String> extraHeaders;

  OpenAiCompatProvider({
    required this.name,
    required this.baseUrl,
    required this.apiKey,
    required this.models,
    this.extraHeaders = const {},
  });

  @override
  bool get enabled => baseUrl.isNotEmpty && models.isNotEmpty && models.every((m) => m.isNotEmpty);

  @override
  Future<String> complete({
    required String system,
    required List<ChatTurn> turns,
    double temperature = 0.7,
    int maxTokens = 450,
  }) async {
    AiException? last;
    for (final model in models) {
      try {
        return await _one(model, system, turns, temperature, maxTokens);
      } on AiException catch (e) {
        last = e;
        if (e.shouldCoolDown) rethrow;
      }
    }
    throw last ?? const AiException('No model configured');
  }

  Future<String> _one(String model, String system, List<ChatTurn> turns, double temperature,
      int maxTokens) async {
    final messages = <Map<String, String>>[
      {'role': 'system', 'content': system},
      ...normalizeTurns(turns).map((t) => {'role': t.role, 'content': t.text}),
    ];
    final base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final res = await http
        .post(
          Uri.parse('$base/chat/completions'),
          headers: {
            'Content-Type': 'application/json',
            if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
            ...extraHeaders,
          },
          body: jsonEncode({
            'model': model,
            'messages': messages,
            'temperature': temperature,
            'max_tokens': maxTokens,
          }),
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw AiException(_short(res.body), statusCode: res.statusCode);
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final choices = data['choices'] as List?;
    if (choices == null || choices.isEmpty) throw const AiException('No choices returned');
    final msg = (choices.first as Map<String, dynamic>)['message'] as Map<String, dynamic>?;
    final text = (msg?['content'] ?? '').toString().trim();
    if (text.isEmpty) throw const AiException('Empty reply');
    return text;
  }
}

String _short(String body) => body.length > 300 ? body.substring(0, 300) : body;

/// Builds the provider list in priority order. Reorder here if you like,
/// for example put [custom] first to prefer a model on your own PC.
List<AiProvider> buildProviders(AiSettings s) => [
      GeminiProvider(s.gemini, ApiKeys.geminiModel),
      OpenAiCompatProvider(
        name: 'groq',
        baseUrl: s.groq.isEmpty ? '' : 'https://api.groq.com/openai/v1',
        apiKey: s.groq,
        models: s.groq.isEmpty ? const [] : [ApiKeys.groqModel],
      ),
      OpenAiCompatProvider(
        name: 'openrouter',
        baseUrl: s.openRouter.isEmpty ? '' : 'https://openrouter.ai/api/v1',
        apiKey: s.openRouter,
        models: s.openRouter.isEmpty ? const [] : ApiKeys.openRouterModels,
        extraHeaders: const {'X-Title': 'ArogyaCharya'},
      ),
      OpenAiCompatProvider(
        name: 'custom',
        baseUrl: s.customBaseUrl,
        apiKey: s.customApiKey,
        models: s.customModel.isEmpty ? const [] : [s.customModel],
      ),
    ];
