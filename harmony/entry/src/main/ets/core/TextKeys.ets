import { i18n } from '@kit.LocalizationKit';

export const UNKNOWN_ARTIST = '未知歌手';
export const UNKNOWN_ALBUM = '未知专辑';

export class Pinyin {
  readonly full: string;
  readonly initials: string;

  constructor(full: string, initials: string) {
    this.full = full;
    this.initials = initials;
  }
}

/**
 * Names compared the way the Mac and Android apps compare them:
 * traditional and simplified spellings are the same name, and search understands pinyin and initials.
 */
export class TextKeys {
  private static transliterators: Map<string, i18n.Transliterator | null> = new Map();
  private static simplifiedCache: Map<string, string> = new Map();
  private static pinyinCache: Map<string, Pinyin> = new Map();

  private static convert(id: string, value: string): string {
    let tool = TextKeys.transliterators.get(id);
    if (tool === undefined) {
      try {
        tool = i18n.Transliterator.getInstance(id);
      } catch (_) {
        tool = null;
      }
      TextKeys.transliterators.set(id, tool ?? null);
    }
    if (!tool) {
      return value;
    }
    try {
      const result = tool.transform(value);
      return result.length > 0 ? result : value;
    } catch (_) {
      return value;
    }
  }

  static hasHan(value: string): boolean {
    return /[\u3400-\u9FFF\uF900-\uFAFF]/.test(value);
  }

  /** Case, accents and full-width letters ignored. */
  static folded(value: string): string {
    return value.trim().normalize('NFKD').replace(/\p{M}+/gu, '').toLowerCase();
  }

  static simplified(value: string): string {
    if (!TextKeys.hasHan(value)) {
      return value;
    }
    let result = TextKeys.simplifiedCache.get(value);
    if (result === undefined) {
      result = TextKeys.convert('Hant-Hans', value);
      TextKeys.simplifiedCache.set(value, result);
    }
    return result;
  }

  static traditional(value: string): string {
    return TextKeys.hasHan(value) ? TextKeys.convert('Hans-Hant', value) : value;
  }

  /** The key two spellings of one name share. */
  static identity(value: string): string {
    return TextKeys.folded(TextKeys.simplified(value));
  }

  /** Pinyin without tones or spaces, and its initials: "陈奕迅" → "chenyixun", "cyx". */
  static pinyin(value: string): Pinyin {
    if (!TextKeys.hasHan(value)) {
      return new Pinyin(TextKeys.folded(value).replace(/[^\p{L}\p{N}]+/gu, ''), '');
    }
    let result = TextKeys.pinyinCache.get(value);
    if (result === undefined) {
      // One character at a time, so a missing space between syllables can't blur the initials.
      const words: string[] = [];
      for (const piece of TextKeys.simplified(value).match(/[\u3400-\u9FFF\uF900-\uFAFF]|[^\u3400-\u9FFF\uF900-\uFAFF]+/g) ?? []) {
        const latin = TextKeys.hasHan(piece) ? TextKeys.convert('Any-Latn', piece) : piece;
        for (const word of TextKeys.folded(latin).split(/[^\p{L}\p{N}]+/u)) {
          if (word.length > 0) {
            words.push(word);
          }
        }
      }
      result = new Pinyin(words.join(''), words.map((w: string) => w.charAt(0)).join(''));
      TextKeys.pinyinCache.set(value, result);
    }
    return result;
  }

  /** Sorting key: pinyin for Chinese names, so 陈 sits with C. */
  static sortKey(value: string): string {
    return TextKeys.hasHan(value) ? TextKeys.pinyin(value).full : TextKeys.folded(value);
  }

  /** For matching against online catalogues: simplified, folded, edition notes dropped. */
  static comparable(value: string): string {
    return TextKeys.folded(TextKeys.simplified(value)
      .replace(/\s*[(\[（【].*?[)\]）】]/g, '')
      .replace(/\s+-\s+(EP|Single)$/i, ''));
  }

  static sameName(found: string, wanted: string): boolean {
    const a = TextKeys.comparable(found);
    return a.length > 0 && a === TextKeys.comparable(wanted);
  }

  static sameArtist(found: string, wanted: string): boolean {
    const a = TextKeys.comparable(found);
    const b = TextKeys.comparable(wanted);
    if (b.length === 0 || wanted === UNKNOWN_ARTIST) {
      return true;
    }
    return a === b || (a.length >= 2 && b.length >= 2 && (a.includes(b) || b.includes(a)));
  }
}

export class SearchQuery {
  readonly text: string;
  readonly compact: string;
  readonly latin: boolean;

  constructor(raw: string) {
    this.text = TextKeys.identity(raw);
    this.compact = this.text.replace(/\s+/g, '');
    this.latin = /^[a-z0-9]+$/.test(this.compact);
  }

  get isEmpty(): boolean {
    return this.compact.length === 0;
  }
}

/** What search looks at: the names (simplified), and their pinyin in full and as initials. */
export class SearchKey {
  private text: string;
  private pinyin: string;
  private initials: string;

  constructor(names: string[], extra: string) {
    this.text = TextKeys.identity(names.join(' ') + ' ' + extra);
    const parts = names.map((n: string) => TextKeys.pinyin(n));
    this.pinyin = parts.map((p: Pinyin) => p.full).join('|');
    this.initials = parts.map((p: Pinyin) => p.initials).join('|');
  }

  matches(query: SearchQuery): boolean {
    if (this.text.includes(query.text)) {
      return true;
    }
    if (!query.latin) {
      return false;
    }
    return this.pinyin.includes(query.compact) || (query.compact.length >= 2 && this.initials.includes(query.compact));
  }
}
