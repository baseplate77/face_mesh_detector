import 'dart:io';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_mesh_detection/google_mlkit_face_mesh_detection.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'face_mesh_detector_service.dart';
import 'mesh_painter.dart';

class CameraView extends StatefulWidget {
  final List<CameraDescription> cameras;

  const CameraView({super.key, required this.cameras});

  @override
  State<CameraView> createState() => _CameraViewState();
}

class _CameraViewState extends State<CameraView> {
  CameraController? _controller;
  int _cameraIndex = -1;
  bool _isBusy = false;
  final FaceMeshDetectorService _detectorService = FaceMeshDetectorService();
  List<FaceMesh> _meshes = [];
  CustomPaint? _customPaint;

  @override
  void initState() {
    super.initState();
    if (widget.cameras.isNotEmpty) {
      // Find front camera preferably
      _cameraIndex = widget.cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      if (_cameraIndex == -1) _cameraIndex = 0;
      _startLiveFeed();
    }
  }

  @override
  void dispose() {
    _stopLiveFeed();
    _detectorService.dispose();
    super.dispose();
  }

  Future<void> _startLiveFeed() async {
    final camera = widget.cameras[_cameraIndex];
    _controller = CameraController(
      camera,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid
          ? ImageFormatGroup.nv21
          : ImageFormatGroup.bgra8888,
    );

    _controller?.initialize().then((_) {
      if (!mounted) return;
      _controller?.startImageStream(_processCameraImage);
      setState(() {});
    });
  }

  Future<void> _stopLiveFeed() async {
    await _controller?.stopImageStream();
    await _controller?.dispose();
    _controller = null;
  }

  void _processCameraImage(CameraImage image) {
    final inputImage = _inputImageFromCameraImage(image);
    if (inputImage == null) return;
    _processImage(inputImage);
  }

  Future<void> _processImage(InputImage inputImage) async {
    if (_isBusy) return;
    _isBusy = true;

    final meshes = await _detectorService.processImage(inputImage);

    if (mounted) {
      if (inputImage.metadata?.size != null &&
          inputImage.metadata?.rotation != null) {
        setState(() {
          _meshes = meshes;
          // Note: MLKit's inputImage.metadata.size is usually the buffer size (e.g. 1280x720)
          // The MeshPainter expects this original size to scale correctly.
          final size = inputImage.metadata!.size;
          final painter = MeshPainter(
            meshes,
            size,
            inputImage.metadata!.rotation,
            widget.cameras[_cameraIndex].lensDirection,
          );
          _customPaint = CustomPaint(painter: painter);
        });
      } else {
        // Clear if not valid or show text results
        setState(() {
          _meshes = [];
          _customPaint = null;
        });
      }
    }

    _isBusy = false;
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
        '${directory.path}/mesh_${DateTime.now().millisecondsSinceEpoch}.json';
    final file = File(path);
    await file.writeAsString(jsonStr);

    // Share functionality
    final result = await Share.shareXFiles([
      XFile(path),
    ], text: 'Face Mesh Data');
    if (result.status == ShareResultStatus.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mesh exported successfully')),
      );
    }
  }

  InputImage? _inputImageFromCameraImage(CameraImage image) {
    if (_controller == null) return null;

    final camera = widget.cameras[_cameraIndex];
    final sensorOrientation = camera.sensorOrientation;

    InputImageRotation? rotation;
    if (Platform.isIOS) {
      rotation = InputImageRotationValue.fromRawValue(sensorOrientation);
    } else if (Platform.isAndroid) {
      var rotationCompensation =
          _orientations[_controller!.value.deviceOrientation];
      if (rotationCompensation == null) return null;
      if (camera.lensDirection == CameraLensDirection.front) {
        // front-facing
        rotationCompensation = (sensorOrientation + rotationCompensation) % 360;
      } else {
        // back-facing
        rotationCompensation =
            (sensorOrientation - rotationCompensation + 360) % 360;
      }
      rotation = InputImageRotationValue.fromRawValue(rotationCompensation);
    }
    if (rotation == null) return null;

    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null ||
        (Platform.isAndroid && format != InputImageFormat.nv21) ||
        (Platform.isIOS && format != InputImageFormat.bgra8888)) {
      // Mode fallback or warning could be good, but stick to standard support
    }

    // Since format might be null on some devices/simulators, we check carefully.
    if (format == null) return null;

    return InputImage.fromBytes(
      bytes: _concatenatePlanes(image.planes),
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation, // used to be rotation,
        format: format,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  Uint8List _concatenatePlanes(List<Plane> planes) {
    final allBytes = WriteBuffer();
    for (final plane in planes) {
      allBytes.putUint8List(plane.bytes);
    }
    return allBytes.done().buffer.asUint8List();
  }

  final _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  @override
  Widget build(BuildContext context) {
    if (_controller == null || !_controller!.value.isInitialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Live Face Mesh')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            fit: StackFit.expand,
            children: [
              if (_controller != null && _controller!.value.isInitialized)
                CameraPreview(_controller!),

              if (_customPaint != null) _customPaint!,

              Positioned(
                bottom: 30,
                left: 0,
                right: 0,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FloatingActionButton(
                      heroTag: 'download',
                      onPressed: _downloadMesh,
                      child: const Icon(Icons.download),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
