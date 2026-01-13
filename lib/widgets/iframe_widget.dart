import 'dart:html' as html;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:accessitest/theme.dart';
import 'dart:ui_web' as ui_web;

class IframeWidgetBridge extends StatefulWidget {
  final Function(bool entering) onFocusEnter;
  final Function(bool forward) onExit;

  const IframeWidgetBridge({
    super.key,
    required this.onFocusEnter,
    required this.onExit,
  });

  @override
  IframeWidgetBridgeState createState() => IframeWidgetBridgeState();
}

class IframeWidgetBridgeState extends State<IframeWidgetBridge> {
  static const String viewType = 'iframe-widget';
  static bool _registered = false;
  html.IFrameElement? _iframe;

  @override
  void initState() {
    super.initState();
    if (!_registered) {
      _registerIframe();
      _registered = true;
    }
    _setupMessageListener();
  }

  // Public API: called from Flutter when the iframe container receives focus
  void focusFirstIframeField() {
    try {
      debugPrint('IframeWidgetBridge: focusing FIRST iframe field');
      _iframe?.contentWindow?.postMessage({'type': 'focus-first'}, '*');
    } catch (e) {
      debugPrint('Failed to focus iframe first field: $e');
    }
  }

  // Public API: called from Flutter when entering iframe via reverse traversal (Shift+Tab)
  void focusLastIframeField() {
    try {
      debugPrint('IframeWidgetBridge: focusing LAST iframe field');
      _iframe?.contentWindow?.postMessage({'type': 'focus-last'}, '*');
    } catch (e) {
      debugPrint('Failed to focus iframe last field: $e');
    }
  }

  void _registerIframe() {
    ui_web.platformViewRegistry.registerViewFactory(
      viewType,
      (int viewId) {
        final element = html.IFrameElement()
          ..style.border = 'none'
          ..style.width = '100%'
          ..style.height = '100%'
          ..srcdoc = _getHtmlContent();
        element.onLoad.listen((_) {
          // Store reference for future focus control
          _iframe = element;
        });
        return element;
      },
    );
  }

  void _setupMessageListener() {
    html.window.onMessage.listen((event) {
      if (event.data is Map) {
        final data = event.data as Map;
        if (data['type'] == 'exit') {
          widget.onExit(data['forward'] == true);
        } else if (data['type'] == 'focus') {
          widget.onFocusEnter(true);
        }
      }
    });
  }

  String _getHtmlContent() {
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <style>
    * {
      margin: 0;
      padding: 0;
      box-sizing: border-box;
    }
    
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
      padding: 16px;
      background: #f8fafc;
    }
    
    .form-container {
      display: flex;
      flex-direction: column;
      gap: 16px;
    }
    
    .form-field {
      position: relative;
      background: white;
      border: 1px solid #cbd5e1;
      border-radius: 12px;
      padding: 12px 16px 12px 48px;
      transition: all 0.2s ease;
    }
    
    .form-field:focus-within {
      border: 2px solid #7c3aed;
      padding: 11px 15px 11px 47px;
      box-shadow: 0 0 0 3px rgba(124, 58, 237, 0.1);
    }
    
    .form-field-icon {
      position: absolute;
      left: 16px;
      top: 50%;
      transform: translateY(-50%);
      color: #7c3aed;
      font-size: 20px;
    }
    
    .form-field input {
      width: 100%;
      border: none;
      outline: none;
      font-size: 16px;
      color: #0f172a;
      background: transparent;
    }
    
    .form-field input::placeholder {
      color: #94a3b8;
    }
    
    .form-field label {
      position: absolute;
      left: 48px;
      top: -8px;
      background: white;
      padding: 0 4px;
      font-size: 12px;
      color: #7c3aed;
      font-weight: 500;
      opacity: 0;
      transition: opacity 0.2s ease;
    }
    
    .form-field:focus-within label,
    .form-field.has-value label {
      opacity: 1;
    }
    
