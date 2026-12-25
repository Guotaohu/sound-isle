import { decodeAs, decodeText } from './CueSheet';

/** Reads part of a file: up to length bytes from offset. */
export type ReadAt = (offset: number, length: number) => Uint8Array;

/** What the system's own reader leaves out: lyrics, disc number, and years as written in the file. */
export class Tags {
  lyrics: string = '';
  disc: string = '';
  track: string = '';
  year: string = '';
  albumArtist: string = '';
  /** A CUE sheet stored inside the audio file (common in FLAC album rips). */
  cueSheet: string = '';
}

const LIMIT = 4 * 1024 * 1024;

export function readTags(read: ReadAt, size: number): Tags {
  const tags = new Tags();
  try {
    const head = read(0, 12);
    if (head.length < 12) {
      return tags;
    }
    let start = 0;
    if (ascii(head, 0, 3) === 'ID3') {
      const length = synchsafe(head, 6);
      id3(read(10, Math.min(length, LIMIT)), head[3], (head[5] & 0x80) !== 0, tags);
      start = 10 + length;
    }
    const next = start > 0 ? read(start, 4) : head;
    if (ascii(next, 0, 4) === 'fLaC') {
      flac(read, start + 4, tags);
    } else if (ascii(head, 4, 4) === 'ftyp') {
      mp4(read, 0, size, 0, tags);
    }
  } catch (_) {
    // A damaged tag: keep what was read.
  }
  return tags;
}

function ascii(data: Uint8Array, at: number, length: number): string {
  let out = '';
  for (let i = at; i < Math.min(at + length, data.length); i++) {
    out += String.fromCharCode(data[i]);
  }
  return out;
}

function big(data: Uint8Array, at: number, length: number): number {
  let value = 0;
  for (let i = 0; i < length; i++) {
    value = value * 256 + data[at + i];
  }
  return value;
}

function synchsafe(data: Uint8Array, at: number): number {
  return data[at] * 2097152 + data[at + 1] * 16384 + data[at + 2] * 128 + data[at + 3];
}

function put(tags: Tags, key: string, value: string): void {
  const text = value.replace(/\0+$/, '').trim();
  if (text.length === 0) {
    return;
  }
  if (key === 'LYRICS' && tags.lyrics.length === 0) {
    tags.lyrics = text;
  } else if (key === 'DISC' && tags.disc.length === 0) {
    tags.disc = text;
  } else if (key === 'TRACK' && tags.track.length === 0) {
    tags.track = text;
  } else if (key === 'YEAR' && tags.year.length === 0) {
    tags.year = text;
  } else if (key === 'CUESHEET' && tags.cueSheet.length === 0) {
    tags.cueSheet = text;
  } else if (key === 'ALBUMARTIST' && tags.albumArtist.length === 0) {
    tags.albumArtist = text;
  }
}

/** ID3v2.2, 2.3 and 2.4. */
function id3(raw: Uint8Array, version: number, unsync: boolean, tags: Tags): void {
  const data = unsync && version < 4 ? resync(raw) : raw;
  const old = version === 2;
  const header = old ? 6 : 10;
  let at = 0;
  while (at + header <= data.length && data[at] !== 0) {
    const id = ascii(data, at, old ? 3 : 4);
    const length = old ? big(data, at + 3, 3) : (version === 4 ? synchsafe(data, at + 4) : big(data, at + 4, 4));
    const from = at + header;
    if (length <= 0 || from + length > data.length) {
      break;
    }
    let body = data.slice(from, from + length);
    if (version === 4 && (data[at + 9] & 0x02) !== 0) {
      body = resync(body);
    }
    if (version === 4 && (data[at + 9] & 0x01) !== 0) {
      body = body.slice(4);
    }
    if (id === 'USLT' || id === 'ULT') {
      put(tags, 'LYRICS', lyricsFrame(body));
    } else if (id === 'TPOS' || id === 'TPA') {
      put(tags, 'DISC', textFrame(body));
    } else if (id === 'TRCK' || id === 'TRK') {
      put(tags, 'TRACK', textFrame(body));
    } else if (id === 'TDRC' || id === 'TYER' || id === 'TYE') {
      put(tags, 'YEAR', textFrame(body));
    } else if (id === 'TPE2' || id === 'TP2') {
      put(tags, 'ALBUMARTIST', textFrame(body));
    }
    at = from + length;
  }
}

function resync(data: Uint8Array): Uint8Array {
  const out = new Uint8Array(data.length);
  let n = 0;
  for (let i = 0; i < data.length; i++) {
    out[n++] = data[i];
    if (data[i] === 0xFF && i + 1 < data.length && data[i + 1] === 0) {
      i++;
    }
  }
  return out.slice(0, n);
}

