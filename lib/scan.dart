import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hub_link/hub_link.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Platforms with a camera mobile_scanner supports. Elsewhere callers fall
/// back to pasting.
bool get canScan => !kIsWeb && (Platform.isIOS || Platform.isAndroid || Platform.isMacOS);

/// The scanned text as a home-bridge pairing code, or null if it isn't one.
String? pairCodeFrom(String? raw) {
  final c = raw?.trim() ?? '';
  try {
    PairInfo.decode(c);
    return c;
  } catch (_) {
    return null;
  }
}

/// Opens the camera and returns the first QR code's text (null if cancelled).
Future<String?> scanQr(BuildContext context, String title) =>
    Navigator.push<String>(
        context, MaterialPageRoute(builder: (_) => _ScanPage(title)));

class _ScanPage extends StatefulWidget {
  final String title;
  const _ScanPage(this.title);
  @override
  State<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<_ScanPage> {
  bool _done = false;
  final _cam = MobileScannerController();

  @override
  void dispose() {
    _cam.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title), actions: [
          // No camera handy: paste the code from the clipboard instead.
          IconButton(
            tooltip: 'Paste the code instead',
            icon: const Icon(Icons.content_paste_rounded),
            onPressed: () async {
              final t = (await Clipboard.getData('text/plain'))?.text?.trim();
              if (!context.mounted) return;
              if (t == null || t.isEmpty) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Nothing to paste: copy the code first')));
                return;
              }
              _done = true;
              Navigator.pop(context, t);
            },
          ),
          if (!Platform.isMacOS)
            IconButton(tooltip: 'Torch', icon: const Icon(Icons.flashlight_on_outlined), onPressed: _cam.toggleTorch),
        ]),
        body: Stack(children: [
          MobileScanner(
          controller: _cam,
          onDetect: (capture) {
            final v = capture.barcodes.firstOrNull?.rawValue;
            if (_done || v == null || v.isEmpty) return;
            _done = true;
            Navigator.pop(context, v);
          },
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? 'Camera access is off for Printer Hub. Allow it in the system settings, or paste the code instead (top right).'
                      : 'Camera unavailable: ${error.errorCode.name}. You can paste the code instead (top right).',
                  textAlign: TextAlign.center),
            ),
          ),
          ),
          // Where to hold the code.
          IgnorePointer(
            child: Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white70, width: 2),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        ]),
      );
}
