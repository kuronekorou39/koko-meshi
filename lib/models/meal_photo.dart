import 'dart:convert';

import '../database/photo_paths.dart';

class MealPhoto {
  final String id;
  final String mealLogId;
  final String localPath;
  final String? originalLocalPath; // 編集前のオリジナル画像パス
  final String? originalUrl;
  final String? thumbnailUrl;
  /// pending / processing / completed / failed / skipped / unavailable
  ///
  /// `unavailable` は写真の実体(オリジナルもサムネイルも)が失われていて
  /// 解析しようがない状態。`failed` は毎バッチで再試行されるので、直る
  /// 見込みが無いものを永久に蒸し返さないために分けている
  final String aiStatus;
  final String? aiError; // 解析できなかった理由(failed/unavailable時。表示用)
  final String? aiMenuName;
  final int? aiEstimatedPrice;
  final int? aiEstimatedCalories;
  final String? aiCuisineGenre;
  final String? aiModel; // 解析に使用したAIモデル名

  /// 解析の確からしさ 'high' / 'low'。低いときは利用者に選んでもらう
  final String? aiConfidence;

  /// 答えが割れたときの候補(JSON配列の文字列)。先頭が採用中のもの
  final String? aiCandidates;
  final String? userCorrectedName;
  final int? userCorrectedPrice;
  final int? userCorrectedCalories;
  final String? aiHint; // 再解析時にユーザーが与える料理特定のキーワード(ローカル専用)
  final String uploadStatus; // pending / uploaded
  final bool skipAi; // AI解析をスキップ（顔写真など）
  final String? editParamsJson; // 切り抜き編集パラメータ（JSON）
  final DateTime shotAt;
  final double? latitude;
  final double? longitude;
  final DateTime createdAt;

  const MealPhoto({
    required this.id,
    required this.mealLogId,
    required this.localPath,
    this.originalLocalPath,
    this.originalUrl,
    this.thumbnailUrl,
    this.aiStatus = 'pending',
    this.aiError,
    this.aiMenuName,
    this.aiEstimatedPrice,
    this.aiEstimatedCalories,
    this.aiCuisineGenre,
    this.aiModel,
    this.aiConfidence,
    this.aiCandidates,
    this.userCorrectedName,
    this.userCorrectedPrice,
    this.userCorrectedCalories,
    this.aiHint,
    this.uploadStatus = 'pending',
    this.skipAi = false,
    this.editParamsJson,
    required this.shotAt,
    this.latitude,
    this.longitude,
    required this.createdAt,
  });

  /// 解析が割れていて、利用者に選んでもらいたい状態か。
  /// 手で直したものは確定済みとして扱う(選び直しを促さない)
  bool get needsNameReview =>
      aiConfidence == 'low' && userCorrectedName == null;

