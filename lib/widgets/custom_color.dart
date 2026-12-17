import 'package:flutter/material.dart';

/// 主题与高潮共用的取色入口。只在确认后写入设置。
class CustomColorButton extends StatelessWidget {
  const CustomColorButton({
    super.key,
    required this.initial,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });

  final Color initial;
  final bool selected;
  final bool enabled;
  final ValueChanged<Color> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = selected ? initial : scheme.surface;
    return Tooltip(
      message: '自定义颜色',
      child: Semantics(
        button: true,
        selected: selected,
        child: InkResponse(
          onTap: !enabled ? null : () async {
            final color = await showDialog<Color>(
              context: context,
              builder: (_) => _ColorDialog(initial),
            );
            if (color != null && context.mounted) onSelected(color);
          },
          child: Opacity(
            opacity: enabled ? 1 : 0.38,
            child: Container(
              width: 44, height: 44,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: selected ? scheme.onSurface : Colors.transparent, width: 2),
              ),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: SweepGradient(colors: [
                    Colors.red, Colors.yellow, Colors.green, Colors.cyan,
                    Colors.blue, Colors.purple, Colors.red,
                  ]),
                ),
                child: CircleAvatar(
                  backgroundColor: fill,
                  child: Icon(Icons.colorize_rounded, size: 16,
                      color: fill.computeLuminance() > 0.4 ? Colors.black : Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorDialog extends StatefulWidget {
  const _ColorDialog(this.initial);
  final Color initial;

  @override
  State<_ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<_ColorDialog> {
  late HSVColor hsv = HSVColor.fromColor(widget.initial);
  late final hex = TextEditingController(text: code(widget.initial));
  bool valid = true;

  String code(Color color) => color.toARGB32().toRadixString(16).substring(2).toUpperCase();

  @override
  void dispose() {
    hex.dispose();
    super.dispose();
  }

  Widget slider(String label, double value, double max, HSVColor Function(double) update) => Row(
    children: [
      Text(label),
      Expanded(
        child: Slider(
          value: value,
          max: max,
          onChanged: (v) => setState(() {
            hsv = update(v);
            hex.text = code(hsv.toColor());
            valid = true;
          }),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('自定义颜色'),
    scrollable: true,
    content: SizedBox(
      width: 300,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: 52,
            decoration: BoxDecoration(color: hsv.toColor(), borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Theme.of(context).dividerColor)),
          ),
          slider('色相', hsv.hue, 360, hsv.withHue),
          slider('饱和度', hsv.saturation, 1, hsv.withSaturation),
          slider('明度', hsv.value, 1, hsv.withValue),
          TextField(
            controller: hex,
            decoration: InputDecoration(labelText: 'HEX', hintText: 'RRGGBB',
                errorText: valid ? null : '请输入六位十六进制色值'),
            onChanged: (text) => setState(() {
              final raw = text.trim().replaceFirst(RegExp(r'^#'), '');
              valid = RegExp(r'^[a-fA-F0-9]{6}$').hasMatch(raw);
              if (valid) hsv = HSVColor.fromColor(Color(0xff000000 | int.parse(raw, radix: 16)));
            }),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
      FilledButton(onPressed: valid ? () => Navigator.pop(context, hsv.toColor()) : null,
          child: const Text('确定')),
    ],
  );
}
