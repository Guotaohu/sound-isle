import { fileIo as fs } from '@kit.CoreFileKit';
import { media } from '@kit.MediaKit';
import { image } from '@kit.ImageKit';
import { CueFile, CueSheet, decodeText, leadingNumber } from '../core/CueSheet';
import { cleanTag, coverScore } from '../core/TagText';
import { readTags, Tags } from '../core/Tags';
import { Codecs, Probe } from './Codecs';
import { TextKeys, UNKNOWN_ALBUM, UNKNOWN_ARTIST } from '../core/TextKeys';
import { Files } from './Files';
import { copyData, stableId, TrackData } from './Models';

/** What was read from one audio file last time, so unchanged files are not opened again. */
export interface CachedMeta {
  stamp: string;
  data: TrackData;
  /** The CUE sheet inside the file, for whole albums. */
  sheet: string;
}

interface Reading {
  data: TrackData;
  sheet: string;
}

export const AUDIO = ['mp3', 'flac', 'm4a', 'm4b', 'mp4', 'aac', 'alac', 'ogg', 'oga', 'opus', 'wav', 'ape', 'wma', 'asf', 'wv', 'aiff', 'aif', 'aifc', 'caf'];
export const EXTRA = ['lrc', 'cue', 'jpg', 'jpeg', 'png', 'webp'];
const PICTURES = ['jpg', 'jpeg', 'png', 'webp'];

class Entry {
  readonly path: string;
  readonly name: string;
  readonly ext: string;
  readonly stem: string;
  readonly size: number;
  readonly stamp: string;

  constructor(path: string, name: string, size: number, modified: number) {
    const dot = name.lastIndexOf('.');
    this.path = path;
    this.name = name;
    this.ext = dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
    this.stem = dot > 0 ? name.substring(0, dot) : name;
    this.size = size;
    this.stamp = size + ':' + modified;
  }
}

/** Walks the music folders and turns the files in them into songs. The files are only read. */
export class Scanner {
  readonly cache: Record<string, CachedMeta> = {};
  private old: Record<string, CachedMeta>;
  private artDir: string;
  private onProgress: (files: number) => void;
  private found: number = 0;
  cancelled: boolean = false;

  constructor(old: Record<string, CachedMeta>, artDir: string, onProgress: (files: number) => void) {
    this.old = old;
    this.artDir = artDir;
    this.onProgress = onProgress;
  }

  async scan(roots: string[]): Promise<TrackData[]> {
    Files.makeDir(this.artDir);
    const result: TrackData[] = [];
    const pending = roots.slice();
    while (pending.length > 0 && !this.cancelled) {
      const folder = pending.shift() as string;
      const files: Entry[] = [];
      let names: string[] = [];
      try {
        names = await fs.listFile(folder);
      } catch (_) {
        continue;
      }
      for (const name of names) {
        if (name.startsWith('.')) {
          continue;
        }
        try {
          const path = folder + '/' + name;
          const stat = await fs.stat(path);
          if (stat.isDirectory()) {
            pending.push(path);
          } else {
            files.push(new Entry(path, name, stat.size, stat.mtime));
          }
        } catch (_) {
          // Gone while we were looking.
        }
      }
      if (files.length > 0) {
        const songs = await this.folder(files, folder);
        songs.forEach((s: TrackData) => result.push(s));
      }
    }
    return result;
  }

  /** All songs of one folder: CUE albums split into songs, the rest one song per file. */
  private async folder(files: Entry[], folder: string): Promise<TrackData[]> {
    const audio = files.filter((f: Entry) => AUDIO.includes(f.ext));
    const lyrics = files.filter((f: Entry) => f.ext === 'lrc');
    const folderName = folder.substring(folder.lastIndexOf('/') + 1);
    const bases: Map<string, TrackData> = new Map();
    for (const entry of audio) {
      if (this.cancelled) {
        return [];
      }
      const cached = this.old[entry.path];
      if (cached && cached.stamp === entry.stamp) {
        this.cache[entry.path] = cached;
      } else {
        const found = await this.read(entry);
        const meta: CachedMeta = { stamp: entry.stamp, data: found.data, sheet: found.sheet };
        this.cache[entry.path] = meta;
      }
      bases.set(entry.path, this.cache[entry.path].data);
      this.found += 1;
      this.onProgress(this.found);
    }

    const result: TrackData[] = [];
    const consumed: Set<string> = new Set();
    // CUE sheets: one big file per album (or per disc).
    for (const cue of files.filter((f: Entry) => f.ext === 'cue')) {
      const sheet = CueSheet.parse(decodeText(Files.bytes(cue.path, 512 * 1024)));
      if (sheet === null) {
        continue;
      }
      sheet.files.forEach((file: CueFile, index: number) => {
        const target = this.audioFor(file.name, cue, audio, sheet.files.length === 1);
        const base = target ? bases.get(target.path) : undefined;
        if (!target || !base || consumed.has(target.path)) {
          return;
        }
        consumed.add(target.path);
        const disc = sheet.disc || CueSheet.discNumber(cue.stem) || CueSheet.discNumber(folderName) ||
          (sheet.files.length > 1 ? index + 1 : 0);
        this.split(sheet, file, base, disc, lyrics).forEach((s: TrackData) => result.push(s));
      });
    }
    for (const entry of audio) {
      if (consumed.has(entry.path)) {
        continue;
      }
      const base = bases.get(entry.path) as TrackData;
      const inside = this.cache[entry.path].sheet;
      const sheet = inside.length > 0 ? CueSheet.parse(inside) : null;
      if (sheet !== null && sheet.files[0].entries.length > 1) {
        const disc = sheet.disc || CueSheet.discNumber(entry.stem) || CueSheet.discNumber(folderName);
        this.split(sheet, sheet.files[0], base, disc, lyrics).forEach((s: TrackData) => result.push(s));
        continue;
      }
      const d = copyData(base);
      const stem = TextKeys.folded(entry.stem);
      d.lrc = lyrics.find((l: Entry) => TextKeys.folded(l.stem) === stem)?.path ?? '';
      result.push(d);
    }

    // Covers: one picture per album in this folder, kept small on disk.
    const arts: Map<string, string> = new Map();
    for (const d of result) {
      const key = TextKeys.identity(d.albumArtist) + '\u001F' + TextKeys.identity(d.album);
      let art = arts.get(key);
      if (art === undefined) {
        art = await this.artwork(d, folder + '\u001F' + key, files);
        arts.set(key, art);
      }
      d.art = art;
    }
    return result;
  }

