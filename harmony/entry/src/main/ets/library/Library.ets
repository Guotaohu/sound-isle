import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { UNKNOWN_ALBUM, UNKNOWN_ARTIST } from '../core/TextKeys';
import { MusicServices } from '../net/MusicServices';
import { App } from '../App';
import { Prefs } from '../Prefs';
import { Files } from './Files';
import { Album, Artist, Snapshot, stableId, Track, TrackData } from './Models';
import { AUDIO, CachedMeta, EXTRA, Scanner } from './Scanner';

interface LibraryFile {
  tracks: TrackData[];
  meta: Record<string, CachedMeta>;
}

interface ExtrasFile {
  favorites: string[];
  years: Record<string, number>;
  covers: Record<string, string>;
  photos: Record<string, string>;
}

function wait(ms: number): Promise<void> {
  return new Promise<void>((done: () => void) => {
    setTimeout(done, ms);
  });
}

/**
 * The music library. On HarmonyOS phones an app can't be given an arbitrary folder, but it can have one of its own
 * under 下载 (Download/<bundle name>), where people put their music with 文件管理 or a computer.
 */
@ObservedV2
class LibraryModel {
  @Trace snapshot: Snapshot = Snapshot.empty();
  @Trace favorites: Set<string> = new Set();
  @Trace loaded: boolean = false;
  /** How many audio files the running scan has looked at; -1 when no scan is running. */
  @Trace scanning: number = -1;
  /** Path of the music folder; "" before it has been created. */
  @Trace folder: string = '';
  @Trace importing: boolean = false;
  @Trace notice: string = '';

  private found: Track[] = [];
  private cache: Record<string, CachedMeta> = {};
  private years: Map<string, number> = new Map();
  /** Album or artist id → picture found online, or "" when none was found. */
  private covers: Map<string, string> = new Map();
  private photos: Map<string, string> = new Map();
  private scanner: Scanner | null = null;
  private busy: Set<string> = new Set();
  private listeners: (() => void)[] = [];

  private file(name: string): string {
    return App.context.filesDir + '/' + name;
  }

  init(): void {
    this.folder = Prefs.string('musicFolder', '');
    this.load();
    this.loaded = true;
    if (this.folder.length > 0) {
      this.rescan();
    }
  }

  onChange(run: () => void): void {
    this.listeners.push(run);
  }

  private publish(): void {
    this.snapshot = new Snapshot(this.found, this.years, this.covers, this.photos);
    this.listeners.forEach((run: () => void) => run());
  }

  // The music folder

  async createFolder(): Promise<boolean> {
    try {
      const options = new picker.DocumentSaveOptions();
      options.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
      const uris = await new picker.DocumentViewPicker(App.context).save(options);
      if (uris.length === 0) {
        return false;
      }
      this.folder = new fileUri.FileUri(uris[0]).path;
      Prefs.put('musicFolder', this.folder);
      await this.rescan();
      return true;
    } catch (_) {
      this.notice = '没能创建音乐文件夹，请再试一次。';
      return false;
    }
  }

  /** 下载/com.guotaohu.soundisle, the way 文件管理 shows it. */
  get folderName(): string {
    return '下载 / ' + this.folder.substring(this.folder.lastIndexOf('/') + 1);
  }

