import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:exif/exif.dart';
import 'package:google_mlkit_face_mesh_detection/google_mlkit_face_mesh_detection.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'face_mesh_detector_service.dart';
import 'mesh_painter.dart';

class GalleryView extends StatefulWidget {
  const GalleryView({super.key});

  @override
  State<GalleryView> createState() => _GalleryViewState();
}

class _GalleryViewState extends State<GalleryView> {
  File? _image;
  final ImagePicker _picker = ImagePicker();
  final FaceMeshDetectorService _detectorService = FaceMeshDetectorService();
  List<FaceMesh> _meshes = [];
  Size? _displaySize;
  bool _isBusy = false;

  @override
  void dispose() {
    _detectorService.dispose();
    super.dispose();
  }

  Future<void> _getImage() async {
    final XFile? pickedFile = await _picker.pickImage(
      source: ImageSource.gallery,
    );
    if (pickedFile != null) {
      setState(() {
        _image = File(pickedFile.path);
        _meshes = [];
      });
      _processImage(pickedFile.path);
    }
  }

  Future<void> _processImage(String path) async {
    setState(() {
      _isBusy = true;
    });

    final inputImage = InputImage.fromFilePath(path);
    final meshes = await _detectorService.processImage(inputImage);
    final data = await _image!.readAsBytes();
    final decodedImage = await decodeImageFromList(data);

    // Check Exif for rotation
    int rotation = 0;
    try {
      final exifData = await readExifFromBytes(data);
      final orientation = exifData['Image Orientation'];
      if (orientation != null) {
        // Only common cases for brevity
        // 1: Horizontal (normal)
        // 3: Rotate 180
        // 6: Rotate 90 CW
        // 8: Rotate 270 CW
        final val = orientation.values.firstAsInt();
        if (val == 6 || val == 8) {
          rotation = 90; // Just flag to swap dimensions
        }
      }
    } catch (e) {
      debugPrint('Exif error: $e');
    }

    if (mounted) {
      setState(() {
        _meshes = meshes;
        // Swap if 90/270 degree rotation (typical for portrait phone pics)
        if (rotation == 90 || rotation == 270) {
          // We need to verify if decodeImageFromList applies it or not.
          // Usually it does NOT apply rotation to the buffer.
          // So we swap logically for display size.
          // But we need to make sure Image.file respects it (it does).
          // So we construct a new "oriented" size.
          // Note: decodedImage still holds raw w/h. Use swapped for UI.
        }

        // Actually, let's just store the size we want to use for the painter
        // If rotation is needed, we swap w and h.
        double w = decodedImage.width.toDouble();
        double h = decodedImage.height.toDouble();

        if (rotation == 90) {
          final temp = w;
          w = h;
          h = temp;
        }

        _displaySize = Size(w, h);

        _isBusy = false;
      });
    }
  }

  void _downloadMesh() async {
    if (_meshes.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('No mesh to download')));
      return;
    }

    final jsonStr = _detectorService.exportMeshToJson(_meshes);
    final directory = await getApplicationDocumentsDirectory();
    final path =
        '${directory.path}/mesh_gallery_${DateTime.now().millisecondsSinceEpoch}.json';
    final file = File(path);
    await file.writeAsString(jsonStr);

    final result = await Share.shareXFiles([
      XFile(path),
    ], text: 'Face Mesh Data');
    if (result.status == ShareResultStatus.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mesh exported successfully')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Gallery Face Mesh')),
      body: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_image != null && _displaySize != null)
                Container(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.7,
                    maxWidth: MediaQuery.of(context).size.width,
                  ),
                  child: AspectRatio(
                    aspectRatio: _displaySize!.aspectRatio,
                    child: CustomPaint(
                      foregroundPainter: MeshPainter(
                        _meshes,
                        _displaySize!,
                        InputImageRotation.rotation0deg,
                        CameraLensDirection.back,
                      ),
                      child: Image.file(
                        _image!,
                        fit: BoxFit
                            .contain, // Contain ensures we see the whole image
                      ),
                    ),
                  ),
                )
              else if (_image == null)
                const Text('Pick an image to start')
              else
                const CircularProgressIndicator(),

              const SizedBox(height: 20),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  ElevatedButton(
                    onPressed: _getImage,
                    child: const Text('Pick Image'),
                  ),
                  if (_meshes.isNotEmpty)
                    ElevatedButton(
                      onPressed: _downloadMesh,
                      child: const Text('Download Mesh'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
