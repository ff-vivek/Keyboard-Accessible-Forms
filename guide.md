# Flutter Web + Iframe: Keyboard-Accessible Forms (Tab/Shift+Tab)

Build hybrid pages where Flutter text fields and an embedded iframe behave like one contiguous, accessible form. This guide explains how to design focus order, wire Tab/Shift+Tab across the host and the iframe, and validate with screen readers.


## Guardrails to ensure correctness
- Platform scope
  - Target Flutter Web in modern browsers (Chrome, Firefox, Edge, Safari). Mobile browsers behave differently for focus; test but don’t rely on mobile parity.
  - Use the web-safe packages: `package:web/web.dart` for DOM access and `package:ui_web/ui_web.dart` for `platformViewRegistry`. Avoid `dart:html` imports.
- Same-origin policy
  - Prefer same-origin iframe content to allow `postMessage` and focusing reliably. If cross-origin is required, set the correct `targetOrigin` and enable features via the `allow` attribute.
- One logical focus cluster per iframe
  - Treat all inputs inside the iframe as a single logical focus node in Flutter’s traversal. Entering the cluster focuses its first or last input depending on direction.
- Bidirectional traversal
  - Forward (Tab): Flutter field 3 → iframe cluster (focus first input) → Flutter field 7.
  - Reverse (Shift+Tab): Flutter field 7 → iframe cluster (focus last input) → Flutter field 3.
- Exit boundaries inside iframe
  - First iframe input on Shift+Tab should request exit to the previous Flutter field.
  - Last iframe input on Tab should request exit to the next Flutter field.
- Robust messaging
  - Use `window.postMessage` with a minimal, versioned schema and strict `targetOrigin`.
  - Ignore unknown message types; never throw in message handlers.
- Accessibility semantics
  - Label every input with `<label for>` in the iframe, and `TextFormField` with `labelText` in Flutter.
  - Provide visible focus rings. Don’t remove outlines; if you restyle, ensure ≥3:1 contrast.
- Testing checklist
  - Tab and Shift+Tab from start to end and back without mouse.
  - Screen reader pass (NVDA/JAWS/VoiceOver): labels are announced and focus order is logical.
  - High-contrast mode and zoom 200%+ still preserve focus visibility.
- Dreamflow specifics
  - Use the Preview panel and Inspect Mode to confirm focus borders.
  - If you later connect Firebase/Supabase, use Dreamflow’s side panels (no CLI needed).


## Plan for the documentation
1) Why this matters: seamless keyboard navigation across host/iframe.
2) Architecture overview: one focus cluster for iframe, ordered traversal in Flutter.
3) Messaging protocol: enter-first, enter-last, exit-prev, exit-next.
4) Iframe implementation: HTML+JS for focus traps and message handling.
5) Flutter implementation: FocusTraversalGroup, Focusable iframe slot, message bridge.
6) Testing and troubleshooting, with common pitfalls.


## Plan for the example in this guide
- Build a 9-field form where fields 1–3 and 7–9 are Flutter `TextFormField`s. Fields 4–6 live inside an iframe.
- Ordered traversal: 1 → 2 → 3 → [iframe cluster: 4–6] → 7 → 8 → 9 and fully reversible.
- Implement a reusable `IframeFormCluster` widget that:
  - Registers an iframe view factory.
  - Exposes `focusFirst()` and `focusLast()` methods to control inner focus.
  - Bridges messages between the iframe and Flutter to exit at the boundaries.


---

# Step-by-step guide

## 1) Messaging protocol
Use a tiny schema; set a shared `messageType` prefix to avoid collisions.

```js
// Types sent FROM Flutter TO iframe
{ type: 'a11y.enter-first' }     // Focus first input in iframe cluster
{ type: 'a11y.enter-last' }      // Focus last input in iframe cluster

// Types sent FROM iframe TO Flutter
{ type: 'a11y.exit-prev' }       // Shift+Tab from first iframe input → focus previous Flutter field
{ type: 'a11y.exit-next' }       // Tab from last iframe input → focus next Flutter field
```

