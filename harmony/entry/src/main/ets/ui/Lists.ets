import { SearchQuery } from '../core/TextKeys';
import { Library } from '../library/Library';
import { Album, Artist, Snapshot, Track } from '../library/Models';
import { Playback } from '../playback/Playback';
import { AlbumRow, AlbumTile, Cover, EmptyNote, Glyph, ListSource, PlayButtons, SectionTitle, TrackRow } from './Components';
import { ProfileCard } from './Sheets';
import { Palette, Ui } from './Theme';

/** Room at the end of every list, so the mini player never covers the last row. */
export const LIST_END = 130;

@ComponentV2
export struct AlbumGrid {
  @Require @Param albums: Album[];
  @Local columns: number = 2;
  private source: ListSource<Album> = new ListSource<Album>();

  @Monitor('albums')
  changed(): void {
    this.source.set(this.albums);
  }

  aboutToAppear(): void {
    this.source.set(this.albums);
  }

  @Builder
  footer() {
    Column().height(LIST_END)
  }

  build() {
    WaterFlow({ footer: this.footer }) {
      LazyForEach(this.source, (album: Album) => {
        FlowItem() {
          AlbumTile({ album: album })
        }
        .width('100%')
      }, (album: Album) => album.id + album.art)
    }
    .columnsTemplate('1fr '.repeat(this.columns).trim())
    .columnsGap(14)
    .rowsGap(18)
    .cachedCount(6)
    .scrollBar(BarState.Off)
    .padding({ left: 16, right: 16 })
    .width('100%')
    .height('100%')
    .onAreaChange((_: Area, now: Area) => {
      this.columns = Math.max(2, Math.floor(Number(now.width) / 180));
    })
  }
}

@ComponentV2
export struct ArtistRow {
  @Require @Param artist: Artist;

  build() {
    Row({ space: 14 }) {
      Cover({ path: this.artist.art, round: true }).width(52)
      Column() {
        Text(this.artist.name)
          .fontSize(16)
          .fontColor(Palette.text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.artist.albumCount + ' 张专辑 · ' + this.artist.tracks.length + ' 首').fontSize(13).fontColor(Palette.secondary)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 8 })
    .onClick(() => Ui.open('artist', this.artist.id))
  }
}

@ComponentV2
export struct ArtistList {
  @Require @Param artists: Artist[];
  private source: ListSource<Artist> = new ListSource<Artist>();

  @Monitor('artists')
  changed(): void {
    this.source.set(this.artists);
  }

  aboutToAppear(): void {
    this.source.set(this.artists);
  }

  build() {
    List() {
      LazyForEach(this.source, (artist: Artist) => {
        ListItem() {
          ArtistRow({ artist: artist })
        }
      }, (artist: Artist) => artist.id + artist.art + artist.tracks.length)
    }
    .cachedCount(6)
    .scrollBar(BarState.Off)
    .contentEndOffset(LIST_END)
    .width('100%')
    .height('100%')
  }
}

@ComponentV2
export struct SongList {
  @Require @Param songs: Track[];
  @Param emptyText: string = '还没有歌曲';
  private source: ListSource<Track> = new ListSource<Track>();

  @Monitor('songs')
  changed(): void {
    this.source.set(this.songs);
  }

  aboutToAppear(): void {
    this.source.set(this.songs);
  }

  build() {
    if (this.songs.length === 0) {
      Column() {
        EmptyNote({ note: this.emptyText })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else {
      List() {
        ListItem() {
          Row() {
            PlayButtons({ songs: this.songs })
          }
          .width('100%')
          .padding({ left: 20, right: 20, top: 8, bottom: 8 })
        }
        LazyForEach(this.source, (track: Track, i: number) => {
          ListItem() {
            TrackRow({ track: track, subtitle: track.artist + ' · ' + track.album, tapped: () => Playback.play(this.songs, i) })
          }
        }, (track: Track, i: number) => i + track.id + track.art)
      }
      .cachedCount(8)
      .scrollBar(BarState.Off)
      .contentEndOffset(LIST_END)
      .width('100%')
      .height('100%')
    }
  }
}

/** The bar with 返回 at the top of a page. */
@ComponentV2
export struct BackBar {
  @Param title: string = '';

  build() {
    Row() {
      Glyph({ icon: $r('app.media.ic_back'), label: '返回', tapped: () => {
        Ui.pages.pop();
      } })
      Text(this.title).fontSize(17).fontWeight(600).fontColor(Palette.text)
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: Ui.top + 4, bottom: 4 })
  }
}

class AlbumLine {
  readonly disc: string;
  readonly track: Track;
  readonly index: number;

