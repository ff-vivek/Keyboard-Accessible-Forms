 # Building Accessible Keyboard Navigation Across Flutter and an iframe (Web)

 This guide shows how to build a single page that mixes native Flutter form fields with an embedded HTML form inside an iframe while preserving first‑class keyboard accessibility. The goal is seamless Tab/Shift+Tab traversal across both environments, with clear screen reader semantics and robust, secure cross‑window communication.


 ## Guardrails and Invariants (Read First)

 Use these rules as your correctness checklist:

 - Scope and platform
   - Target: Flutter Web in modern browsers (Chrome, Firefox, Safari, Edge). The patterns here are web‑only due to the iframe; gate web imports with `kIsWeb` or conditional imports if you share code with mobile/desktop.
   - Same‑origin is not required, but messaging must use `postMessage` with origin checks.

 - Keyboard traversal invariants
   - Explicit ordering only: use `FocusTraversalGroup` with `OrderedTraversalPolicy` and `NumericFocusOrder` for Flutter fields; do not rely on implicit tree order.
   - Iframe as one tab stop at the host level: entering the iframe focuses its first or last input depending on direction.
   - No keyboard traps: when the user tabs beyond the last iframe input, focus returns to the next Flutter field; Shift+Tab on the first iframe input returns to the previous Flutter field.
   - Reverse traversal symmetry: Shift+Tab order must be the exact reverse of Tab order.

 - Messaging contract between Flutter host and iframe
   - Use a typed, versionable schema. Example payload: `{ channel: 'flutter-iframe-bridge', type: 'focus-first'|'focus-last'|'request-exit'|'ready', direction?: 'forward'|'backward' }`.
   - Validate origin: allowlist expected origins; ignore unknown `channel` or `type`.
   - Handshake: iframe posts `ready` after it mounts; host queues focus commands until ready.

 - Accessibility semantics
   - Flutter fields must use proper labels (`InputDecoration(labelText: ...)`) and optional `Semantics` to describe intent.
   - Give the iframe container a meaningful `Semantics` label (e.g., “Remote form fields 4 to 6”).
   - In the iframe document, use `<label for=...>`, `aria-describedby` where appropriate, and ensure visible focus outlines; never remove `outline` on focusable elements.

 - Cross‑browser and resilience
   - Tested behaviors: Chrome, Firefox, Safari latest. Keep logic compatible with all (no browser‑specific keycodes; use standard `Tab` detection).
   - Fail safely: if the iframe is not loaded, keep traversal working (container is focusable, but explains that content isn’t ready). Log errors with `debugPrint`.

 - Security
   - Restrict `postMessage` destinations and verify `event.origin` against an allowlist.
   - Do not attempt DOM access across origins; focus inside the iframe must be set by code running in the iframe.

 - Testability
   - Provide a manual test script and an automated smoke test path (e.g., Playwright/Cypress for web) to validate Tab/Shift+Tab paths and screen reader announcements.


 ## Architecture Overview

 - Flutter host
   - Form with 9 fields; fields 1–3 and 7–9 are Flutter `TextFormField`s with numeric focus orders.
   - The iframe is represented by a focusable bridge widget (one tab stop). Upon entry, the host decides whether to ask the iframe to focus its first or last input based on the last Tab direction.
   - The host listens for `request-exit` messages from the iframe to continue traversal.

 - Iframe document
   - Contains three inputs (the “fields 4–6”).
   - On `focus-first` / `focus-last`, focuses the appropriate input.
   - Intercepts Tab/Shift+Tab on the terminal inputs to post `request-exit` to the parent instead of trapping focus.
   - Posts `ready` once loaded.


 ## Message Schema (recommended)

 ```json
 {
   "channel": "flutter-iframe-bridge",
   "type": "ready" | "focus-first" | "focus-last" | "request-exit",
   "direction": "forward" | "backward" | null
 }
 ```

 - `channel`: static string to filter messages intended for this integration.
 - `type`: command or event.
 - `direction`: only present for `request-exit`.


 ## Flutter Host: Focus Order and Bridge

 Below is a compact, web‑only example that demonstrates the host side.

 > Note: This sample uses `dart:ui_web` to register the iframe view and `dart:html` to send/receive window messages. Guard these imports with `kIsWeb` in production code.

 ```dart
 import 'dart:convert';
 import 'dart:ui_web' as ui; // For platform view registry on web
 import 'dart:html' as html; // Web-only messaging

 import 'package:flutter/foundation.dart';
 import 'package:flutter/material.dart';

 class IframeBridge extends StatefulWidget {
   final Uri src;
   final String semanticsLabel;
   const IframeBridge({super.key, required this.src, this.semanticsLabel = 'Embedded form (fields 4 to 6)'});

   @override
   State<IframeBridge> createState() => _IframeBridgeState();
 }

 class _IframeBridgeState extends State<IframeBridge> {
   late final html.IFrameElement _iframe;
   bool _isReady = false;

   @override
   void initState() {
     super.initState();
     if (!kIsWeb) return;

     _iframe = html.IFrameElement()
       ..src = widget.src.toString()
       ..style.border = '0'
       ..tabIndex = -1; // iframe itself isn't focusable; container is

     // Register the view factory only once per type.
     // Use a unique viewType per instance if you need multiple iframes simultaneously.
     final viewType = 'iframe-bridge-${widget.src.toString()}';
     // ignore: undefined_prefixed_name
     ui.platformViewRegistry.registerViewFactory(viewType, (int viewId) => _iframe);

     // Listen for messages from the iframe
     html.window.onMessage.listen((event) {
       try {
         if (event.data == null) return;
         final data = event.data is String ? jsonDecode(event.data) : event.data;
         if (data is! Map) return;
         if (data['channel'] != 'flutter-iframe-bridge') return;

         final type = data['type'] as String?;
         if (type == 'ready') {
           setState(() => _isReady = true);
           return;
         }
         if (type == 'request-exit') {
           final dir = (data['direction'] as String?) ?? 'forward';
           if (dir == 'forward') {
             FocusScope.of(context).nextFocus();
           } else {
             FocusScope.of(context).previousFocus();
           }
         }
       } catch (e) {
         debugPrint('IframeBridge message error: $e');
       }
     });
   }

   void _focusFirst() {
     if (!_isReady) return; // Optionally queue until ready
     final msg = jsonEncode({
       'channel': 'flutter-iframe-bridge',
       'type': 'focus-first',
     });
     _iframe.contentWindow?.postMessage(msg, '*');
   }

   void _focusLast() {
     if (!_isReady) return;
     final msg = jsonEncode({
       'channel': 'flutter-iframe-bridge',
       'type': 'focus-last',
     });
     _iframe.contentWindow?.postMessage(msg, '*');
   }

   // Track last Tab direction at the page level; kept simple here for clarity
   String _lastTabDirection = 'forward';

   KeyEventResult _onKey(FocusNode node, KeyEvent event) {
     if (event is! KeyDownEvent) return KeyEventResult.ignored;
     if (event.logicalKey == LogicalKeyboardKey.tab) {
       _lastTabDirection = HardwareKeyboard.instance.isShiftPressed ? 'backward' : 'forward';
     }
     return KeyEventResult.ignored;
   }

   @override
   Widget build(BuildContext context) {
     if (!kIsWeb) {
       return Semantics(
         label: widget.semanticsLabel,
         child: const Text('Embedded form is available on web only'),
       );
     }

     final viewType = 'iframe-bridge-${widget.src.toString()}';

     return Semantics(
       label: widget.semanticsLabel,
       child: Focus(
         onKeyEvent: _onKey,
         onFocusChange: (hasFocus) {
           if (hasFocus) {
             _lastTabDirection == 'backward' ? _focusLast() : _focusFirst();
           }
         },
         child: SizedBox(
           height: 220,
           child: HtmlElementView(viewType: viewType),
         ),
       ),
     );
   }
 }
 ```

 Wire the Flutter fields 1–3, the iframe container (order 4), and fields 7–9 using ordered traversal:

 ```dart
 class HybridFormPage extends StatelessWidget {
   const HybridFormPage({super.key});

   @override
   Widget build(BuildContext context) {
     return Scaffold(
       appBar: AppBar(title: const Text('Accessible Hybrid Form')),
       body: Center(
         child: ConstrainedBox(
           constraints: const BoxConstraints(maxWidth: 720),
           child: FocusTraversalGroup(
             policy: OrderedTraversalPolicy(),
             child: ListView(
               padding: const EdgeInsets.all(16),
               children: [
                 FocusTraversalOrder(
                   order: const NumericFocusOrder(1),
                   child: TextFormField(decoration: const InputDecoration(labelText: 'Field 1')),
                 ),
                 FocusTraversalOrder(
                   order: const NumericFocusOrder(2),
                   child: TextFormField(decoration: const InputDecoration(labelText: 'Field 2')),
                 ),
                 FocusTraversalOrder(
                   order: const NumericFocusOrder(3),
                   child: TextFormField(decoration: const InputDecoration(labelText: 'Field 3')),
                 ),
                 // Iframe container is a single tab stop at order 4
                 FocusTraversalOrder(
                   order: const NumericFocusOrder(4),
                   child: IframeBridge(src: Uri.parse('https://example.com/embedded-form.html')),
                 ),
                 FocusTraversalOrder(
                   order: const NumericFocusOrder(5),
                   child: TextFormField(decoration: const InputDecoration(labelText: 'Field 7')),
                 ),
                 FocusTraversalOrder(
                   order: const NumericFocusOrder(6),
                   child: TextFormField(decoration: const InputDecoration(labelText: 'Field 8')),
                 ),
                 FocusTraversalOrder(
                   order: const NumericFocusOrder(7),
                   child: TextFormField(decoration: const InputDecoration(labelText: 'Field 9')),
                 ),
               ],
             ),
           ),
         ),
       ),
     );
   }
 }
 ```


 ## Iframe Document (HTML/JS)

 A minimal iframe page that respects focus commands and requests exit at its bounds.

 ```html
 <!doctype html>
 <html lang="en">
   <head>
     <meta charset="utf-8" />
     <meta name="viewport" content="width=device-width, initial-scale=1" />
     <title>Embedded Form (fields 4–6)</title>
     <style>
       body { font-family: system-ui, sans-serif; margin: 16px; }
       label { display: block; margin-top: 12px; }
       input { display: block; padding: 10px; width: 100%; margin-top: 6px; }
       input:focus { outline: 2px solid #2563eb; outline-offset: 2px; }
     </style>
   </head>
   <body>
     <h1 id="form-title">Iframe Form</h1>

     <label for="f4">Field 4</label>
     <input id="f4" name="f4" type="text" />

     <label for="f5">Field 5</label>
     <input id="f5" name="f5" type="text" />

     <label for="f6">Field 6</label>
     <input id="f6" name="f6" type="text" />

     <script>
       const CH = 'flutter-iframe-bridge';
       const inputs = [document.getElementById('f4'), document.getElementById('f5'), document.getElementById('f6')];

       function post(msg) {
         // Replace '*' with your allowlisted origin (e.g., 'https://your-host.app') for production
         parent.postMessage(JSON.stringify(msg), '*');
       }

       function focusFirst() { inputs[0].focus(); }
       function focusLast() { inputs[inputs.length - 1].focus(); }

       // Notify host that we are ready
       window.addEventListener('DOMContentLoaded', () => {
         post({ channel: CH, type: 'ready' });
       });

       // React to host focus commands
       window.addEventListener('message', (event) => {
         try {
           const data = typeof event.data === 'string' ? JSON.parse(event.data) : event.data;
           if (!data || data.channel !== CH) return;
           if (data.type === 'focus-first') focusFirst();
           if (data.type === 'focus-last') focusLast();
         } catch (_) { /* ignore */ }
       });

       // Intercept Tab/Shift+Tab at boundaries to exit back to host
       function onKeyDown(e, index) {
         if (e.key !== 'Tab') return;
         const isShift = e.shiftKey;
         const atFirst = index === 0;
         const atLast = index === inputs.length - 1;
         if (!isShift && atLast) {
           e.preventDefault();
           post({ channel: CH, type: 'request-exit', direction: 'forward' });
         } else if (isShift && atFirst) {
           e.preventDefault();
           post({ channel: CH, type: 'request-exit', direction: 'backward' });
         }
       }

       inputs.forEach((el, idx) => el.addEventListener('keydown', (e) => onKeyDown(e, idx)));
     </script>
   </body>
 </html>
 ```


 ## Accessibility Considerations

 - Labels and descriptions
   - Flutter: use `InputDecoration(labelText: ...)` and add helper/error text for context.
   - Iframe: explicit `<label>` elements tied to inputs and optional `aria-describedby`.

 - Semantics
   - Wrap the iframe view in `Semantics(label: 'Embedded form (fields 4 to 6)')` so screen readers announce context when focus enters.

 - Focus visibility
   - Keep visible outlines. Do not remove `outline` in CSS; style it for good contrast.

 - Reading order
   - Keep DOM and visual order consistent with focus order to reduce confusion for screen readers.


 ## Testing Checklist (Manual)

 - Forward traversal
   - Tab: 1 → 2 → 3 → iframe enters at Field 4 → 5 → 6 → 7 → 8 → 9
 - Reverse traversal
   - Shift+Tab: 9 → 8 → 7 → iframe enters at Field 6 → 5 → 4 → 3 → 2 → 1
 - Inside iframe
   - Tab from Field 6 exits to Flutter Field 7; Shift+Tab on Field 4 exits to Flutter Field 3.
 - Screen readers
   - On entering the iframe, a descriptive label is announced once; inner inputs have their own labels.
 - Resilience
   - With iframe not loaded, container can be focused and announces placeholder text; traversal continues without trap.


 ## Troubleshooting

 - Focus enters iframe but doesn’t land on the expected input
   - Verify host direction detection (Tab vs Shift+Tab). Consider tracking last Tab direction with a `Focus` `onKeyEvent` at form scope.

 - Tab key is trapped inside the iframe
   - Ensure the terminal iframe inputs intercept Tab/Shift+Tab and send `request-exit` without falling through to the browser default.

 - Messages are ignored
   - Confirm the `channel` constant matches on both sides and that you aren’t blocking messages due to a strict `origin` check during development.

 - Safari quirks
   - Don’t rely on nonstandard keycodes. Use `e.key === 'Tab'` and `e.shiftKey` only.


 ## Security Notes

 - Replace `'*'` in `postMessage` with your host origin for production.
 - Validate `event.origin` on the host and iframe before trusting the message.
 - Never attempt to access iframe DOM from the host if cross‑origin; always ask the iframe to perform its own focus changes.


 ## Example Structure (Host vs. Iframe)

 - Flutter Web app (host)
   - A form page that declares 9 focus stops using `FocusTraversalOrder`.
   - `IframeBridge` exposes `focus-first` and `focus-last` commands and listens for `request-exit`.

 - Iframe page (embedded form)
   - Three inputs with semantic labels.
   - JS listener to focus first/last on demand and to forward exit requests to host.


 ---

 If you adopt these patterns, you’ll achieve predictable, reversible keyboard traversal, strong screen reader semantics, and robust cross‑origin safety for hybrid Flutter + iframe pages.