Always specify `targetOrigin` (don’t use `*` in production) and validate `event.origin` in receivers.


## 2) Iframe app (HTML + JS)
Example inline HTML you can host same-origin or embed via a data URL.

```html
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Iframe Fields</title>
  <style>
    :root { color-scheme: light dark; }
    body { font: 16px/1.5 system-ui, -apple-system, Segoe UI, Roboto, sans-serif; margin: 16px; }
    label { display:block; margin: 12px 0 4px; }
    input { padding: 10px 12px; border-radius: 10px; border: 1px solid #bbb; width: 100%; }
    input:focus { outline: 3px solid #006adc; outline-offset: 2px; }
  </style>
  </head>
  <body>
  <form>
    <label for="f4">Field 4 (iframe)</label>
    <input id="f4" type="text" autocomplete="off" />

    <label for="f5">Field 5 (iframe)</label>
    <input id="f5" type="text" autocomplete="off" />

    <label for="f6">Field 6 (iframe)</label>
    <input id="f6" type="text" autocomplete="off" />
  </form>

  <script>
    (function () {
      const ORIGIN = window.location.origin; // Replace with parent origin if different
      const q = sel => document.querySelector(sel);
      const f4 = q('#f4');
      const f5 = q('#f5');
      const f6 = q('#f6');
      const inputs = [f4, f5, f6];

      function focusFirst() { inputs[0]?.focus(); }
      function focusLast() { inputs[inputs.length - 1]?.focus(); }

      // Tell Flutter to exit when we tab beyond boundaries
      inputs[0].addEventListener('keydown', (e) => {
        if (e.key === 'Tab' && e.shiftKey) {
          e.preventDefault();
          window.parent.postMessage({ type: 'a11y.exit-prev' }, ORIGIN);
        }
      });

      inputs[inputs.length - 1].addEventListener('keydown', (e) => {
        if (e.key === 'Tab' && !e.shiftKey) {
          e.preventDefault();
          window.parent.postMessage({ type: 'a11y.exit-next' }, ORIGIN);
        }
      });

      // Receive enter commands from Flutter
      window.addEventListener('message', (event) => {
        try {
          if (event.origin !== ORIGIN) return; // strict origin check
          const data = event.data || {};
          switch (data.type) {
            case 'a11y.enter-first': focusFirst(); break;
            case 'a11y.enter-last': focusLast(); break;
          }
        } catch (_) { /* ignore */ }
      });
    })();
  </script>
  </body>
  </html>
```


## 3) Flutter host implementation
Key ideas:
- Use `FocusTraversalGroup` with `OrderedTraversalPolicy` and `NumericFocusOrder`.
- Represent the entire iframe as one focusable slot (the “cluster”).
- On entering the slot, send `a11y.enter-first` by default.
- From the next Flutter field (7), intercept Shift+Tab to enter the slot and send `a11y.enter-last`.
- Listen for `a11y.exit-prev`/`a11y.exit-next` from the iframe to move focus to fields 3 or 7.

Add the bridge widget (web-only types) and the form page.

