import { image } from '@kit.ImageKit';
import { Track } from '../library/Models';

/** Dark only, restrained: soft white for emphasis; colour comes from the album covers. */
export class Palette {
  static readonly ground: string = '#FF121110';
  static readonly accent: string = '#FFF0F0F0';
  static readonly ink: string = '#FF1A1817';
  static readonly text: string = '#FFF2F0ED';
  static readonly secondary: string = '#94F2F0ED';
  static readonly tertiary: string = '#57F2F0ED';
  static readonly hairline: string = '#14FFFFFF';
  static readonly glass: string = '#12FFFFFF';
  static readonly sheet: string = '#FF1E1C1A';
}

/** Where the person is, and how much room the status bar and the gesture bar take (in vp). */
@ObservedV2
class UiModel {
  @Trace top: number = 36;
  @Trace bottom: number = 20;
  @Trace nowPlaying: boolean = false;
  @Trace immersive: boolean = false;
  /** The song whose 歌曲信息 are shown. */
  @Trace inspected: Track | null = null;
  readonly pages: NavPathStack = new NavPathStack();

  /** 返回: closes what lies on top first. True when something was closed. */
  back(): boolean {
    if (this.immersive) {
      this.immersive = false;
      return true;
    }
    if (this.nowPlaying) {
      this.nowPlaying = false;
      return true;
    }
    return false;
  }

  open(page: string, id: string = ''): void {
    this.nowPlaying = false;
    this.pages.pushPath({ name: page, param: id });
  }
}

export const Ui = new UiModel();

/** Colours taken from a cover: a dark ground, and a tiny copy blurred into soft colour fields. */
export class CoverLook {
  readonly ground: string;
  readonly wash: image.PixelMap | null;

  constructor(ground: string, wash: image.PixelMap | null) {
    this.ground = ground;
    this.wash = wash;
  }
}

const SIDE = 40;

export class CoverLooks {
  static readonly neutral: CoverLook = new CoverLook('#FF171513', null);
  private static cache: Map<string, CoverLook> = new Map();

  static async load(path: string): Promise<CoverLook> {
    if (path.length === 0) {
      return CoverLooks.neutral;
    }
    let look = CoverLooks.cache.get(path);
    if (look === undefined) {
      try {
        look = await CoverLooks.make(path);
      } catch (_) {
        look = CoverLooks.neutral;
      }
      if (CoverLooks.cache.size > 40) {
        CoverLooks.cache.clear();
      }
      CoverLooks.cache.set(path, look);
    }
    return look;
  }

  private static async make(path: string): Promise<CoverLook> {
    const source = image.createImageSource(path);
    const options: image.DecodingOptions = {
      editable: true, desiredPixelFormat: image.PixelMapFormat.RGBA_8888, desiredSize: { width: SIDE, height: SIDE }
    };
    const small = await source.createPixelMap(options);
    source.release();
    const buffer = new ArrayBuffer(SIDE * SIDE * 4);
    await small.readPixelsToBuffer(buffer);
    small.release();
    const pixels = new Uint8Array(buffer);
    const ground = groundOf(pixels);
    for (let i = 0; i < 3; i++) {
      blur(pixels, SIDE, 5);
    }
    const wash = await image.createPixelMap(buffer, {
      size: { width: SIDE, height: SIDE }, srcPixelFormat: image.PixelMapFormat.RGBA_8888,
      pixelFormat: image.PixelMapFormat.RGBA_8888, editable: false
    });
    return new CoverLook(ground, wash);
  }
}

/** The most colourful hue of a cover, weighted by saturation, as a very dark ground. */
function groundOf(p: Uint8Array): string {
  const scores: number[] = new Array<number>(24).fill(0);
  const sats: number[] = new Array<number>(24).fill(0);
  for (let i = 0; i < p.length; i += 4) {
    const r = p[i] / 255;
    const g = p[i + 1] / 255;
    const b = p[i + 2] / 255;
    const high = Math.max(r, g, b);
    const range = high - Math.min(r, g, b);
    const sat = high > 0 ? range / high : 0;
    if (p[i + 3] < 128 || sat < 0.16 || high < 0.13) {
      continue;
    }
    let hue = high === r ? (g - b) / range : (high === g ? 2 + (b - r) / range : 4 + (r - g) / range);
    hue = (hue + 6) % 6;
    const bucket = Math.round(hue * 4) % 24;
    const weight = sat * sat * (0.25 + high);
    scores[bucket] += weight;
    sats[bucket] += sat * weight;
  }
  let best = 0;
  scores.forEach((score: number, i: number) => {
    if (score > scores[best]) {
      best = i;
    }
  });
  if (scores[best] <= 2.5) {
    return CoverLooks.neutral.ground;
  }
  return hsv(best / 4, Math.min(1, 0.10 + sats[best] / scores[best] * 0.22), 0.11);
}

/** hue in 0..6 */
function hsv(hue: number, sat: number, value: number): string {
  const channel = (n: number): string => {
    const k = (n + hue) % 6;
    const v = value - value * sat * Math.max(0, Math.min(k, 4 - k, 1));
    return Math.round(v * 255).toString(16).padStart(2, '0');
  };
  return '#FF' + channel(5) + channel(3) + channel(1);
}

function blur(p: Uint8Array, n: number, r: number): void {
  const held = new Uint8Array(p.length);
  for (let pass = 0; pass < 2; pass++) {
    const from = pass === 0 ? p : held;
    const to = pass === 0 ? held : p;
    const step = pass === 0 ? 4 : n * 4;
    const across = pass === 0 ? n * 4 : 4;
    for (let line = 0; line < n; line++) {
      for (let i = 0; i < n; i++) {
        for (let c = 0; c < 4; c++) {
          let sum = 0;
          for (let k = -r; k <= r; k++) {
            sum += from[line * across + Math.max(0, Math.min(n - 1, i + k)) * step + c];
          }
          to[line * across + i * step + c] = sum / (2 * r + 1);
        }
      }
    }
  }
}
