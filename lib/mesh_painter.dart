import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_mesh_detection/google_mlkit_face_mesh_detection.dart';
import 'coordinates_translator.dart';

class MeshPainter extends CustomPainter {
  final List<FaceMesh> meshes;
  final Size imageSize;
  final InputImageRotation rotation;
  final CameraLensDirection cameraLensDirection;

  MeshPainter(
    this.meshes,
    this.imageSize,
    this.rotation,
    this.cameraLensDirection,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final Paint pointPaint = Paint()
      ..style = PaintingStyle.fill
      ..strokeWidth = 2
      ..color = Colors.white;

    for (final FaceMesh mesh in meshes) {
      // Draw Connectors or Triangles would be nice, but let's fix points first.

      // Using contours.values for safe iteration
      for (final contourPoints in mesh.contours.values) {
        if (contourPoints != null) {
          for (final point in contourPoints) {
            final double x = translateX(
              point.x,
              size,
              imageSize,
              rotation,
              cameraLensDirection,
            );
            final double y = translateY(
              point.y,
              size,
              imageSize,
              rotation,
              cameraLensDirection,
            );
            // TWEAK SIZE HERE: Change the second argument (currently 3) to adjust dot radius
            canvas.drawCircle(Offset(x, y), 5, pointPaint);
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(MeshPainter oldDelegate) {
    return oldDelegate.meshes != meshes ||
        oldDelegate.imageSize != imageSize ||
        oldDelegate.rotation != rotation ||
        oldDelegate.cameraLensDirection != cameraLensDirection;
  }
}