```dart
// lib/widgets/iframe_form_cluster.dart
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:ui_web/ui_web.dart' as ui_web; // platformViewRegistry
import 'package:web/web.dart' as web;          // DOM types (IFrameElement, Window)

/// A focusable slot that embeds an iframe and exposes focus-first/last helpers.
class IframeFormCluster extends StatefulWidget {
  const IframeFormCluster({super.key, required this.src, this.height = 220});
  final String src; // can be url or data: URL
  final double height;

  @override
  State<IframeFormCluster> createState() => _IframeFormClusterState();
}

class _IframeFormClusterState extends State<IframeFormCluster> {
  late final String _viewType = 'iframe-form-cluster-
${'{'}widget.key ?? UniqueKey(){'}'}';
  final FocusNode _focusNode = FocusNode(debugLabel: 'iframeCluster');
  web.HTMLIFrameElement? _iframe; // alias in web package

  @override
  void initState() {
    super.initState();

    // Register the view factory once.
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      final frame = web.document.createElement('iframe') as web.HTMLIFrameElement;
      frame.style.border = '0';
      frame.style.width = '100%';
      frame.style.height = '100%';
      frame.src = widget.src;
      frame.setAttribute('title', 'Embedded form fields');
      frame.setAttribute('allow', 'clipboard-write;');
      _iframe = frame;
      return frame;
    });

    // Listen for exit requests from the iframe
    web.window.addEventListener('message', (web.Event e) {
      try {
        final msg = (e as web.MessageEvent).data;
        final origin = (e as web.MessageEvent).origin;
        if (origin != web.window.location.origin) return;
        final type = (msg is Map) ? msg['type'] as String? : null;
        if (type == 'a11y.exit-prev') {
          // handled in page by provided callbacks
          _onExitPrev?.call();
        } else if (type == 'a11y.exit-next') {
          _onExitNext?.call();
        }
      } catch (err) {
        debugPrint('Iframe message handling error: $err');
      }
    });
  }

  void Function()? _onExitPrev; // set by parent
  void Function()? _onExitNext; // set by parent

  void focusFirst() => _postToIframe({'type': 'a11y.enter-first'});
  void focusLast() => _postToIframe({'type': 'a11y.enter-last'});

  void _postToIframe(Object message) {
    try {
      _iframe?.contentWindow?.postMessage(message, web.window.location.origin);
    } catch (e) {
      debugPrint('Failed to post to iframe: $e');
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      canRequestFocus: true,
      child: Shortcuts(
        shortcuts: const <LogicalKeySet, Intent>{
          // Allow Enter to be forwarded later if needed
        },
        child: Actions(
          actions: const <Type, Action<Intent>>{},
          child: FocusableActionDetector(
            onShowFocusHighlight: (_) {},
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Theme.of(context).colorScheme.outline, width: 1),
              ),
              constraints: BoxConstraints.tightFor(height: widget.height),
              child: HtmlElementView(viewType: _viewType),
            ),
          ),
        ),
      ),
    );
  }
}
```

Now, compose the form and wire traversal and messaging.

