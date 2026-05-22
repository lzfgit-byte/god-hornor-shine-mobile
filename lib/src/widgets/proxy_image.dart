import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/ghs_api.dart';

class ProxyImage extends StatelessWidget {
  const ProxyImage({
    super.key,
    required this.api,
    required this.url,
    this.fit = BoxFit.contain,
    this.width,
    this.height,
  });

  final GhsApi api;
  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: api.imageBytes(url),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const ColoredBox(
            color: Color(0xfff2f2f2),
            child: Center(
              child: Icon(Icons.broken_image_outlined, color: Colors.grey),
            ),
          );
        }
        if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return const ColoredBox(
            color: Color(0xfff6f6f6),
            child: Center(
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        return Image.memory(
          snapshot.data!,
          width: width,
          height: height,
          fit: fit,
          gaplessPlayback: true,
        );
      },
    );
  }
}
