import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/ghs_api.dart';

class ProxyImage extends StatelessWidget {
  const ProxyImage({
    super.key,
    required this.api,
    required this.url,
    this.fit = BoxFit.contain,
    this.width,
    this.height,
    this.onErrorTap,
  });

  final GhsApi api;
  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final VoidCallback? onErrorTap;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: api.imageBytes(url),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _ImageErrorPlaceholder(
            width: width,
            height: height,
            onTap: onErrorTap ?? () => _openOriginalUrl(context),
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

  Future<void> _openOriginalUrl(BuildContext context) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法打开图片链接')));
    }
  }
}

class _ImageErrorPlaceholder extends StatelessWidget {
  const _ImageErrorPlaceholder({
    required this.width,
    required this.height,
    required this.onTap,
  });

  final double? width;
  final double? height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xfff2f2f2),
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: width ?? double.infinity,
          height: height ?? 180,
          child: const Center(
            child: Icon(Icons.broken_image_outlined, color: Colors.grey),
          ),
        ),
      ),
    );
  }
}