```dart
// lib/pages/accessible_form_page.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;
import 'package:package_name/widgets/iframe_form_cluster.dart';

class AccessibleFormPage extends StatefulWidget {
  const AccessibleFormPage({super.key});

  @override
  State<AccessibleFormPage> createState() => _AccessibleFormPageState();
}

class _AccessibleFormPageState extends State<AccessibleFormPage> {
  final f1 = FocusNode();
  final f2 = FocusNode();
  final f3 = FocusNode();
  final f7 = FocusNode();
  final f8 = FocusNode();
  final f9 = FocusNode();
  final iframeKey = GlobalKey<IframeFormClusterState>(); // adjust if needed

  @override
  void dispose() {
    f1.dispose(); f2.dispose(); f3.dispose(); f7.dispose(); f8.dispose(); f9.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cluster = IframeFormCluster(
      key: iframeKey,
      src: '/iframe_fields.html', // or data: URL
      height: 240,
    );

    // Connect exit callbacks to jump out of iframe cluster
    iframeKey.currentState?._onExitPrev = () { f3.requestFocus(); };
    iframeKey.currentState?._onExitNext = () { f7.requestFocus(); };

    return Scaffold(
      appBar: AppBar(title: const Text('Accessible Hybrid Form')),
      body: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _field(context, 'Field 1', order: 1, node: f1),
            _field(context, 'Field 2', order: 2, node: f2),
            _field(context, 'Field 3', order: 3, node: f3,
              onFieldSubmitted: (_) => iframeKey.currentState?.focusFirst(),
            ),
            // Iframe cluster (fields 4–6)
            FocusTraversalOrder(
              order: const NumericFocusOrder(4),
              child: _IframeSlot(
                clusterKey: iframeKey,
                onEnterForward: () => iframeKey.currentState?.focusFirst(),
                onEnterBackward: () => iframeKey.currentState?.focusLast(),
              ),
            ),
            _field(context, 'Field 7', order: 7, node: f7,
              // Intercept Shift+Tab to enter iframe last
              shortcuts: {
                LogicalKeySet(LogicalKeyboardKey.shift, LogicalKeyboardKey.tab): const ActivateIntent(),
              },
              onActivate: () {
                iframeKey.currentState?.focusLast();
                FocusScope.of(context).requestFocus(Focus.of(context));
              },
            ),
            _field(context, 'Field 8', order: 8, node: f8),
            _field(context, 'Field 9', order: 9, node: f9),
          ],
        ),
      ),
    );
  }

  Widget _field(BuildContext context, String label, {required int order, required FocusNode node, Map<LogicalKeySet, Intent>? shortcuts, void Function()? onActivate, void Function(String)? onFieldSubmitted}) {
    Widget child = TextFormField(
      focusNode: node,
      decoration: InputDecoration(labelText: label),
      textInputAction: TextInputAction.next,
      onFieldSubmitted: onFieldSubmitted,
    );

    if (shortcuts != null && onActivate != null) {
      child = Shortcuts(
        shortcuts: shortcuts,
        child: Actions(
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (intent) {
              onActivate();
              return null;
            }),
          },
          child: child,
        ),
      );
    }

    return FocusTraversalOrder(order: NumericFocusOrder(order.toDouble()), child: Padding(padding: const EdgeInsets.only(bottom: 16), child: child));
  }
}

/// Focusable wrapper that decides which direction we’re entering from.
class _IframeSlot extends StatefulWidget {
  const _IframeSlot({required this.clusterKey, required this.onEnterForward, required this.onEnterBackward});
  final GlobalKey clusterKey;
  final VoidCallback onEnterForward;
  final VoidCallback onEnterBackward;

  @override
  State<_IframeSlot> createState() => _IframeSlotState();
}

class _IframeSlotState extends State<_IframeSlot> {
  final FocusNode slotNode = FocusNode(debugLabel: 'iframeSlot');

  @override
  void dispose() { slotNode.dispose(); super.dispose(); }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isTab = event.logicalKey == LogicalKeyboardKey.tab;
    if (!isTab) return KeyEventResult.ignored;
    if (event.isShiftPressed) {
      widget.onEnterBackward();
    } else {
      widget.onEnterForward();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: slotNode,
      onKeyEvent: _onKey,
      child: Builder(
        builder: (context) {
          // When slot gains focus without a key event (e.g., mouse or programmatic), default to forward.
          if (Focus.maybeOf(context)?.hasFocus == true) {
            WidgetsBinding.instance.addPostFrameCallback((_) => widget.onEnterForward());
          }
          return SizedBox(height: 240, child: RepaintBoundary(child: HtmlElementView(viewType: (widget.clusterKey.currentState as dynamic)._viewType)));
        },
      ),
    );
  }
}
```

Notes
- The `_IframeSlot` consumes Tab/Shift+Tab to decide which direction we’re entering from, then instructs the iframe to focus first/last accordingly.
- The iframe app itself asks the host to exit when the user tabs beyond its boundary, keeping traversal contiguous.
- Use strict origins: replace `ORIGIN` with your parent origin in the iframe HTML and `web.window.location.origin` in Flutter.


## 4) Testing and troubleshooting
- Confirm tab order visually: the focus outline should step through 1 → 2 → 3 → iframe’s field 4 → 5 → 6 → 7 → 8 → 9.
- Reverse traversal: from field 8/7 with Shift+Tab, ensure focus enters the iframe at field 6.
- Screen readers: verify labels are announced properly in both host and iframe.
- Common pitfalls
  - Iframe not focusable: ensure the slot (`Focus`) is in the traversal order and `canRequestFocus: true`.
  - Cross‑origin blocked: align origins or configure `targetOrigin` properly.
  - Messages dropped: check console for origin mismatch and schema typos.
  - Visual focus lost: don’t remove outlines; if customized, provide a visible 3px outline with sufficient contrast.


## 5) Dreamflow tips
- Use the Preview panel’s Inspect Mode to watch focus rings when tabbing.
- If you add assets (like `iframe_fields.html`), upload them in the Assets panel and reference by filename.
- No backend is required for this POC. If you later need Firebase or Supabase, open the respective Dreamflow side panel and complete setup there.


— End of guide —