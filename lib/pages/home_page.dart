import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:accessitest/theme.dart';
import 'package:accessitest/widgets/iframe_widget.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _formKey = GlobalKey<FormState>();
  
  late final List<FocusNode> _focusNodes;
  late final List<TextEditingController> _controllers;
  final FocusNode _iframeFocusNode = FocusNode(debugLabel: 'iframeFocusNode');
  final GlobalKey<IframeWidgetBridgeState> _iframeBridgeKey = GlobalKey<IframeWidgetBridgeState>();
  
  int _currentField = 0;
    // Track the last Flutter field index that held focus (0..5 for Flutter fields 1-3,7-9)
    int _lastFlutterIndex = 0;
  
  @override
  void initState() {
    super.initState();
    _focusNodes = List.generate(6, (_) => FocusNode());
    _controllers = List.generate(6, (_) => TextEditingController());
    
    for (int i = 0; i < 6; i++) {
      _focusNodes[i].addListener(() {
        if (_focusNodes[i].hasFocus) {
          // Update visible indicator mapping
          setState(() => _currentField = i);
          // Remember where we are to infer traversal direction when entering the iframe
          _lastFlutterIndex = i;
        }
      });
    }
  }
  
  @override
  void dispose() {
      _iframeFocusNode.dispose();
    for (var node in _focusNodes) {
      node.dispose();
    }
    for (var controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }
  
  void _handleIframeFocus(bool entering) {
    if (entering) {
        // Entering the iframe – mark as Iframe Field 4 (index 3 in _currentField space)
        setState(() => _currentField = 3);
    }
  }
  
  void _handleIframeExit(bool forward) {
    if (forward) {
      _focusNodes[3].requestFocus();
      setState(() => _currentField = 3);
    } else {
      _focusNodes[2].requestFocus();
      setState(() => _currentField = 2);
    }
  }
  
  void _handleSubmit() {
    if (_formKey.currentState?.validate() ?? false) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('✅ Form submitted successfully!'),
          backgroundColor: Theme.of(context).colorScheme.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
  
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: AppSpacing.paddingLg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: AppSpacing.xl),
                _buildHeader(),
                const SizedBox(height: AppSpacing.xl),
                _buildInfoCard(),
                const SizedBox(height: AppSpacing.xl),
                _buildForm(),
                const SizedBox(height: AppSpacing.xl),
              ],
            ),
          ),
        ),
      ),
    );
  }
  
  Widget _buildHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.accessibility_new, size: 48, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('AccessiTest', style: context.textStyles.headlineLarge?.bold),
                  Text('Keyboard Navigation POC', 
                    style: context.textStyles.bodyLarge?.withColor(Theme.of(context).colorScheme.secondary)),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
  
  Widget _buildInfoCard() {
    return Container(
      padding: AppSpacing.paddingLg,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.keyboard, color: Theme.of(context).colorScheme.primary, size: 24),
              const SizedBox(width: AppSpacing.sm),
              Text('How to Use', style: context.textStyles.titleLarge?.bold),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          _buildInstruction('1️⃣', 'Use Tab key to navigate forward through fields'),
          _buildInstruction('2️⃣', 'Use Shift+Tab to navigate backward'),
          _buildInstruction('3️⃣', 'Fields 4-6 are embedded in an iframe'),
          _buildInstruction('4️⃣', 'Navigation works seamlessly across boundaries'),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: AppSpacing.paddingSm,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Row(
              children: [
                Icon(Icons.location_on, size: 16, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: AppSpacing.sm),
                Text('Current Field: ${_getFieldName(_currentField)}', 
                  style: context.textStyles.bodyMedium?.semiBold),
              ],
            ),
          ),
        ],
      ),
    );
  }
  
  Widget _buildInstruction(String emoji, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(emoji, style: const TextStyle(fontSize: 16)),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(text, style: context.textStyles.bodyMedium)),
        ],
      ),
    );
  }
  
  String _getFieldName(int index) {
    if (index < 3) return 'Flutter Field ${index + 1}';
    if (index < 6) return 'Iframe Field ${index - 2}';
    return 'Flutter Field ${index - 3}';
  }
  
  Widget _buildForm() {
    return Form(
      key: _formKey,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Form Fields', style: context.textStyles.titleLarge?.bold),
            const SizedBox(height: AppSpacing.md),
            
            FocusTraversalOrder(order: const NumericFocusOrder(1), child: _buildFlutterTextField(0, 'Flutter Field 1', Icons.person)),
            FocusTraversalOrder(order: const NumericFocusOrder(2), child: _buildFlutterTextField(1, 'Flutter Field 2', Icons.email)),
            FocusTraversalOrder(order: const NumericFocusOrder(3), child: _buildFlutterTextField(2, 'Flutter Field 3', Icons.phone)),
            
            const SizedBox(height: AppSpacing.lg),
            _buildIframeSectionHeader(),
            const SizedBox(height: AppSpacing.md),
            
            // Make the iframe focusable in Flutter's traversal order after field 3
            FocusTraversalOrder(
              order: const NumericFocusOrder(4),
              child: Focus(
                focusNode: _iframeFocusNode,
                canRequestFocus: true,
                skipTraversal: false,
                descendantsAreFocusable: false,
                onFocusChange: (hasFocus) {
                  if (hasFocus) {
                    // When entering iframe container, decide direction based on where focus came from
                    // If coming backward from Flutter Field 7-9 (indices 3..5), focus LAST iframe field
                    // Otherwise (coming forward from Flutter Field 3 or earlier), focus FIRST iframe field
                    final bridge = _iframeBridgeKey.currentState;
                    if (bridge == null) {
                      debugPrint('Iframe bridge state is null on focus enter; will retry next frame');
                    }
                    if (_lastFlutterIndex >= 3) {
                      try {
                        bridge?.focusLastIframeField();
                      } catch (e) {
                        debugPrint('Error calling focusLastIframeField: $e');
                      }
                    } else {
                      try {
                        bridge?.focusFirstIframeField();
                      } catch (e) {
                        debugPrint('Error calling focusFirstIframeField: $e');
                      }
                    }
                  }
                },
                child: IframeWidgetBridge(
                  key: _iframeBridgeKey,
                  onFocusEnter: _handleIframeFocus,
                  onExit: _handleIframeExit,
                ),
              ),
            ),
            
            const SizedBox(height: AppSpacing.lg),
            
            FocusTraversalOrder(order: const NumericFocusOrder(5), child: _buildFlutterTextField(3, 'Flutter Field 7', Icons.business)),
            FocusTraversalOrder(order: const NumericFocusOrder(6), child: _buildFlutterTextField(4, 'Flutter Field 8', Icons.location_city)),
            FocusTraversalOrder(order: const NumericFocusOrder(7), child: _buildFlutterTextField(5, 'Flutter Field 9', Icons.pin_drop)),
            
            const SizedBox(height: AppSpacing.xl),
            
            _buildSubmitButton(),
          ],
        ),
      ),
    );
  }
  
  Widget _buildFlutterTextField(int index, String label, IconData icon) {
    final isActive = _currentField == (index < 3 ? index : index + 3);
    
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: isActive 
              ? Theme.of(context).colorScheme.primary 
              : Theme.of(context).colorScheme.outline,
            width: isActive ? 2 : 1,
          ),
        ),
        child: TextFormField(
          controller: _controllers[index],
          focusNode: _focusNodes[index],
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: Icon(icon, color: Theme.of(context).colorScheme.primary),
            border: InputBorder.none,
            contentPadding: AppSpacing.paddingMd,
          ),
          validator: (value) {
            if (value?.isEmpty ?? true) {
              return 'This field is required';
            }
            return null;
          },
          onFieldSubmitted: (_) {
            if (index == 2) {
              // Enter iframe and focus its first input when pressing Enter on field 3
              _iframeFocusNode.requestFocus();
              _iframeBridgeKey.currentState?.focusFirstIframeField();
            } else if (index < 5) {
              _focusNodes[index + 1].requestFocus();
            }
          },
        ),
      ),
    );
  }
  
  Widget _buildIframeSectionHeader() {
    return Container(
      padding: AppSpacing.paddingMd,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: Theme.of(context).colorScheme.secondary.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.web, color: Theme.of(context).colorScheme.secondary, size: 24),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Iframe Section', style: context.textStyles.titleMedium?.semiBold),
                Text('Fields 4-6 are embedded below', 
                  style: context.textStyles.bodySmall?.withColor(Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
  
  Widget _buildSubmitButton() {
    return ElevatedButton.icon(
      onPressed: _handleSubmit,
      icon: const Icon(Icons.send),
      label: const Text('Submit Form'),
      style: ElevatedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
      ),
    );
  }
}
