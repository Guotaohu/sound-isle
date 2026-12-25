import { SearchKey, TextKeys } from '../core/TextKeys';

/** What is kept on disk about one song. Zero and "" mean "not known". */
export interface TrackData {
  id: string;
  path: string;
  file: string;
  title: string;
  artist: string;
  album: string;
  albumArtist: string;
  duration: number;
  track: number;
  disc: number;
  year: string;
  genre: string;
  format: string;
  codec: string;
  sampleRate: number;
  channels: number;
  bits: number;
  bitRate: number;
  /** Record company. */
  label: string;
  art: string;
  lrc: string;
  /** A song inside a whole-album file (CUE sheet): where it sits in that file, in ms. start is -1 for ordinary files. */
  start: number;
  end: number;
}

export function copyData(d: TrackData): TrackData {
  return JSON.parse(JSON.stringify(d)) as TrackData;
}

/** A short name for a file or an album that stays the same across rescans, so favourites stay with the song. */
export function stableId(value: string): string {
  let a = 0xdeadbeef;
  let b = 0x41c6ce57;
  for (let i = 0; i < value.length; i++) {
    const c = value.charCodeAt(i);
    a = Math.imul(a ^ c, 2654435761);
    b = Math.imul(b ^ c, 1597334677);
  }
  a = Math.imul(a ^ (a >>> 16), 2246822507) ^ Math.imul(b ^ (b >>> 13), 3266489909);
  b = Math.imul(b ^ (b >>> 16), 2246822507) ^ Math.imul(a ^ (a >>> 13), 3266489909);
  return (a >>> 0).toString(16).padStart(8, '0') + (b >>> 0).toString(16).padStart(8, '0');
}

export class Track {
  readonly data: TrackData;
  /** Traditional and simplified spellings are the same singer and the same album. */
  readonly albumId: string;
  readonly artistId: string;
  private key: SearchKey | null = null;
  private sort: string | null = null;

  constructor(data: TrackData) {
    this.data = data;
    this.albumId = TextKeys.identity(data.albumArtist) + '\u001F' + TextKeys.identity(data.album);
    this.artistId = TextKeys.identity(data.artist);
  }

  get id(): string {
    return this.data.id;
  }

  get title(): string {
    return this.data.title;
  }

  get artist(): string {
    return this.data.artist;
  }

  get album(): string {
    return this.data.album;
  }

  get art(): string {
    return this.data.art;
  }

  get duration(): number {
    return this.data.duration;
  }

  /** Formats the system's player can't open; they are decoded first. */
  get needsDecoding(): boolean {
    return ['APE', 'WMA', 'ASF', 'WV', 'AIFF', 'AIF', 'AIFC', 'CAF'].includes(this.data.format);
  }

  get isCuePart(): boolean {
    return this.data.start >= 0;
  }

  /** Where the song begins in its file. */
  get start(): number {
    return Math.max(0, this.data.start);
  }

  get searchKey(): SearchKey {
    if (this.key === null) {
      const d = this.data;
      this.key = new SearchKey([d.title, d.artist, d.album, d.albumArtist], d.file + ' ' + d.format);
    }
    return this.key;
  }

  get titleSort(): string {
    if (this.sort === null) {
      this.sort = TextKeys.sortKey(this.data.title);
    }
    return this.sort;
  }

  withArt(art: string): Track {
    const d = copyData(this.data);
    d.art = art;
    return new Track(d);
  }
}

/** The spelling most songs use; the first one on a tie. */
function mostCommon(values: string[]): string {
  const counts: Map<string, number> = new Map();
  let best = values[0] ?? '';
  for (const value of values) {
    counts.set(value, (counts.get(value) ?? 0) + 1);
  }
  counts.forEach((count: number, value: string) => {
    if (count > (counts.get(best) ?? 0)) {
      best = value;
    }
  });
  return best;
}

export function compareText(a: string, b: string): number {
  return a < b ? -1 : (a > b ? 1 : 0);
}

function firstArt(tracks: Track[]): string {
  return tracks.find((t: Track) => t.art.length > 0)?.art ?? '';
}