  private split(sheet: CueSheet, file: CueFile, base: TrackData, disc: number, lyrics: Entry[]): TrackData[] {
    return file.entries.map((song, i: number) => {
      const d = copyData(base);
      d.start = Math.round(song.start * 1000);
      d.end = i + 1 < file.entries.length ? Math.round(file.entries[i + 1].start * 1000) : 0;
      d.id = stableId(base.path + '#' + d.start);
      d.title = song.title || '第 ' + song.number + ' 首';
      d.artist = song.performer || sheet.performer || base.artist;
      d.album = sheet.title || base.album;
      d.albumArtist = sheet.performer || song.performer || base.albumArtist;
      d.track = song.number;
      d.disc = disc || base.disc;
      d.year = sheet.date || base.year;
      d.genre = sheet.genre || base.genre;
      d.duration = Math.max(0, (d.end || base.duration) - d.start);
      const title = TextKeys.folded(d.title);
      d.lrc = lyrics.find((l: Entry) => TextKeys.folded(l.stem).includes(title))?.path ?? '';
      return d;
    });
  }

  /** The audio file a FILE line means; rips often say "album.wav" while the file is now "album.flac". */
  private audioFor(name: string, cue: Entry, audio: Entry[], onlyFile: boolean): Entry | undefined {
    const wanted = name.toLowerCase();
    const dot = wanted.lastIndexOf('.');
    const stem = dot > 0 ? wanted.substring(0, dot) : wanted;
    const direct = audio.find((a: Entry) => a.name.toLowerCase() === wanted) ??
      audio.find((a: Entry) => a.stem.toLowerCase() === stem) ??
      audio.find((a: Entry) => a.stem.toLowerCase() === cue.stem.toLowerCase());
    if (direct || !onlyFile) {
      return direct;
    }
    const large = audio.filter((a: Entry) => a.size > 60000000);
    return large.length === 1 ? large[0] : undefined;
  }

  private async read(entry: Entry): Promise<Reading> {
    // "陈奕迅 - 十年.ape" without tags still says who sings what.
    const dash = entry.stem.indexOf(' - ');
    const singer = dash > 0 ? entry.stem.substring(0, dash).trim() : UNKNOWN_ARTIST;
    const title = dash > 0 ? entry.stem.substring(dash + 3).trim() : entry.stem;
    const d: TrackData = {
      id: stableId(entry.path), path: entry.path, file: entry.name, title: title, artist: singer,
      album: UNKNOWN_ALBUM, albumArtist: '', duration: 0, track: 0, disc: 0, year: '', genre: '',
      format: entry.ext.toUpperCase(), codec: '', sampleRate: 0, channels: 0, bits: 0, bitRate: 0, label: '',
      art: '', lrc: '', start: -1, end: 0
    };
    const result: Reading = { data: d, sheet: '' };
    const probe = await Codecs.probe(entry.path);
    if (probe !== null) {
      this.describe(d, probe);
      result.sheet = d.duration > 600000 ? probe.tags['cuesheet'] ?? '' : '';
    } else {
      await this.readWithSystem(entry, result);
    }
    d.albumArtist = d.albumArtist || d.artist;
    return result;
  }

