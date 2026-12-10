import 'package:flutter/material.dart';

/// 表单选项菜单与触发输入框等宽；长文案换行，高度受屏幕限制。
BoxConstraints appFieldMenuConstraints(BuildContext context, double width) =>
    BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: MediaQuery.sizeOf(context).height * .45,
    );
