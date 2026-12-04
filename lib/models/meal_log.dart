import 'meal_type.dart';

/// 食事の記録。
///
/// DBの meal_logs には、クラウド同期のころの列(user_id・sync_status)が
/// 残っているが、もう読み書きしない(SQLite は列を消すのに表を作り直す
/// 必要があり、そこまでする益が無い)
class MealLog {
  final String id;
  final MealType mealType;
  final String? restaurantId;
  final DateTime eatenAt;
  final int? totalPrice;
  final String? note;
  final String? locationTag; // 'home' / SavedPlace.id / null
  final double? latitude;
  final double? longitude;
  final DateTime createdAt;

  const MealLog({
    required this.id,
    required this.mealType,
    this.restaurantId,
    required this.eatenAt,
    this.totalPrice,
    this.note,
    this.locationTag,
    this.latitude,
    this.longitude,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'meal_type': mealType.value,
      'restaurant_id': restaurantId,
      'eaten_at': eatenAt.toIso8601String(),
      'total_price': totalPrice,
      'note': note,
      'location_tag': locationTag,
      'latitude': latitude,
      'longitude': longitude,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory MealLog.fromMap(Map<String, dynamic> map) {
    return MealLog(
      id: map['id'] as String,
      mealType: MealType.fromValue(map['meal_type'] as String),
      restaurantId: map['restaurant_id'] as String?,
      eatenAt: DateTime.parse(map['eaten_at'] as String),
      totalPrice: map['total_price'] as int?,
      note: map['note'] as String?,
      locationTag: map['location_tag'] as String?,
      latitude: map['latitude'] as double?,
      longitude: map['longitude'] as double?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }

  MealLog copyWith({
    MealType? mealType,
    String? restaurantId,
    DateTime? eatenAt,
    int? totalPrice,
    String? note,
    String? locationTag,
    double? latitude,
    double? longitude,
  }) {
    return MealLog(
      id: id,
      mealType: mealType ?? this.mealType,
      restaurantId: restaurantId ?? this.restaurantId,
      eatenAt: eatenAt ?? this.eatenAt,
      totalPrice: totalPrice ?? this.totalPrice,
      note: note ?? this.note,
      locationTag: locationTag ?? this.locationTag,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      createdAt: createdAt,
    );
  }
}
