import 'package:material_ui/material_ui.dart';

import '../models/printer_state.dart';

class PrinterStatusBar extends StatelessWidget {
  final PrinterState state;
  final VoidCallback onReconnect;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onStop;
  final ValueChanged<AmsTray>? onTrayTap;

  const PrinterStatusBar({
    super.key,
    required this.state,
    required this.onReconnect,
    required this.onPause,
    required this.onResume,
    required this.onStop,
    this.onTrayTap,
  });

  Color _statusColor() {
    if (state.connecting) return Colors.amber;
    if (!state.connected) return Colors.grey;
    if (state.isPrinting) return const Color(0xFF00AE42);
    if (state.isPaused) return Colors.orange;
    if (state.gcodeState == 'FAILED') return Colors.redAccent;
    return const Color(0xFF38BDF8);
  }

  String _statusLabel() {
    if (state.connecting) return 'Connecting…';
    if (!state.connected) return 'Offline';
    switch (state.gcodeState) {
      case 'RUNNING':
        return 'Printing ${state.progressPercent}%';
      case 'PREPARE':
        return 'Preparing…';
      case 'PAUSE':
        return 'Paused';
      case 'FINISH':
        return 'Finished';
      case 'FAILED':
        return 'Failed';
      default:
        return 'Idle';
    }
  }

  @override
  Widget build(BuildContext context) {
    final statusColor = _statusColor();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: const BoxDecoration(
        color: Color(0xFF16191E),
        border: Border(bottom: BorderSide(color: Color(0xFF262B33))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'X1C · ${_statusLabel()}',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
              const Spacer(),
              if (state.connected) ...[
                Text(
                  '${state.nozzleTemp.round()}° / ${state.bedTemp.round()}°C',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              InkWell(
                onTap: onReconnect,
                borderRadius: BorderRadius.circular(16),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.refresh, size: 18, color: Color(0xFF9CA3AF)),
                ),
              ),
            ],
          ),
          if (state.connected && (state.isPrinting || state.isPaused)) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (state.progressPercent / 100.0).clamp(0.0, 1.0),
                minHeight: 5,
                backgroundColor: const Color(0xFF262B33),
                valueColor: AlwaysStoppedAnimation<Color>(statusColor),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    state.subtaskName.isEmpty
                        ? '${state.remainingMinutes} min left'
                        : '${state.subtaskName} · ${state.remainingMinutes}m left',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF9CA3AF),
                    ),
                  ),
                ),
                if (state.isPaused)
                  TextButton.icon(
                    onPressed: onResume,
                    icon: const Icon(Icons.play_arrow, size: 16),
                    label: const Text('Resume'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: const Color(0xFF00AE42),
                    ),
                  )
                else
                  TextButton.icon(
                    onPressed: onPause,
                    icon: const Icon(Icons.pause, size: 16),
                    label: const Text('Pause'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: Colors.amber,
                    ),
                  ),
                TextButton.icon(
                  onPressed: onStop,
                  icon: const Icon(Icons.stop, size: 16),
                  label: const Text('Stop'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: Colors.redAccent,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final tray in state.amsTrays)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _TrayPill(tray: tray, onTap: onTrayTap),
                  ),
                _TrayPill(tray: state.externalTray, onTap: onTrayTap),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrayPill extends StatelessWidget {
  final AmsTray tray;
  final ValueChanged<AmsTray>? onTap;

  const _TrayPill({required this.tray, this.onTap});

  @override
  Widget build(BuildContext context) {
    final label = tray.isEmpty ? '${tray.displayLabel}: Empty' : '${tray.displayLabel}: ${tray.trayType}';
    return InkWell(
      onTap: (!tray.isEmpty && onTap != null) ? () => onTap!(tray) : null,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF20242C),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: tray.isEmpty
                ? const Color(0xFF2E3440)
                : tray.color.withValues(alpha: 0.7),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tray.isEmpty ? Colors.transparent : tray.color,
                border: Border.all(
                  color: tray.isEmpty
                      ? const Color(0xFF6B7280)
                      : Colors.white24,
                  width: 1,
                ),
              ),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: tray.isEmpty
                    ? const Color(0xFF6B7280)
                    : const Color(0xFFE5E7EB),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
