// Loads the shared Brain V1 vectors (tools/brain/vectors, written by tools/brain/make_vectors.py).
import 'dart:convert';
import 'dart:io';

const double tol = 1e-6;

Map<String, dynamic> loadVector(String name) =>
    jsonDecode(File('tools/brain/vectors/$name').readAsStringSync()) as Map<String, dynamic>;

double dbl(Object? v) => (v as num).toDouble();
