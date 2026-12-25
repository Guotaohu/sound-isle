/** One line of synced lyrics; time in seconds. */
export class LyricLine {
  readonly time: number;
  readonly text: string;

  constructor(time: number, text: string) {
    this.time = time;
    this.text = text;
  }
}

/**
 * Lyrics of one song: synced lines when the source has timestamps, otherwise plain text.
 * Same rules as the Mac and Android apps.
 */
export class Lyrics {
  readonly lines: LyricLine[];
  readonly plain: string;
  readonly source: string;

  constructor(lines: LyricLine[], plain: string, source: string) {
    this.lines = lines;
    this.plain = plain;
    this.source = source;
  }

  get synced(): boolean {
    return this.lines.length > 0;
  }

  withSource(source: string): Lyrics {
    return new Lyrics(this.lines, this.plain, source);
  }

  /** The line playing at a position in seconds, or -1 before the first line. */
  index(position: number): number {
    let lower = 0;
    let upper = this.lines.length;
    while (lower < upper) {
      const middle = Math.floor((lower + upper) / 2);
      if (this.lines[middle].time <= position + 0.025) {
        lower = middle + 1;
      } else {
        upper = middle;
      }
    }
    return lower - 1;
  }

  /** Back to LRC text, for keeping found lyrics on disk; shift moves every line, in seconds. */
  toLrc(shift: number = 0): string {
    if (this.lines.length === 0) {
      return this.plain;
    }
    const out: string[] = [];
    for (const line of this.lines) {
      const centis = Math.round(Math.max(0, line.time + shift) * 100);
      const stamp = '[' + two(Math.floor(centis / 6000)) + ':' + two(Math.floor(centis / 100) % 60) + '.' + two(centis % 100) + ']';
      for (const part of line.text.split('\n')) {
        out.push(stamp + part);
      }
    }
    return out.join('\n');
  }

  static parse(raw: string, source: string): Lyrics | null {
    const cleaned = raw.replace(/\uFEFF/g, '');
    const offsetMatch = cleaned.match(/^\s*\[offset\s*:\s*([+-]?\d+)\s*\]/im);
    const offset = offsetMatch ? Number(offsetMatch[1]) / 1000 : 0;
    const entries: Map<number, string[]> = new Map();
    const plain: string[] = [];
    for (const piece of cleaned.split(/\r\n|\n|\r/)) {
      const stamp = /\[(\d{1,4}):(\d{1,2})(?:[.:](\d{1,3}))?\]/g;
      const times: number[] = [];
      let match = stamp.exec(piece);
      while (match !== null) {
        const fraction = match[3] ? Number('0.' + match[3]) : 0;
        times.push(Math.max(0, Number(match[1]) * 60 + Number(match[2]) + fraction + offset));
        match = stamp.exec(piece);
      }
      const text = piece.replace(/\[\d{1,4}:\d{1,2}(?:[.:]\d{1,3})?\]/g, '')
        .replace(/<\d{1,4}:\d{1,2}(?:[.:]\d{1,3})?>/g, '').trim();
      if (times.length === 0) {
        if (text.length > 0 && !/^\[[a-zA-Z]+\s*:/.test(text)) {
          plain.push(text);
        }
        continue;
      }
      for (const time of times) {
        let list = entries.get(time);
        if (list === undefined) {
          list = [];
          entries.set(time, list);
        }
        if (text.length > 0 && !list.includes(text)) {
          list.push(text);
        }
      }
    }
    const lines: LyricLine[] = [];
    entries.forEach((texts: string[], time: number) => {
      lines.push(new LyricLine(time, texts.join('\n')));
    });
    lines.sort((a: LyricLine, b: LyricLine) => a.time - b.time);
    if (lines.some((l: LyricLine) => l.text.length > 0)) {
      return new Lyrics(lines, '', source);
    }
    const literal = plain.join('\n');
    return literal.length === 0 ? null : new Lyrics([], literal, source);
  }
}

function two(value: number): string {
  return value < 10 ? '0' + value : '' + value;
}

/** "3:07", or "1:02:07" past an hour. */
export function clock(seconds: number): string {
  const value = Number.isFinite(seconds) ? Math.floor(Math.max(0, seconds)) : 0;
  if (value >= 3600) {
    return Math.floor(value / 3600) + ':' + two(Math.floor(value / 60) % 60) + ':' + two(value % 60);
  }
  return Math.floor(value / 60) + ':' + two(value % 60);
}