  private describe(d: TrackData, probe: Probe): void {
    const tag = (names: string[]): string => {
      for (const name of names) {
        const value = cleanTag(probe.tags[name]);
        if (value.length > 0) {
          return value;
        }
      }
      return '';
    };
    d.title = tag(['title']) || d.title;
    d.artist = tag(['artist', 'author']) || d.artist;
    d.album = tag(['album']) || d.album;
    d.albumArtist = tag(['album_artist', 'albumartist', 'album artist']);
    d.track = leadingNumber(tag(['track', 'tracknumber']));
    d.disc = leadingNumber(tag(['disc', 'discnumber']));
    d.year = tag(['date', 'year']);
    d.genre = tag(['genre']);
    d.label = tag(['label', 'publisher', 'organization']);
    d.duration = probe.duration;
    d.codec = probe.codec;
    d.sampleRate = probe.sampleRate;
    d.channels = probe.channels;
    d.bits = probe.bits;
    d.bitRate = probe.bitRate;
  }

  /** Files the decoder can't read: what the system's own reader says. */
  private async readWithSystem(entry: Entry, result: Reading): Promise<void> {
    const d = result.data;
    let file: fs.File | null = null;
    let extractor: media.AVMetadataExtractor | null = null;
    try {
      file = fs.openSync(entry.path, fs.OpenMode.READ_ONLY);
      const tags: Tags = readTags(Files.reader(file.fd), entry.size);
      d.track = leadingNumber(tags.track);
      d.disc = leadingNumber(tags.disc);
      d.year = tags.year;
      extractor = await media.createAVMetadataExtractor();
      extractor.fdSrc = { fd: file.fd, offset: 0, length: entry.size };
      const meta = await extractor.fetchMetadata();
      d.title = cleanTag(meta.title) || d.title;
      d.artist = cleanTag(meta.artist) || d.artist;
      d.album = cleanTag(meta.album) || d.album;
      d.albumArtist = tags.albumArtist || cleanTag(meta.albumArtist);
      d.duration = Number(meta.duration ?? 0) || 0;
      d.genre = cleanTag(meta.genre);
      d.year = d.year || (meta.dateTime ?? '');
      d.sampleRate = Number(meta.sampleRate ?? 0) || 0;
      result.sheet = d.duration > 600000 ? tags.cueSheet : '';
    } catch (_) {
      // Unreadable tags: the file name is the title.
    } finally {
      await this.release(extractor);
      Files.close(file);
    }
  }

  private async release(extractor: media.AVMetadataExtractor | null): Promise<void> {
    try {
      await extractor?.release();
    } catch (_) {
      // Nothing to release.
    }
  }

  private async artwork(song: TrackData, key: string, files: Entry[]): Promise<string> {
    const source = files.find((f: Entry) => f.path === song.path);
    const pictures = files.filter((f: Entry) => PICTURES.includes(f.ext));
    const stems = files.filter((f: Entry) => AUDIO.includes(f.ext)).map((f: Entry) => f.stem.trim().toLowerCase());
    const covers = pictures.filter((p: Entry) => coverScore(p.stem, stems, pictures.length === 1) > 0);
    covers.sort((a: Entry, b: Entry) => coverScore(b.stem, stems, false) - coverScore(a.stem, stems, false));
    const path = this.artDir + '/' + stableId(key + '\u001F' + (source?.stamp ?? '') + '\u001F' + (covers[0]?.stamp ?? '')) + '.jpg';
    if (Files.exists(path)) {
      return path;
    }
    if (source && await Codecs.cover(source.path, path + '.tmp')) {
      const data = Files.bytes(path + '.tmp', 40 * 1024 * 1024);
      Files.remove(path + '.tmp');
      if (data.length > 0 && await Files.savePicture(data.slice().buffer as ArrayBuffer, path, 1000)) {
        return path;
      }
    }
    const inside = source && !source.ext.match(/^(ape|wma|asf|wv|aiff?|aifc|caf)$/) ? await this.embedded(source) : null;
    if (inside !== null && await Files.savePixels(inside, path)) {
      return path;
    }
    if (covers.length > 0) {
      const data = Files.bytes(covers[0].path, 30 * 1024 * 1024);
      if (data.length > 0 && await Files.savePicture(data.slice().buffer as ArrayBuffer, path, 1000)) {
        return path;
      }
    }
    return '';
  }

  private async embedded(entry: Entry): Promise<image.PixelMap | null> {
    let file: fs.File | null = null;
    let extractor: media.AVMetadataExtractor | null = null;
    try {
      file = fs.openSync(entry.path, fs.OpenMode.READ_ONLY);
      extractor = await media.createAVMetadataExtractor();
      extractor.fdSrc = { fd: file.fd, offset: 0, length: entry.size };
      const picture = await extractor.fetchAlbumCover();
      try {
        const size = picture.getImageInfoSync().size;
        const scale = 1000 / Math.max(size.width, size.height);
        if (scale < 1) {
          await picture.scale(scale, scale);
        }
      } catch (_) {
        // Kept at its full size.
      }
      return picture;
    } catch (_) {
      return null;
    } finally {
      await this.release(extractor);
      Files.close(file);
    }
  }
}
