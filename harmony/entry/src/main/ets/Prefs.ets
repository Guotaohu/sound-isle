import { preferences } from '@kit.ArkData';
import { App } from './App';

/** Settings people can change (设置). Each one is kept on disk and observed by the screens. */
@ObservedV2
class PrefsModel {
  private store: preferences.Preferences | null = null;
  @Trace resumeLastTrack: boolean = true;
  @Trace lyricSize: number = 22;
  @Trace immersiveLyricSize: number = 30;
  @Trace flowingBackground: boolean = true;
  @Trace pauseDim: boolean = true;
  @Trace coverTint: boolean = true;
  @Trace discInertia: boolean = true;
  @Trace haptics: boolean = true;
  @Trace autoLyrics: boolean = true;
  @Trace albumYearsOnline: boolean = true;
  @Trace albumCoversOnline: boolean = true;
  @Trace artistPhotosOnline: boolean = true;
  /** "grid", "flow" or "timeline". */
  @Trace albumView: string = 'grid';

  init(): void {
    this.store = preferences.getPreferencesSync(App.context, { name: 'settings' });
    this.resumeLastTrack = this.bool('resumeLastTrack');
    this.lyricSize = this.number('lyricSize', 22);
    this.immersiveLyricSize = this.number('immersiveLyricSize', 30);
    this.flowingBackground = this.bool('flowingBackground');
    this.pauseDim = this.bool('pauseDim');
    this.coverTint = this.bool('coverTint');
    this.discInertia = this.bool('discInertia');
    this.haptics = this.bool('haptics');
    this.autoLyrics = this.bool('autoLyrics');
    this.albumYearsOnline = this.bool('albumYearsOnline');
    this.albumCoversOnline = this.bool('albumCoversOnline');
    this.artistPhotosOnline = this.bool('artistPhotosOnline');
    this.albumView = this.string('albumView', 'grid');
  }

  private bool(key: string): boolean {
    return this.store?.getSync(key, true) as boolean;
  }

  number(key: string, fallback: number): number {
    return (this.store?.getSync(key, fallback) ?? fallback) as number;
  }

  string(key: string, fallback: string): string {
    return (this.store?.getSync(key, fallback) ?? fallback) as string;
  }

  put(key: string, value: preferences.ValueType): void {
    try {
      this.store?.putSync(key, value);
      this.store?.flush().catch(() => {
      });
    } catch (_) {
      // The setting still holds until the app closes.
    }
  }
}

export const Prefs = new PrefsModel();
