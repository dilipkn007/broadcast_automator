import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/flutter_flow/flutter_flow_widgets.dart';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'slider_model.dart';
export 'slider_model.dart';

class SliderWidget extends StatefulWidget {
  const SliderWidget({
    super.key,
    String? label,
    bool? labelPresent,
    String? description,
    bool? descriptionPresent,
    String? valueLabel,
    bool? valueLabelPresent,
    double? step,
    int? divisions,
    double? valuePercentage,
    Color? color,
    String? variant,
    bool? disabled,
    bool? showTicks,
    double? min,
    double? max,
    this.onChanged,
  })  : this.label = label ?? 'Message Delay',
        this.labelPresent = labelPresent ?? true,
        this.description = description ?? 'Average time between sends',
        this.descriptionPresent = descriptionPresent ?? true,
        this.valueLabel = valueLabel ?? '',
        this.valueLabelPresent = valueLabelPresent ?? false,
        this.step = step ?? 0.0,
        this.divisions = divisions ?? 0,
        this.valuePercentage = valuePercentage ?? 50.0,
        this.color = color ?? const Color(0x00000000),
        this.variant = variant ?? 'Material',
        this.disabled = disabled ?? false,
        this.showTicks = showTicks ?? true,
        this.min = min ?? 0.0,
        this.max = max ?? 100.0;

  final String label;
  final bool labelPresent;
  final String description;
  final bool descriptionPresent;
  final String valueLabel;
  final bool valueLabelPresent;
  final double step;
  final int divisions;
  final double valuePercentage;
  final Color color;
  final String variant;
  final bool disabled;
  final bool showTicks;
  final double min;
  final double max;
  final Function(double)? onChanged;

  @override
  State<SliderWidget> createState() => _SliderWidgetState();
}

class _SliderWidgetState extends State<SliderWidget> {
  late SliderModel _model;

  @override
  void setState(VoidCallback callback) {
    super.setState(callback);
    _model.onUpdate();
  }

  @override
  void initState() {
    super.initState();
    _model = createModel(context, () => SliderModel());

    WidgetsBinding.instance.addPostFrameCallback((_) => safeSetState(() {}));
  }

  @override
  void didUpdateWidget(SliderWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.valuePercentage != oldWidget.valuePercentage) {
      _model.sliderValue = widget.valuePercentage;
    }
  }

  @override
  void dispose() {
    _model.maybeDispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: valueOrDefault<double>(
        valueOrDefault<bool>(
          widget!.disabled,
          false,
        )
            ? 0.55
            : 1.0,
        1.0,
      ),
      child: Container(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (valueOrDefault<bool>(
                  widget!.labelPresent,
                  true,
                ))
                  Expanded(
                    flex: 1,
                    child: Text(
                      valueOrDefault<String>(
                        widget!.label,
                        'Message Delay',
                      ),
                      maxLines: 1,
                      style: FlutterFlowTheme.of(context).labelLarge.override(
                            font: GoogleFonts.inter(
                              fontWeight: FlutterFlowTheme.of(context)
                                  .labelLarge
                                  .fontWeight,
                              fontStyle: FlutterFlowTheme.of(context)
                                  .labelLarge
                                  .fontStyle,
                            ),
                            color: FlutterFlowTheme.of(context).primaryText,
                            letterSpacing: 0.0,
                            fontWeight: FlutterFlowTheme.of(context)
                                .labelLarge
                                .fontWeight,
                            fontStyle: FlutterFlowTheme.of(context)
                                .labelLarge
                                .fontStyle,
                            lineHeight: 1.3,
                          ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (valueOrDefault<bool>(
                  widget!.valueLabelPresent,
                  false,
                ))
                  Text(
                    widget!.valueLabel,
                    maxLines: 1,
                    style: FlutterFlowTheme.of(context).labelMedium.override(
                          font: GoogleFonts.inter(
                            fontWeight: FlutterFlowTheme.of(context)
                                .labelMedium
                                .fontWeight,
                            fontStyle: FlutterFlowTheme.of(context)
                                .labelMedium
                                .fontStyle,
                          ),
                          color: FlutterFlowTheme.of(context).secondaryText,
                          letterSpacing: 0.0,
                          fontWeight: FlutterFlowTheme.of(context)
                              .labelMedium
                              .fontWeight,
                          fontStyle: FlutterFlowTheme.of(context)
                              .labelMedium
                              .fontStyle,
                          lineHeight: 1.3,
                        ),
                    overflow: TextOverflow.ellipsis,
                  ),
              ].divide(SizedBox(width: 16.0)),
            ),
            Container(
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                    valueOrDefault<double>(
                      valueOrDefault<String>(
                                widget!.variant,
                                'Material',
                              ) ==
                              'iOS'
                          ? 0.0
                          : 0.0,
                      0.0,
                    ),
                    valueOrDefault<double>(
                      valueOrDefault<String>(
                                widget!.variant,
                                'Material',
                              ) ==
                              'iOS'
                          ? 0.0
                          : 8.0,
                      8.0,
                    ),
                    valueOrDefault<double>(
                      valueOrDefault<String>(
                                widget!.variant,
                                'Material',
                              ) ==
                              'iOS'
                          ? 0.0
                          : 0.0,
                      0.0,
                    ),
                    valueOrDefault<double>(
                      valueOrDefault<String>(
                                widget!.variant,
                                'Material',
                              ) ==
                              'iOS'
                          ? 0.0
                          : 8.0,
                      8.0,
                    )),
                child: Container(
                  child: Slider(
                    activeColor: valueOrDefault<Color>(
                      widget!.color,
                      FlutterFlowTheme.of(context).primary,
                    ),
                    inactiveColor: FlutterFlowTheme.of(context).alternate,
                    min: widget!.min,
                    max: widget!.max,
                    divisions: widget!.divisions > 0 ? widget!.divisions : null,
                    value: (_model.sliderValue ??= valueOrDefault<double>(
                      widget!.valuePercentage,
                      widget!.min,
                    )).clamp(widget!.min, widget!.max),
                    onChanged: (newValue) {
                      newValue = double.parse(newValue.toStringAsFixed(2));
                      safeSetState(() => _model.sliderValue = newValue);
                      if (widget.onChanged != null) {
                        widget.onChanged!(newValue);
                      }
                    },
                  ),
                ),
              ),
            ),
            if (valueOrDefault<bool>(
              widget!.descriptionPresent,
              true,
            ))
              Text(
                valueOrDefault<String>(
                  widget!.description,
                  'Average time between sends',
                ),
                maxLines: 2,
                style: FlutterFlowTheme.of(context).bodySmall.override(
                      font: GoogleFonts.inter(
                        fontWeight:
                            FlutterFlowTheme.of(context).bodySmall.fontWeight,
                        fontStyle:
                            FlutterFlowTheme.of(context).bodySmall.fontStyle,
                      ),
                      color: FlutterFlowTheme.of(context).secondaryText,
                      letterSpacing: 0.0,
                      fontWeight:
                          FlutterFlowTheme.of(context).bodySmall.fontWeight,
                      fontStyle:
                          FlutterFlowTheme.of(context).bodySmall.fontStyle,
                      lineHeight: 1.4,
                    ),
                overflow: TextOverflow.ellipsis,
              ),
          ].divide(SizedBox(height: 4.0)),
        ),
      ),
    );
  }
}
