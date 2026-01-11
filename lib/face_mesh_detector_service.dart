import 'dart:convert';

import 'package:google_mlkit_face_mesh_detection/google_mlkit_face_mesh_detection.dart';

class FaceMeshDetectorService {
  final FaceMeshDetector _meshDetector = FaceMeshDetector(
    option: FaceMeshDetectorOptions.faceMesh,
  );

  Future<List<FaceMesh>> processImage(InputImage inputImage) async {
    return _meshDetector.processImage(inputImage);
  }

  Future<void> dispose() async {
    _meshDetector.close();
  }

  String exportMeshToJson(List<FaceMesh> meshes) {
    List<Map<String, dynamic>> jsonList = [];

    for (var mesh in meshes) {
      List<Map<String, double>> points = [];
      for (var contourPoints in mesh.contours.values) {
        if (contourPoints != null) {
          for (var p in contourPoints) {
            points.add({'x': p.x, 'y': p.y});
          }
        }
      }

      // Also include all vertices if available directly, but contours usually cover key parts.
      // The google_mlkit_face_mesh_detection package exposes vertices differently depending on version.
      // Let's use bounding box and contours for now as robust output.

      jsonList.add({
        'boundingBox': {
          'left': mesh.boundingBox.left,
          'top': mesh.boundingBox.top,
          'right': mesh.boundingBox.right,
          'bottom': mesh.boundingBox.bottom,
        },
        // collecting all points from all contours
        'points': points,
      });
    }
    return jsonEncode(jsonList);
  }
}