  constructor(disc: string, track: Track, index: number) {
    this.disc = disc;
    this.track = track;
    this.index = index;
  }
}

@ComponentV2
export struct AlbumPage {
  @Require @Param albumId: string;

  @Computed
  get album(): Album | undefined {
    return Library.snapshot.albumById.get(this.albumId);
  }

  /** The songs, each first one of a disc with the disc's title above it (when there are several). */
  private lines(album: Album): AlbumLine[] {
    const discs = new Set(album.tracks.map((t: Track) => t.data.disc || 1));
    let last = 0;
    return album.tracks.map((t: Track, i: number) => {
      const disc = t.data.disc || 1;
      const title = discs.size > 1 && disc !== last ? '第 ' + disc + ' 张碟' : '';
      last = disc;
      return new AlbumLine(title, t, i);
    });
  }

  private facts(album: Album): string {
    const genre = album.tracks.find((t: Track) => t.data.genre.length > 0)?.data.genre ?? '';
    const label = album.tracks.find((t: Track) => t.data.label.length > 0)?.data.label ?? '';
    return [genre, label].filter((s: string) => s.length > 0).join(' · ');
  }

  private about(album: Album): string {
    const minutes = Math.max(1, Math.floor(album.duration / 60000));
    return (album.year > 0 ? album.year + ' · ' : '') + album.tracks.length + ' 首 · ' + minutes + ' 分钟';
  }

  build() {
    Column() {
      BackBar()
      if (this.album !== undefined) {
        List() {
          ListItem() {
            Column() {
              Cover({ path: this.album.art, corner: 14 }).width('66%')
              Text(this.album.name)
                .fontSize(22)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.text)
                .textAlign(TextAlign.Center)
                .margin({ top: 18 })
              Text(this.album.artist)
                .fontSize(17)
                .fontColor(Palette.secondary)
                .textAlign(TextAlign.Center)
                .onClick(() => Ui.open('artist', this.album!.tracks[0].artistId))
              Text(this.about(this.album)).fontSize(13).fontColor(Palette.tertiary).margin({ top: 4, bottom: 16 })
              PlayButtons({ songs: this.album.tracks })
              Column() {
                ProfileCard({ key1: 'album:' + this.albumId, kind: '专辑', term: this.album.name + ' ' + this.album.artist, facts: this.facts(this.album) })
              }
              .margin({ top: 18 })
            }
            .width('100%')
            .padding({ left: 24, right: 24, bottom: 14 })
          }
          ForEach(this.lines(this.album), (line: AlbumLine) => {
            ListItem() {
              Column() {
                if (line.disc.length > 0) {
                  Text(line.disc)
                    .fontSize(13)
                    .fontWeight(600)
                    .fontColor(Palette.tertiary)
                    .width('100%')
                    .padding({ left: 20, top: 14, bottom: 4 })
                }
                TrackRow({
                  track: line.track, number: '' + (line.track.data.track || line.index + 1),
                  subtitle: line.track.artist === this.album!.artist ? '' : line.track.artist,
                  tapped: () => Playback.play(this.album!.tracks, line.index)
                })
              }
            }
          }, (line: AlbumLine) => line.index + line.disc + line.track.id)
        }
        .scrollBar(BarState.Off)
        .contentEndOffset(LIST_END)
        .width('100%')
        .layoutWeight(1)
      } else {
        EmptyNote({ note: '这张专辑已不在音乐库里' })
      }
    }
    .width('100%')
    .height('100%')
  }
}

@ComponentV2
export struct ArtistPage {
  @Require @Param artistId: string;

  @Computed
  get artist(): Artist | undefined {
    return Library.snapshot.artistById.get(this.artistId);
  }

  @Computed
  get albums(): Album[] {
    const ids = new Set(this.artist?.tracks.map((t: Track) => t.albumId) ?? []);
    const found = Library.snapshot.albums.filter((a: Album) => ids.has(a.id));
    return found.sort((a: Album, b: Album) => (a.year || 9999) - (b.year || 9999));
  }