  /** Copies picked files into the music folder; the originals stay where they are. */
  async importFiles(): Promise<void> {
    if (this.importing || (this.folder.length === 0 && !await this.createFolder())) {
      return;
    }
    let uris: string[] = [];
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 500;
      options.fileSuffixFilters = ['音乐、歌词和封面|' + AUDIO.concat(EXTRA).map((e: string) => '.' + e).join(',')];
      uris = await new picker.DocumentViewPicker(App.context).select(options);
    } catch (_) {
      this.notice = '没能打开文件选择器。';
    }
    if (uris.length === 0) {
      return;
    }
    this.importing = true;
    let failed = 0;
    for (const uri of uris) {
      let source: fs.File | null = null;
      try {
        source = fs.openSync(uri, fs.OpenMode.READ_ONLY);
        const target = this.folder + '/' + new fileUri.FileUri(uri).name;
        if (Files.exists(target) && fs.statSync(target).size === fs.statSync(source.fd).size) {
          continue;
        }
        const temp = this.folder + '/.import.tmp';
        await fs.copyFile(source.fd, temp);
        fs.renameSync(temp, this.freeName(target));
      } catch (_) {
        failed += 1;
      } finally {
        Files.close(source);
      }
    }
    this.importing = false;
    if (failed > 0) {
      this.notice = failed + ' 个文件没能导入，请检查手机剩余空间。';
    }
    await this.rescan();
  }

  /** "song.mp3" → "song 2.mp3" when another file already has that name. */
  private freeName(path: string): string {
    const dot = path.lastIndexOf('.');
    let result = path;
    for (let i = 2; Files.exists(result); i++) {
      result = path.substring(0, dot) + ' ' + i + path.substring(dot);
    }
    return result;
  }

  async rescan(): Promise<void> {
    if (this.scanner !== null) {
      this.scanner.cancelled = true;
    }
    if (this.folder.length === 0) {
      return;
    }
    const scanner = new Scanner(this.cache, this.file('art'), (files: number) => {
      if (this.scanner === scanner) {
        this.scanning = files;
      }
    });
    this.scanner = scanner;
    this.scanning = 0;
    let songs: TrackData[] | null = null;
    try {
      songs = await scanner.scan([this.folder]);
    } catch (_) {
      this.notice = '读取音乐文件夹时出了问题。';
    }
    if (this.scanner !== scanner) {
      return;
    }
    this.scanner = null;
    this.scanning = -1;
    if (songs !== null) {
      this.cache = scanner.cache;
      this.found = songs.map((d: TrackData) => new Track(d));
      this.publish();
      const content: LibraryFile = { tracks: songs, meta: this.cache };
      this.write('library.json', JSON.stringify(content));
      this.findYears(false);
      this.findCovers(false);
      this.findPhotos();
    }
  }

  // Favourites

  toggleFavorite(id: string): void {
    if (this.favorites.has(id)) {
      this.favorites.delete(id);
    } else {
      this.favorites.add(id);
    }
    this.saveExtras();
  }

  // Found online, one at a time

  private async lookUp(name: string, run: () => Promise<boolean>): Promise<void> {
    if (this.busy.has(name)) {
      return;
    }
    this.busy.add(name);
    let changed = false;
    let count = 0;
    try {
      await wait(1500);
      while (await run()) {
        changed = true;
        count += 1;
        if (count % 10 === 0) {
          this.publish();
        }
        await wait(300);
      }
    } catch (_) {
      // Offline: try again next time.
    }
    this.busy.delete(name);
    if (changed) {
      this.publish();
      this.saveExtras();
    }
  }

  /** Albums whose files carry no year. */
  async findYears(retryMissing: boolean): Promise<void> {
    if (retryMissing) {
      this.years = this.kept(this.years, 0);
    }
    await this.lookUp('years', async (): Promise<boolean> => {
      const album = this.snapshot.albums.find((a: Album) => a.year === 0 && !this.years.has(a.id) && a.name !== UNKNOWN_ALBUM);
      if (!Prefs.albumYearsOnline || !album) {
        return false;
      }
      this.years.set(album.id, await MusicServices.albumYear(album.name, album.artist));
      return true;
    });
  }

  /** Albums without any cover. */
  async findCovers(retryMissing: boolean): Promise<void> {
    if (retryMissing) {
      this.covers = this.kept(this.covers, '');
    }
    await this.lookUp('covers', async (): Promise<boolean> => {
      const album = this.snapshot.albums.find((a: Album) => a.art.length === 0 && !this.covers.has(a.id) && a.name !== UNKNOWN_ALBUM);
      if (!Prefs.albumCoversOnline || !album) {
        return false;
      }
      this.covers.set(album.id, await this.picture(await MusicServices.albumCover(album.name, album.artist), 'covers', album.id, 1000));
      return true;
    });
  }

  /** Singers without a photo. */
  async findPhotos(): Promise<void> {
    await this.lookUp('photos', async (): Promise<boolean> => {
      const artist = this.snapshot.artists.find((a: Artist) => !a.hasPhoto && !this.photos.has(a.id) && a.name !== UNKNOWN_ARTIST);
      if (!Prefs.artistPhotosOnline || !artist) {
        return false;
      }
      this.photos.set(artist.id, await this.picture(await MusicServices.artistPhoto(artist.name), 'photos', artist.id, 600));
      return true;
    });
  }

  private async picture(address: string, folder: string, id: string, limit: number): Promise<string> {
    const data = address.length > 0 ? await MusicServices.download(address) : null;
    if (data === null) {
      return '';
    }
    Files.makeDir(this.file(folder));
    // A new name each time, so the screens don't keep showing an old picture.
    const path = this.file(folder) + '/' + stableId(id) + '-' + Date.now().toString(36) + '.jpg';
    return await Files.savePicture(data, path, limit) ? path : '';
  }

  private kept<T>(map: Map<string, T>, missing: T): Map<string, T> {
    const result: Map<string, T> = new Map();
    map.forEach((value: T, key: string) => {
      if (value !== missing) {
        result.set(key, value);
      }
    });
    return result;
  }

  /** 清除并重新获取: forget every singer photo and look again. */
  resetPhotos(): void {
    this.photos.forEach((path: string) => Files.remove(path));
    this.photos = new Map();
    this.publish();
    this.saveExtras();
    this.findPhotos();
  }

  // Disk

  private load(): void {
    try {
      const text = Files.readText(this.file('library.json'));
      if (text.length > 0) {
        const content = JSON.parse(text) as LibraryFile;
        this.found = content.tracks.map((d: TrackData) => new Track(d));
        this.cache = content.meta;
      }
      const more = Files.readText(this.file('extras.json'));
      if (more.length > 0) {
        const extras = JSON.parse(more) as ExtrasFile;
        this.favorites = new Set(extras.favorites);
        Object.keys(extras.years).forEach((k: string) => this.years.set(k, extras.years[k]));
        this.readPictures(extras.covers, this.covers);
        this.readPictures(extras.photos, this.photos);
      }
    } catch (_) {
      // A damaged file: the next scan writes a new one.
    }
    this.publish();
  }

  private readPictures(from: Record<string, string>, to: Map<string, string>): void {
    Object.keys(from).forEach((k: string) => {
      if (from[k].length === 0 || Files.exists(from[k])) {
        to.set(k, from[k]);
      }
    });
  }

  private saveExtras(): void {
    const content: ExtrasFile = { favorites: Array.from(this.favorites), years: {}, covers: {}, photos: {} };
    this.years.forEach((v: number, k: string) => {
      content.years[k] = v;
    });
    this.covers.forEach((v: string, k: string) => {
      content.covers[k] = v;
    });
    this.photos.forEach((v: string, k: string) => {
      content.photos[k] = v;
    });
    this.write('extras.json', JSON.stringify(content));
  }

  private write(name: string, text: string): void {
    try {
      Files.writeText(this.file(name), text);
    } catch (_) {
      this.notice = '没能保存音乐库，请检查手机剩余空间。';
    }
  }
}

export const Library = new LibraryModel();