export class Album {
  readonly id: string;
  readonly tracks: Track[];
  readonly name: string;
  readonly artist: string;
  readonly art: string;
  /** The year from the files; otherwise the one found online; 0 when unknown. */
  readonly year: number;
  readonly duration: number;
  readonly sortKey: string;
  readonly searchKey: SearchKey;

  constructor(id: string, tracks: Track[], onlineYear: number) {
    this.id = id;
    // Play order: disc, then track number, then place in the file, then name.
    this.tracks = tracks.slice().sort((a: Track, b: Track) => {
      return (a.data.disc || 1) - (b.data.disc || 1) || (a.data.track || 9999) - (b.data.track || 9999) ||
        a.start - b.start || compareText(a.titleSort, b.titleSort);
    });
    this.name = mostCommon(tracks.map((t: Track) => t.album));
    this.artist = mostCommon(tracks.map((t: Track) => t.data.albumArtist));
    this.art = firstArt(this.tracks);
    let year = 0;
    let duration = 0;
    for (const t of this.tracks) {
      const match = year === 0 ? t.data.year.match(/1[89]\d\d|20\d\d/) : null;
      if (match) {
        year = Number(match[0]);
      }
      duration += t.duration;
    }
    this.year = year || onlineYear;
    this.duration = duration;
    this.sortKey = TextKeys.sortKey(this.name);
    this.searchKey = new SearchKey([this.name, this.artist], '');
  }
}

export class Artist {
  readonly id: string;
  readonly tracks: Track[];
  readonly name: string;
  /** A photo of the singer found online; otherwise one of their covers. */
  readonly art: string;
  readonly hasPhoto: boolean;
  readonly albumCount: number;
  readonly sortKey: string;
  readonly searchKey: SearchKey;

  constructor(id: string, tracks: Track[], photo: string) {
    this.id = id;
    this.tracks = tracks.slice().sort((a: Track, b: Track) => compareText(a.titleSort, b.titleSort));
    this.name = mostCommon(tracks.map((t: Track) => t.artist));
    this.art = photo || firstArt(tracks);
    this.hasPhoto = photo.length > 0;
    this.albumCount = new Set(tracks.map((t: Track) => t.albumId)).size;
    this.sortKey = TextKeys.sortKey(this.name);
    this.searchKey = new SearchKey([this.name], '');
  }
}

/** Everything the screens show, worked out once whenever the songs change. */
export class Snapshot {
  readonly tracks: Track[];
  readonly byId: Map<string, Track> = new Map();
  readonly albums: Album[] = [];
  readonly albumById: Map<string, Album> = new Map();
  readonly artists: Artist[] = [];
  readonly artistById: Map<string, Artist> = new Map();
  readonly songs: Track[];

  constructor(found: Track[], years: Map<string, number>, covers: Map<string, string>, photos: Map<string, string>) {
    // Songs whose album has no cover of its own get the one found online.
    this.tracks = found.map((t: Track) => {
      const cover = t.art.length === 0 ? (covers.get(t.albumId) ?? '') : '';
      return cover.length > 0 ? t.withArt(cover) : t;
    });
    const albums: Map<string, Track[]> = new Map();
    const artists: Map<string, Track[]> = new Map();
    for (const t of this.tracks) {
      this.byId.set(t.id, t);
      group(albums, t.albumId, t);
      group(artists, t.artistId, t);
    }
    albums.forEach((songs: Track[], id: string) => {
      const album = new Album(id, songs, years.get(id) ?? 0);
      this.albums.push(album);
      this.albumById.set(id, album);
    });
    artists.forEach((songs: Track[], id: string) => {
      const artist = new Artist(id, songs, photos.get(id) ?? '');
      this.artists.push(artist);
      this.artistById.set(id, artist);
    });
    this.albums.sort((a: Album, b: Album) => compareText(a.sortKey, b.sortKey));
    this.artists.sort((a: Artist, b: Artist) => compareText(a.sortKey, b.sortKey));
    this.songs = this.tracks.slice().sort((a: Track, b: Track) => compareText(a.titleSort, b.titleSort));
  }

  static empty(): Snapshot {
    return new Snapshot([], new Map(), new Map(), new Map());
  }
}

function group(map: Map<string, Track[]>, key: string, track: Track): void {
  const list = map.get(key);
  if (list === undefined) {
    map.set(key, [track]);
  } else {
    list.push(track);
  }
}