  build() {
    Column() {
      BackBar()
      if (this.artist !== undefined) {
        List() {
          ListItem() {
            Column({ space: 14 }) {
              Row({ space: 16 }) {
                Cover({ path: this.artist.art, round: true }).width(84)
                Column() {
                  Text(this.artist.name).fontSize(26).fontWeight(FontWeight.Bold).fontColor(Palette.text)
                  Text(this.albums.length + ' 张专辑 · ' + this.artist.tracks.length + ' 首').fontSize(14).fontColor(Palette.secondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
              }
              PlayButtons({ songs: this.artist.tracks })
              ProfileCard({ key1: 'artist:' + this.artistId, kind: '歌手', term: this.artist.name })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding({ left: 20, right: 20, top: 8, bottom: 8 })
          }
          ListItem() {
            Column() {
              SectionTitle({ text: '专辑' })
              AlbumRow({ albums: this.albums })
              SectionTitle({ text: '歌曲' })
            }
          }
          ForEach(this.artist.tracks, (track: Track, i: number) => {
            ListItem() {
              TrackRow({ track: track, subtitle: track.album, tapped: () => Playback.play(this.artist!.tracks, i) })
            }
          }, (track: Track) => track.id + track.art)
        }
        .scrollBar(BarState.Off)
        .contentEndOffset(LIST_END)
        .width('100%')
        .layoutWeight(1)
      } else {
        EmptyNote({ note: '这位歌手已不在音乐库里' })
      }
    }
    .width('100%')
    .height('100%')
  }
}

/** Search across songs, albums and singers: either script, pinyin ("chenyixun") or initials ("cyx"). */
@ComponentV2
export struct SearchPage {
  @Local text: string = '';
  @Local songs: Track[] = [];
  @Local albums: Album[] = [];
  @Local artists: Artist[] = [];

  private search(text: string): void {
    this.text = text;
    const query = new SearchQuery(text);
    const all: Snapshot = query.isEmpty ? Snapshot.empty() : Library.snapshot;
    this.songs = all.songs.filter((t: Track) => t.searchKey.matches(query)).slice(0, 200);
    this.albums = all.albums.filter((a: Album) => a.searchKey.matches(query)).slice(0, 30);
    this.artists = all.artists.filter((a: Artist) => a.searchKey.matches(query)).slice(0, 20);
  }

  build() {
    Column() {
      Row() {
        Glyph({ icon: $r('app.media.ic_back'), label: '返回', tapped: () => {
          Ui.pages.pop();
        } })
        TextInput({ placeholder: '歌曲、专辑、歌手，也可以输入拼音' })
          .placeholderColor(Palette.tertiary)
          .fontColor(Palette.text)
          .fontSize(15)
          .caretColor(Palette.accent)
          .backgroundColor(Palette.glass)
          .borderRadius(12)
          .enterKeyType(EnterKeyType.Search)
          .cancelButton({ style: CancelButtonStyle.INPUT })
          .defaultFocus(true)
          .layoutWeight(1)
          .onChange((value: string) => this.search(value))
      }
      .width('100%')
      .padding({ left: 4, right: 16, top: Ui.top + 4, bottom: 4 })

      List() {
        if (this.artists.length > 0) {
          ListItem() {
            SectionTitle({ text: '歌手' })
          }
          ForEach(this.artists, (artist: Artist) => {
            ListItem() {
              ArtistRow({ artist: artist })
            }
          }, (artist: Artist) => 'artist' + artist.id)
        }
        if (this.albums.length > 0) {
          ListItem() {
            Column() {
              SectionTitle({ text: '专辑' })
              AlbumRow({ albums: this.albums, tile: 130 })
            }
          }
        }
        if (this.songs.length > 0) {
          ListItem() {
            SectionTitle({ text: '歌曲' })
          }
          ForEach(this.songs, (track: Track, i: number) => {
            ListItem() {
              TrackRow({ track: track, subtitle: track.artist + ' · ' + track.album, tapped: () => Playback.play(this.songs, i) })
            }
          }, (track: Track, i: number) => i + track.id)
        }
        if (this.text.trim().length > 0 && this.songs.length + this.albums.length + this.artists.length === 0) {
          ListItem() {
            Text('没有找到相关的音乐').fontColor(Palette.tertiary).padding(24)
          }
        }
      }
      .scrollBar(BarState.Off)
      .contentEndOffset(LIST_END)
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
  }
}
