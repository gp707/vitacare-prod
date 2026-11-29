import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// A document chosen by the caregiver, from the camera or from files/gallery.
class PickedDocument {
  final Uint8List bytes;
  final String name;

  const PickedDocument(this.bytes, this.name);
}

/// Asks "Take a photo" or "Upload from gallery / files", then returns the chosen file (null if
/// the sheet or the picker is dismissed). Used for Aadhaar, qualification and other documents;
/// the selfie stays camera-only and does not use this. The caller compresses/size-checks.
Future<PickedDocument?> pickDocument(BuildContext context) async {
  final useCamera = await showModalBottomSheet<bool>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const Key('doc-source-camera'),
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => Navigator.of(sheetContext).pop(true),
          ),
          ListTile(
            key: const Key('doc-source-files'),
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Upload from gallery or files'),
            onTap: () => Navigator.of(sheetContext).pop(false),
          ),
        ],
      ),
    ),
  );
  if (useCamera == null) return null;

  if (useCamera) {
    final photo = await ImagePicker().pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
      maxWidth: 2000,
      maxHeight: 2000,
    );
    if (photo == null) return null;
    return PickedDocument(await photo.readAsBytes(), photo.name);
  }

  final result = await FilePickerPlatform.instance.pickFiles();
  if (result.isEmpty) return null;
  final picked = result.single;
  return PickedDocument(await picked.readAsBytes(), picked.name);
}