  /// 候補の一覧。保存されていなければ空
  List<String> get candidateNames {
    final raw = aiCandidates;
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List).cast<String>();
    } catch (_) {
      return const [];
    }
  }

  /// 表示用のメニュー名（ユーザー修正値を優先）
  String? get displayName => userCorrectedName ?? aiMenuName;

  /// 表示用の価格（ユーザー修正値を優先）
  int? get displayPrice => userCorrectedPrice ?? aiEstimatedPrice;

  /// 表示用のカロリー（ユーザー修正値を優先）
  int? get displayCalories => userCorrectedCalories ?? aiEstimatedCalories;

  /// DBの行にする。写真のパスはドキュメントディレクトリからの相対パスで
  /// 書く([PhotoPaths])。読むときに [MealPhoto.fromMap] が絶対パスに戻す
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'meal_log_id': mealLogId,
      'local_path': PhotoPaths.toStored(localPath),
      'original_local_path': _stored(originalLocalPath),
      'original_url': originalUrl,
      'thumbnail_url': _stored(thumbnailUrl),
      'ai_status': aiStatus,
      'ai_error': aiError,
      'ai_menu_name': aiMenuName,
      'ai_estimated_price': aiEstimatedPrice,
      'ai_estimated_calories': aiEstimatedCalories,
      'ai_cuisine_genre': aiCuisineGenre,
      'ai_model': aiModel,
      'ai_confidence': aiConfidence,
      'ai_candidates': aiCandidates,
      'user_corrected_name': userCorrectedName,
      'user_corrected_price': userCorrectedPrice,
      'user_corrected_calories': userCorrectedCalories,
      'ai_hint': aiHint,
      'upload_status': uploadStatus,
      'skip_ai': skipAi ? 1 : 0,
      'edit_params': editParamsJson,
      'shot_at': shotAt.toIso8601String(),
      'latitude': latitude,
      'longitude': longitude,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory MealPhoto.fromMap(Map<String, dynamic> map) {
    return MealPhoto(
      id: map['id'] as String,
      mealLogId: map['meal_log_id'] as String,
      localPath: PhotoPaths.resolve(map['local_path'] as String),
      originalLocalPath: _resolved(map['original_local_path'] as String?),
      originalUrl: map['original_url'] as String?,
      thumbnailUrl: _resolved(map['thumbnail_url'] as String?),
      aiStatus: map['ai_status'] as String? ?? 'pending',
      aiError: map['ai_error'] as String?,
      aiMenuName: map['ai_menu_name'] as String?,
      aiEstimatedPrice: map['ai_estimated_price'] as int?,
      aiEstimatedCalories: map['ai_estimated_calories'] as int?,
      aiCuisineGenre: map['ai_cuisine_genre'] as String?,
      aiModel: map['ai_model'] as String?,
      aiConfidence: map['ai_confidence'] as String?,
      aiCandidates: map['ai_candidates'] as String?,
      userCorrectedName: map['user_corrected_name'] as String?,
      userCorrectedPrice: map['user_corrected_price'] as int?,
      userCorrectedCalories: map['user_corrected_calories'] as int?,
      aiHint: map['ai_hint'] as String?,
      uploadStatus: map['upload_status'] as String? ?? 'pending',
      skipAi: (map['skip_ai'] as int?) == 1,
      editParamsJson: map['edit_params'] as String?,
      shotAt: DateTime.parse(map['shot_at'] as String),
      latitude: map['latitude'] as double?,
      longitude: map['longitude'] as double?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }

  static String? _stored(String? path) =>
      path == null ? null : PhotoPaths.toStored(path);

  static String? _resolved(String? stored) =>
      stored == null ? null : PhotoPaths.resolve(stored);

  /// 一部を差し替えた写しを返す。
  ///
  /// null を渡した値は元のまま残る。消したい値は `clear〜` で消す。
  /// `clear〜` と新しい値を両方渡したときは新しい値が入る(「前の値は
  /// 引き継がず、これで置き換える」を1回で書ける)。
  MealPhoto copyWith({
    String? localPath,
    String? originalLocalPath,
    String? originalUrl,
    String? thumbnailUrl,
    String? aiStatus,
    String? aiError,
    bool clearAiError = false,
    String? aiMenuName,
    int? aiEstimatedPrice,
    int? aiEstimatedCalories,
    String? aiCuisineGenre,
    String? aiModel,
    String? aiConfidence,
    bool clearConfidence = false,
    String? aiCandidates,
    bool clearCandidates = false,

    /// 解析の結果(料理名・推定値・ジャンル・モデル・確からしさ・候補)を
    /// 消す。新しい結果で置き換えるときに、前の結果の値が混ざらないように
    bool clearAiResult = false,
    String? userCorrectedName,
    int? userCorrectedPrice,
    int? userCorrectedCalories,
    bool clearUserCorrections = false,
    String? aiHint,
    bool clearAiHint = false,
    String? uploadStatus,
    bool? skipAi,
    String? editParamsJson,
    bool clearEditParams = false,
  }) {
    T? pick<T>(T? value, bool clear, T? current) =>
        value ?? (clear ? null : current);

    return MealPhoto(
      id: id,
      mealLogId: mealLogId,
      localPath: localPath ?? this.localPath,
      originalLocalPath: originalLocalPath ?? this.originalLocalPath,
      originalUrl: originalUrl ?? this.originalUrl,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      aiStatus: aiStatus ?? this.aiStatus,
      aiError: pick(aiError, clearAiError, this.aiError),
      aiMenuName: pick(aiMenuName, clearAiResult, this.aiMenuName),
      aiEstimatedPrice:
          pick(aiEstimatedPrice, clearAiResult, this.aiEstimatedPrice),
      aiEstimatedCalories:
          pick(aiEstimatedCalories, clearAiResult, this.aiEstimatedCalories),
      aiCuisineGenre: pick(aiCuisineGenre, clearAiResult, this.aiCuisineGenre),
      aiModel: pick(aiModel, clearAiResult, this.aiModel),
      aiConfidence: pick(
          aiConfidence, clearConfidence || clearAiResult, this.aiConfidence),
      aiCandidates: pick(
          aiCandidates, clearCandidates || clearAiResult, this.aiCandidates),
      userCorrectedName:
          pick(userCorrectedName, clearUserCorrections, this.userCorrectedName),
      userCorrectedPrice: pick(
          userCorrectedPrice, clearUserCorrections, this.userCorrectedPrice),
      userCorrectedCalories: pick(userCorrectedCalories, clearUserCorrections,
          this.userCorrectedCalories),
      aiHint: pick(aiHint, clearAiHint, this.aiHint),
      uploadStatus: uploadStatus ?? this.uploadStatus,
      skipAi: skipAi ?? this.skipAi,
      editParamsJson: pick(editParamsJson, clearEditParams, this.editParamsJson),
      shotAt: shotAt,
      latitude: latitude,
      longitude: longitude,
      createdAt: createdAt,
    );
  }
}
