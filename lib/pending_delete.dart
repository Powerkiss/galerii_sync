import 'gallery_service.dart';

class PendingDelete {
  final String id;
  final PhotoInfo photo;

  bool oneDriveDone;
  bool dropboxDone;

  PendingDelete({
    required this.id,
    required this.photo,
    this.oneDriveDone = false,
    this.dropboxDone = false,
  });

  bool get completed => oneDriveDone && dropboxDone;

  Map<String, dynamic> toJson() => {
    'id': id,
    'photo': photo.toJson(),
    'oneDriveDone': oneDriveDone,
    'dropboxDone': dropboxDone,
  };

  factory PendingDelete.fromJson(Map<String, dynamic> json) {
    return PendingDelete(
      id: json['id'] as String,
      photo: PhotoInfo.fromJson(
        Map<String, dynamic>.from(json['photo'] as Map),
      ),
      oneDriveDone: json['oneDriveDone'] == true,
      dropboxDone: json['dropboxDone'] == true,
    );
  }
}
