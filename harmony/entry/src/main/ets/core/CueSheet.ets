import { util } from '@kit.ArkTS';

export class CueEntry {
  number: number = 0;
  title: string = '';
  performer: string = '';
  start: number = -1;
}

export class CueFile {
  name: string = '';
  entries: CueEntry[] = [];
}

/** Text files next to music are often not UTF-8: Chinese ones are usually GBK, Taiwanese Big5, Japanese Shift-JIS. */
export function decodeText(data: Uint8Array): string {
  if (data.length >= 2 && data[0] === 0xFF && data[1] === 0xFE) {
    return decodeAs(data, 'utf-16le', false) ?? '';
  }
  if (data.length >= 2 && data[0] === 0xFE && data[1] === 0xFF) {
    return decodeAs(data, 'utf-16be', false) ?? '';
  }
  for (const name of ['utf-8', 'gb18030', 'big5', 'shift_jis', 'euc-kr']) {
    const text = decodeAs(data, name, true);
    if (text !== null && !text.includes('\uFFFD')) {
      return text.replace(/^\uFEFF/, '');
    }
  }
  return decodeAs(data, 'utf-8', false) ?? '';
}

export function decodeAs(data: Uint8Array, encoding: string, fatal: boolean): string | null {
  try {
    const options: util.TextDecoderOptions = { fatal: fatal, ignoreBOM: true };
    return util.TextDecoder.create(encoding, options).decodeToString(data);
  } catch (_) {
    return null;
  }
}

/**
 * A CUE sheet: one big audio file (or one per disc) holding a whole album, with the start of each song.
 * Same rules as the Mac and Android apps: every entry becomes its own song pointing into the big file.
 */
export class CueSheet {
  title: string = '';
  performer: string = '';
  date: string = '';
  genre: string = '';
  disc: number = 0;
  files: CueFile[] = [];

  static parse(text: string): CueSheet | null {
    const sheet = new CueSheet();
    let entry: CueEntry | null = null;
    for (const raw of text.split(/\r\n|\n|\r/)) {
      const line = raw.trim();
      const space = line.indexOf(' ');
      if (space < 0) {
        continue;
      }
      const command = line.substring(0, space).toUpperCase();
      const rest = line.substring(space + 1).trim();
      const parts = rest.split(/\s+/);
      if (command === 'FILE') {
        const file = new CueFile();
        file.name = quoted(rest, true);
        sheet.files.push(file);
        entry = null;
      } else if (command === 'TRACK') {
        entry = null;
        const number = parseInt(parts[0], 10);
        // Only audio tracks; data tracks on enhanced CDs are skipped.
        if (!Number.isNaN(number) && (parts.length < 2 || parts[1].toUpperCase() === 'AUDIO') && sheet.files.length > 0) {
          entry = new CueEntry();
          entry.number = number;
          sheet.files[sheet.files.length - 1].entries.push(entry);
        }
      } else if (command === 'TITLE') {
        if (entry !== null) {
          entry.title = quoted(rest, false).trim();
        } else {
          sheet.title = quoted(rest, false).trim();
        }
      } else if (command === 'PERFORMER') {
        if (entry !== null) {
          entry.performer = quoted(rest, false).trim();
        } else {
          sheet.performer = quoted(rest, false).trim();
        }
      } else if (command === 'INDEX') {
        if (entry !== null && parts.length >= 2 && parseInt(parts[0], 10) === 1) {
          entry.start = frames(parts[1]);
        }
      } else if (command === 'REM' && parts.length >= 2) {
        const value = quoted(rest.substring(parts[0].length).trim(), false).trim();
        const key = parts[0].toUpperCase();
        if (key === 'DATE') {
          sheet.date = value;
        } else if (key === 'GENRE') {
          sheet.genre = value;
        } else if (key === 'DISCNUMBER') {
          sheet.disc = leadingNumber(value);
        }
      }
    }
    for (const file of sheet.files) {
      file.entries = file.entries.filter((e: CueEntry) => e.start >= 0);
      file.entries.sort((a: CueEntry, b: CueEntry) => a.start - b.start);
    }
    sheet.files = sheet.files.filter((f: CueFile) => f.entries.length > 0);
    return sheet.files.length === 0 ? null : sheet;
  }

  /** "CD2", "Disc 2", "disk2", "第二张" in a name; 0 when there is none. */
  static discNumber(name: string): number {
    const match = name.match(/(?:cd|disc|disk)[\s._-]*0?(\d{1,2})/i);
    if (match) {
      return Number(match[1]);
    }
    const chinese = name.match(/第([一二三四五六])张/);
    return chinese ? '一二三四五六'.indexOf(chinese[1]) + 1 : 0;
  }
}

/** "2/12" → 2; 0 when there is no number. */
export function leadingNumber(value: string): number {
  const match = value.match(/^\s*(\d+)/);
  return match ? Number(match[1]) : 0;
}

/** mm:ss:ff, with 75 frames a second; -1 when it can't be read. */
function frames(value: string): number {
  const match = value.match(/^(\d+):(\d+):(\d+)$/);
  return match ? Number(match[1]) * 60 + Number(match[2]) + Number(match[3]) / 75 : -1;
}

function quoted(value: string, dropLastWord: boolean): string {
  const first = value.indexOf('"');
  const last = value.lastIndexOf('"');
  if (first >= 0 && last > first) {
    return value.substring(first + 1, last);
  }
  // FILE name WAVE  →  name
  const space = value.lastIndexOf(' ');
  return dropLastWord && space > 0 ? value.substring(0, space) : value;
}
