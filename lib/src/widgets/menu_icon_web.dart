// ignore_for_file: avoid_web_libraries_in_flutter

// ignore: deprecated_member_use
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';

import '../api/ghs_api.dart';

class MenuIcon extends StatefulWidget {
  const MenuIcon({super.key, required this.api, required this.url});

  final GhsApi api;
  final String url;

  @override
  State<MenuIcon> createState() => _MenuIconState();
}

class _MenuIconState extends State<MenuIcon> {
  late final String _viewType;
  late final html.ImageElement _image;

  @override
  void initState() {
    super.initState();
    _viewType = 'ghs-menu-icon-${DateTime.now().microsecondsSinceEpoch}';
    _image = html.ImageElement()
      ..style.width = '24px'
      ..style.height = '24px'
      ..style.objectFit = 'contain';
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (_) => _image);
    _load();
  }

  @override
  void didUpdateWidget(covariant MenuIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _load();
  }

  Future<void> _load() async {
    if (widget.url.isEmpty) return;
    try {
      final bytes = await widget.api.imageBytes(widget.url);
      if (!mounted || bytes.isEmpty) return;
      final blob = html.Blob([bytes]);
      final objectUrl = html.Url.createObjectUrlFromBlob(blob);
      _image.src = objectUrl;
    } catch (_) {
      _image.src = widget.url;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.url.isEmpty) {
      return const SizedBox.square(
        dimension: 24,
        child: Icon(Icons.image_outlined, size: 20),
      );
    }
    return SizedBox.square(
      dimension: 24,
      child: HtmlElementView(viewType: _viewType),
    );
  }
}
