import 'package:photo_manager/photo_manager.dart';

class PhotoInfo {
  final String fileName;
  final DateTime createDateTime;

  const PhotoInfo({required this.fileName, required this.createDateTime});

  Map<String, dynamic> toJson() => {
    'fileName': fileName,
    'createDateTime': createDateTime.toIso8601String(),
  };

  factory PhotoInfo.fromJson(Map<String, dynamic> json) {
    return PhotoInfo(
      fileName: json['fileName'] as String,
      createDateTime: DateTime.parse(json['createDateTime'] as String),
    );
  }
}

class GalleryService {
  static Future<Map<String, PhotoInfo>> readGallery() async {
    final filter = FilterOptionGroup(
      orders: [const OrderOption(type: OrderOptionType.createDate, asc: false)],
    );

    final albums = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      onlyAll: true,
      filterOption: filter,
    );

    if (albums.isEmpty) {
      throw StateError('Galerii albumit ei leitud');
    }

    final album = albums.first;
    final total = await album.assetCountAsync;

    final result = <String, PhotoInfo>{};
    const pageSize = 200;

    for (int page = 0; page * pageSize < total; page++) {
      final photos = await album.getAssetListPaged(page: page, size: pageSize);

      if (photos.isEmpty) {
        throw StateError('Galerii lugemine katkes');
      }

      for (final photo in photos) {
        result[photo.id] = PhotoInfo(
          fileName: photo.title ?? 'unknown',
          createDateTime: photo.createDateTime,
        );
      }
    }

    if (result.length != total) {
      throw StateError(
        'Galerii lugemine pole täielik: '
        '${result.length}/$total',
      );
    }

    return result;
  }
}