function encoded(data: Uint8Array, encoding: number): string {
  if (encoding === 1 || encoding === 2) {
    const little = data.length >= 2 && data[0] === 0xFF && data[1] === 0xFE;
    const marked = little || (data.length >= 2 && data[0] === 0xFE && data[1] === 0xFF);
    return (decodeAs(data, little ? 'utf-16le' : 'utf-16be', false) ?? '').substring(marked ? 1 : 0).replace(/^\uFEFF/, '');
  }
  // "Latin-1" tags in Chinese files are really GBK or Big5 most of the time.
  return encoding === 3 ? (decodeAs(data, 'utf-8', false) ?? '') : decodeText(data);
}

function textFrame(body: Uint8Array): string {
  return encoded(body.slice(1), body[0]).split('\0')[0];
}

function lyricsFrame(body: Uint8Array): string {
  const encoding = body[0];
  const wide = encoding === 1 || encoding === 2;
  let at = 4;
  while (at < body.length) {
    if (wide ? body[at] === 0 && body[at + 1] === 0 : body[at] === 0) {
      at += wide ? 2 : 1;
      break;
    }
    at += wide ? 2 : 1;
  }
  return encoded(body.slice(at), encoding);
}

function flac(read: ReadAt, start: number, tags: Tags): void {
  let at = start;
  for (let i = 0; i < 64; i++) {
    const head = read(at, 4);
    if (head.length < 4) {
      return;
    }
    const length = big(head, 1, 3);
    if ((head[0] & 0x7F) === 4) {
      vorbis(read(at + 4, length), tags);
      return;
    }
    if ((head[0] & 0x80) !== 0) {
      return;
    }
    at += 4 + length;
  }
}

function little(data: Uint8Array, at: number): number {
  return data[at] + data[at + 1] * 256 + data[at + 2] * 65536 + data[at + 3] * 16777216;
}

function vorbis(data: Uint8Array, tags: Tags): void {
  let at = 4 + little(data, 0);
  const count = little(data, at);
  at += 4;
  for (let i = 0; i < count && at + 4 <= data.length; i++) {
    const length = little(data, at);
    at += 4;
    const line = decodeAs(data.slice(at, at + length), 'utf-8', false) ?? '';
    at += length;
    const equals = line.indexOf('=');
    const key = line.substring(0, equals).toUpperCase();
    const value = line.substring(equals + 1);
    if (key === 'LYRICS' || key === 'UNSYNCEDLYRICS') {
      put(tags, 'LYRICS', value);
    } else if (key === 'DISCNUMBER') {
      put(tags, 'DISC', value);
    } else if (key === 'TRACKNUMBER') {
      put(tags, 'TRACK', value);
    } else if (key === 'DATE' || key === 'YEAR') {
      put(tags, 'YEAR', value);
    } else if (key === 'CUESHEET') {
      put(tags, 'CUESHEET', value);
    } else if (key === 'ALBUMARTIST' || key === 'ALBUM ARTIST') {
      put(tags, 'ALBUMARTIST', value);
    }
  }
}

/** M4A: moov / udta / meta / ilst, then one box per tag with a "data" box inside. */
function mp4(read: ReadAt, from: number, to: number, depth: number, tags: Tags): void {
  let at = from;
  while (at + 8 <= to) {
    const head = read(at, 16);
    if (head.length < 8) {
      return;
    }
    let length = big(head, 0, 4);
    let header = 8;
    if (length === 1 && head.length >= 16) {
      length = big(head, 8, 8);
      header = 16;
    } else if (length === 0) {
      length = to - at;
    }
    if (length < header) {
      return;
    }
    const kind = ascii(head, 4, 4);
    const end = Math.min(at + length, to);
    if (depth < 3 && kind === ['moov', 'udta', 'meta'][depth]) {
      mp4(read, at + header + (depth === 2 ? 4 : 0), end, depth + 1, tags);
    } else if (depth === 3 && kind === 'ilst') {
      mp4(read, at + header, end, 4, tags);
    } else if (depth === 4) {
      const body = length <= LIMIT ? item(read, at + header, length - header, kind) : null;
      if (body !== null) {
        if (kind === '\u00A9lyr') {
          put(tags, 'LYRICS', decodeAs(body, 'utf-8', false) ?? '');
        } else if (kind === '\u00A9day') {
          put(tags, 'YEAR', decodeAs(body, 'utf-8', false) ?? '');
        } else if (kind === 'aART') {
          put(tags, 'ALBUMARTIST', decodeAs(body, 'utf-8', false) ?? '');
        } else if (body.length >= 4 && big(body, 2, 2) > 0) {
          put(tags, kind === 'disk' ? 'DISC' : 'TRACK', '' + big(body, 2, 2));
        }
      }
    }
    at += length;
  }
}

function item(read: ReadAt, at: number, length: number, kind: string): Uint8Array | null {
  if (!['\u00A9lyr', '\u00A9day', 'aART', 'disk', 'trkn'].includes(kind) || length < 16) {
    return null;
  }
  const box = read(at, length);
  return ascii(box, 4, 4) === 'data' ? box.slice(16, big(box, 0, 4)) : null;
}
