import 'package:flutter/material.dart';

abstract final class PlayerArt {
  static Color dialAccent(
    Color source, {
    Brightness brightness = Brightness.dark,
  }) {
    final tone = HSLColor.fromColor(source);
    return tone
        .withLightness(brightness == Brightness.dark ? .76 : .29)
        .withSaturation(
          tone.saturation < .06 ? .03 : (tone.saturation * 1.5).clamp(.38, .82),
        )
        .toColor();
  }

  static const dialShade = Color(0xff090b10);
  static const previewPlaceholder = Color(0xFF333333);
  static const vinylDisc = Color(0xFF171717);
  static const vinylRim = Color(0xFF444444);
  static const vinylLabel = Color(0xFFB9A16A);
  static const vinylLabelRim = Color(0xFF292929);
  static const vinylShadow = Color(0x61000000);
  static const dialPeriod = Duration(seconds: 48);
  static const dialText = TextStyle(
    fontFamily: 'serif',
    fontSize: 25,
    height: 1.24,
    fontWeight: FontWeight.w600,
  );
  static const dialSecondary = TextStyle(
    fontFamily: 'serif',
    fontSize: 18,
    height: 1.38,
  );
  static const dayCyan = Color(0xff00697d);
  static const dayCopper = Color(0xffa53d19);
  static LinearGradient dialWashFor(Brightness brightness) =>
      brightness == Brightness.dark ? _dialWash : _dayWash;
  static const _dayWash = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xb0fafafa), Color(0xd9fafafa), Color(0xfffafafa)],
  );
  static const _dialWash = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xb0090b10), Color(0xd9090b10), dialShade],
  );
  static const objectShadow = BoxShadow(
    color: shadow,
    blurRadius: 16,
    spreadRadius: -6,
    offset: Offset(0, 8),
  );
  static const spectrumWidth = 168.0;
  static const spectrumHeight = 26.0;
  static const cassetteLight = Color(0xffd9d0bc);
  static const cassetteDark = Color(0xff77766f);
  static const ink = Color(0xff14151a);
  static const rim = Color(0xff41434a);
  static const silver = Color(0xffdadada);
  static const paper = Color(0xfff4efe2);
  static const copper = Color(0xffea7445);
  static const reflection = Color(0xff71717a);
  static const cyan = Color(0xff70ddff);
  static const shadow = Color(0x55000000);
  static const glint = Color(0x66ffffff);
  static const period = Duration(seconds: 8);
  static const maxStage = 440.0;
  static const previewWidth = 360.0;
  static const previewHeight = 740.0;
  static const gridWidth = 156.0;
  static const thinTrack = 2.0;
  static const editorial = TextStyle(
    fontFamily: 'serif',
    fontWeight: FontWeight.w700,
    fontSize: 40,
    height: 1.18,
  );
}
