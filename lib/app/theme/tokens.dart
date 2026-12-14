import 'package:flutter/material.dart';

abstract final class AppSpacing {
  static const double md = 16;
  static const double lg = 24;
  static const EdgeInsets page = EdgeInsets.all(20);
  static const EdgeInsets vSm = EdgeInsets.symmetric(vertical: 12);
}
abstract final class AppRadii {
  static const BorderRadius rCard = BorderRadius.all(Radius.circular(16));
}
abstract final class AppTypography {
  static const TextStyle caption = TextStyle(fontSize: 12, letterSpacing: 1.2);
}
abstract final class AppMotion {
  static const Duration slow = Duration(milliseconds: 420);
  static const Curve curve = Curves.easeOutCubic;
}

extension PlayerTextStyleColor on TextStyle {
  TextStyle on(Color color) => copyWith(color: color);
}
