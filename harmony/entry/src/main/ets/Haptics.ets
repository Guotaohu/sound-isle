import { vibrator } from '@kit.SensorServiceKit';
import { Prefs } from './Prefs';

/** A light tap in the hand, like a record edge passing under the finger. */
export function tap(): void {
  if (!Prefs.haptics) {
    return;
  }
  try {
    vibrator.startVibration({ type: 'preset', effectId: 'haptic.clock.timer', count: 1 }, { usage: 'touch' }).catch(() => {
    });
  } catch (_) {
    // This phone has no such effect.
  }
}