    .iframe-header {
      background: linear-gradient(135deg, #ede9fe 0%, #e0f2fe 100%);
      border: 1px solid rgba(124, 58, 237, 0.3);
      border-radius: 12px;
      padding: 12px 16px;
      margin-bottom: 16px;
      display: flex;
      align-items: center;
      gap: 12px;
    }
    
    .iframe-header-icon {
      font-size: 24px;
    }
    
    .iframe-header-text h3 {
      font-size: 16px;
      font-weight: 600;
      color: #4c1d95;
      margin-bottom: 2px;
    }
    
    .iframe-header-text p {
      font-size: 13px;
      color: #6d28d9;
    }
  </style>
</head>
<body>
  <div class="iframe-header">
    <div class="iframe-header-icon">🌐</div>
    <div class="iframe-header-text">
      <h3>Iframe Content</h3>
      <p>These fields are rendered in an embedded iframe</p>
    </div>
  </div>
  
  <form class="form-container" id="iframeForm">
    <div class="form-field" id="field1">
      <span class="form-field-icon">📍</span>
      <label for="input1">Iframe Field 4</label>
      <input type="text" id="input1" placeholder="Iframe Field 4" autocomplete="off">
    </div>
    
    <div class="form-field" id="field2">
      <span class="form-field-icon">🏢</span>
      <label for="input2">Iframe Field 5</label>
      <input type="text" id="input2" placeholder="Iframe Field 5" autocomplete="off">
    </div>
    
    <div class="form-field" id="field3">
      <span class="form-field-icon">🌍</span>
      <label for="input3">Iframe Field 6</label>
      <input type="text" id="input3" placeholder="Iframe Field 6" autocomplete="off">
    </div>
  </form>
  
  <script>
    const inputs = [
      document.getElementById('input1'),
      document.getElementById('input2'),
      document.getElementById('input3')
    ];
    
    const fields = [
      document.getElementById('field1'),
      document.getElementById('field2'),
      document.getElementById('field3')
    ];
    
    // Update field appearance based on value
    inputs.forEach((input, index) => {
      input.addEventListener('input', () => {
        if (input.value) {
          fields[index].classList.add('has-value');
        } else {
          fields[index].classList.remove('has-value');
        }
      });
      
      input.addEventListener('focus', () => {
        window.parent.postMessage({ type: 'focus' }, '*');
      });
    });
    
    // Handle keyboard navigation
    inputs.forEach((input, index) => {
      input.addEventListener('keydown', (e) => {
        if (e.key === 'Tab') {
          if (e.shiftKey) {
            // Shift+Tab: backward navigation
            if (index === 0) {
              e.preventDefault();
              window.parent.postMessage({ type: 'exit', forward: false }, '*');
            }
          } else {
            // Tab: forward navigation
            if (index === inputs.length - 1) {
              e.preventDefault();
              window.parent.postMessage({ type: 'exit', forward: true }, '*');
            }
          }
        }
      });
    });
    
    // Receive commands from Flutter to move focus inside iframe
    window.addEventListener('message', (e) => {
      try {
        const data = e.data || {};
        if (data.type === 'focus-first') {
          inputs[0]?.focus();
        } else if (data.type === 'focus-last') {
          inputs[inputs.length - 1]?.focus();
        }
      } catch (err) {
        // no-op
      }
    });
  </script>
</body>
</html>
    ''';
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return Container(
        height: 280,
        decoration: BoxDecoration(
          border: Border.all(
            color: Theme.of(context).colorScheme.secondary.withValues(alpha: 0.5),
            width: 2,
          ),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.md - 2),
          child: HtmlElementView(viewType: viewType),
        ),
      );
    }
    
    return Container(
      height: 280,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        border: Border.all(color: Theme.of(context).colorScheme.outline),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Center(
        child: Padding(
          padding: AppSpacing.paddingLg,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.web_asset_off, size: 64, color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Iframe Not Supported',
                style: context.textStyles.titleLarge?.bold,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'This POC requires web platform to demonstrate iframe integration. Please run on web.',
                style: context.textStyles.bodyMedium?.withColor(Theme.of(context).colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
