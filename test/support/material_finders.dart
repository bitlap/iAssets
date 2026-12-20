import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// flutter_test's byTooltip still checks the legacy framework Tooltip.
/// See https://github.com/flutter/flutter/issues/191063.
Finder findTooltip(Pattern message, {bool skipOffstage = true}) =>
    find.byWidgetPredicate(
      (widget) {
        if (widget is! Tooltip) return false;
        final text = widget.message ?? widget.richMessage?.toPlainText();
        if (text == null) return false;
        return message is String
            ? message == text
            : message.allMatches(text).isNotEmpty;
      },
      description: 'tooltip matching "$message"',
      skipOffstage: skipOffstage,
    );
