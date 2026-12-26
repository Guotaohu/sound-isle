import { fileIo as fs } from '@kit.CoreFileKit';
import { App } from '../App';
import { decodeText } from '../core/CueSheet';
import { Lyrics } from '../core/Lyrics';
import { readTags } from '../core/Tags';
import { Codecs } from './Codecs';
import { MusicServices } from '../net/MusicServices';
import { Prefs } from '../Prefs';
import { Files } from './Files';
import { Track } from './Models';

interface SavedLyrics {
  source: string;
  lrc: string;
}

const WEEK = 7 * 24 * 3600 * 1000;

/**
 * Where a song's lyrics come from, in order: lyrics found or picked earlier (kept in the app),
 * an .lrc file next to the song, lyrics inside the file, and, when allowed, a search online.
 */
export class LyricsStore {
  private static path(id: string, ext: string): string {
    const dir = App.context.filesDir + '/lyrics';
    Files.makeDir(dir);
    return dir + '/' + id + ext;
  }

  /** What is on hand without the network. */
  static async local(track: Track): Promise<Lyrics | null> {
    try {
      const text = Files.readText(LyricsStore.path(track.id, '.json'));
      if (text.length > 0) {
        const saved = JSON.parse(text) as SavedLyrics;
        const lyrics = Lyrics.parse(saved.lrc, saved.source);
        if (lyrics !== null) {
          return lyrics;
        }
      }
    } catch (_) {
      // Damaged: look elsewhere.
    }
    const lrc = track.data.lrc;
    if (lrc.length > 0) {
      const lyrics = Lyrics.parse(decodeText(Files.bytes(lrc, 4 * 1024 * 1024)), lrc.substring(lrc.lastIndexOf('/') + 1));
      if (lyrics !== null) {
        return lyrics;
      }
    }
    if (track.isCuePart) {
      return null;
    }
    const tags = (await Codecs.probe(track.data.path))?.tags;
    // MP3 files name the language too: "lyrics-chi".
    const key = tags ? Object.keys(tags).find((k: string) => /^(unsynced|synced)?lyrics|^uslt/.test(k)) : undefined;
    const inside = tags && key ? Lyrics.parse(tags[key], '音乐文件内嵌') : null;
    return inside ?? LyricsStore.embedded(track);
  }

  private static embedded(track: Track): Lyrics | null {
    let file: fs.File | null = null;
    try {
      file = fs.openSync(track.data.path, fs.OpenMode.READ_ONLY);
      const text = readTags(Files.reader(file.fd), fs.statSync(file.fd).size).lyrics;
      return text.length > 0 ? Lyrics.parse(text, '音乐文件内嵌') : null;
    } catch (_) {
      return null;
    } finally {
      Files.close(file);
    }
  }

  /** Online, for songs without lyrics; remembers misses for a week so it doesn't ask on every play. */
  static async online(track: Track): Promise<Lyrics | null> {
    const miss = LyricsStore.path(track.id, '.none');
    if (!Prefs.autoLyrics || Date.now() - Number(Files.readText(miss) || 0) < WEEK) {
      return null;
    }
    try {
      const found = await MusicServices.autoLyrics(track.title, track.artist, track.album, track.duration / 1000);
      if (!Prefs.autoLyrics || Files.exists(LyricsStore.path(track.id, '.json'))) {
        return LyricsStore.local(track);
      }
      if (found !== null) {
        LyricsStore.keep(track.id, found);
      } else {
        Files.writeText(miss, '' + Date.now());
      }
      return found;
    } catch (_) {
      return null;
    }
  }

  static async retry(track: Track): Promise<Lyrics | null> {
    try {
      return await MusicServices.autoLyrics(track.title, track.artist, track.album, track.duration / 1000);
    } catch (_) {
      return null;
    }
  }

  static keep(id: string, lyrics: Lyrics): void {
    try {
      const saved: SavedLyrics = { source: lyrics.source, lrc: lyrics.toLrc() };
      Files.writeText(LyricsStore.path(id, '.json'), JSON.stringify(saved));
      Files.remove(LyricsStore.path(id, '.none'));
    } catch (_) {
      // Shown now, looked up again next time.
    }
  }

  /** How much later (or, below zero, earlier) this song's lyrics are shown, in seconds. */
  static offset(id: string): number {
    return Number(Files.readText(LyricsStore.path(id, '.offset')) || 0) || 0;
  }

  static setOffset(id: string, value: number): void {
    try {
      if (value === 0) {
        Files.remove(LyricsStore.path(id, '.offset'));
      } else {
        Files.writeText(LyricsStore.path(id, '.offset'), '' + value);
      }
    } catch (_) {
      // Holds until the app closes.
    }
  }

  /** Forget lyrics kept for this song (so the .lrc or a new search is used again). */
  static forget(id: string): void {
    Files.remove(LyricsStore.path(id, '.json'));
    Files.remove(LyricsStore.path(id, '.none'));
    LyricsStore.setOffset(id, 0);
  }
}
