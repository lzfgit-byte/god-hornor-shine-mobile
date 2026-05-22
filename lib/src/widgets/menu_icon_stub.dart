import 'package:flutter/material.dart';

import '../api/ghs_api.dart';
import 'proxy_image.dart';

class MenuIcon extends StatelessWidget {
  const MenuIcon({super.key, required this.api, required this.url});

  final GhsApi api;
  final String url;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return const SizedBox.square(
        dimension: 24,
        child: Icon(Icons.image_outlined, size: 20),
      );
    }
    return SizedBox.square(
      dimension: 24,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: ProxyImage(api: api, url: url, fit: BoxFit.contain),
      ),
    );
  }
}
