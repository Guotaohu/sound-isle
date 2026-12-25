import { fileUri } from '@kit.CoreFileKit';
import { clock } from '../core/Lyrics';
import { Library } from '../library/Library';
import { Album, Track } from '../library/Models';
import { shareSong } from '../library/Share';
import { Playback } from '../playback/Playback';
import { Palette, Ui } from './Theme';

/** Feeds long lists to LazyForEach; the whole list is replaced at once. */
export class ListSource<T> implements IDataSource {
  private items: T[] = [];
  private listeners: DataChangeListener[] = [];

  set(items: T[]): void {
    this.items = items;
    this.listeners.forEach((l: DataChangeListener) => l.onDataReloaded());
  }

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (!this.listeners.includes(listener)) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    this.listeners = this.listeners.filter((l: DataChangeListener) => l !== listener);
  }
}

/** An album cover, or a quiet placeholder with a note. */
@ComponentV2
export struct Cover {
  @Param path: string = '';
  @Param corner: number = 10;
  @Param round: boolean = false;

  build() {
    Stack() {
      Image(this.round ? $r('app.media.ic_person') : $r('app.media.ic_note'))
        .width('32%')
        .aspectRatio(1)
        .fillColor('#8CE8D6B5')
      if (this.path.length > 0) {
        Image(fileUri.getUriFromPath(this.path))
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .autoResize(true)
          .draggable(false)
      }
    }
    .width('100%')
    .aspectRatio(1)
    .clip(true)
    .borderRadius(this.round ? '50%' : this.corner)
    .linearGradient({ angle: 135, colors: [['#FF3A342C', 0], ['#FF1F1D1B', 1]] })
  }
}

/** A round icon button without a box around it; it shrinks a little while pressed. */
@ComponentV2
export struct Glyph {
  @Require @Param icon: Resource;
  @Param label: string = '';
  @Param iconSize: number = 24;
  @Param tint: string = Palette.text;
  @Param active: boolean = true;
  @Event tapped: () => void = () => {
  };

  build() {
    Stack() {
      Image(this.icon)
        .width(this.iconSize)
        .height(this.iconSize)
        .fillColor(this.tint)
        .opacity(this.active ? 1 : 0.3)
        .draggable(false)
    }
    .width(this.iconSize + 20)
    .height(this.iconSize + 20)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.86 })
    .accessibilityText(this.label)
    .accessibilityGroup(true)
    .onClick(() => {
      if (this.active) {
        this.tapped();
      }
    })
  }
}

/** Capsule buttons: soft white for the main action, faint glass for the rest. */
@ComponentV2
export struct Pill {
  @Require @Param text: string;
  @Param icon: Resource | undefined = undefined;
  @Param prominent: boolean = false;
  @Event tapped: () => void = () => {
  };

  build() {
    Row({ space: 6 }) {
      if (this.icon !== undefined) {
        Image(this.icon)
          .width(18)
          .height(18)
          .fillColor(this.prominent ? Palette.ink : Palette.text)
      }
      Text(this.text)
        .fontSize(14)
        .fontWeight(600)
        .fontColor(this.prominent ? Palette.ink : Palette.text)
    }
    .padding({ left: 18, right: 18, top: 10, bottom: 10 })
    .borderRadius(24)
    .backgroundColor(this.prominent ? Palette.accent : Palette.glass)
    .border({ width: this.prominent ? 0 : 1, color: Palette.hairline })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onClick(() => this.tapped())
  }
}

/** 播放 and 随机播放 for a list of songs. */
@ComponentV2
export struct PlayButtons {
  @Require @Param songs: Track[];

  build() {
    Row({ space: 12 }) {
      Pill({ text: '播放', icon: $r('app.media.ic_play'), prominent: true, tapped: () => Playback.play(this.songs) })
      Pill({ text: '随机播放', icon: $r('app.media.ic_shuffle'), tapped: () => Playback.play(this.songs, 0, true) })
    }
  }
}

@ComponentV2
export struct SectionTitle {
  @Require @Param text: string;

  build() {
    Text(this.text)
      .fontSize(20)
      .fontWeight(FontWeight.Bold)
      .fontColor(Palette.text)
      .width('100%')
      .padding({ left: 20, right: 20, top: 12, bottom: 8 })
  }
}

@ComponentV2
export struct AlbumTile {
  @Require @Param album: Album;

  @Builder
  menu() {
    Menu() {
      MenuItem({ content: '播放专辑' }).onClick(() => Playback.play(this.album.tracks))
      MenuItem({ content: '下一首播放' }).onClick(() => Playback.playNext(this.album.tracks))
      MenuItem({ content: '添加到播放队列' }).onClick(() => Playback.addToQueue(this.album.tracks))
    }
  }

  build() {
    Column() {
      Cover({ path: this.album.art })
      Text(this.album.name)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.text)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 8 })
      Text(this.album.artist)
        .fontSize(13)
        .fontColor(Palette.secondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .bindContextMenu(this.menu(), ResponseType.LongPress)
    .onClick(() => Ui.open('album', this.album.id))
  }
}

/** Albums in one row that scrolls sideways. */
@ComponentV2
export struct AlbumRow {
  @Require @Param albums: Album[];
  @Param tile: number = 140;
  @Param inset: number = 20;

  build() {
    List({ space: 14 }) {
      ForEach(this.albums, (album: Album) => {
        ListItem() {
          AlbumTile({ album: album })
        }
        .width(this.tile)
      }, (album: Album) => album.id + album.art)
    }
    .listDirection(Axis.Horizontal)
    .scrollBar(BarState.Off)
    .contentStartOffset(this.inset)
    .contentEndOffset(20)
    .width('100%')
    .height(this.tile + 48)
  }
}

/** What can be done with one song, the same everywhere. */
@ComponentV2
export struct SongMenu {
  @Require @Param track: Track;

  build() {
    Menu() {
      MenuItem({ content: '下一首播放' }).onClick(() => Playback.playNext([this.track]))
      MenuItem({ content: '添加到播放队列' }).onClick(() => Playback.addToQueue([this.track]))
      MenuItem({ content: Library.favorites.has(this.track.id) ? '取消收藏' : '收藏' })
        .onClick(() => {
          Library.toggleFavorite(this.track.id);
          Playback.report();
        })
      MenuItem({ content: '前往专辑' }).onClick(() => Ui.open('album', this.track.albumId))
      MenuItem({ content: '前往歌手' }).onClick(() => Ui.open('artist', this.track.artistId))
      MenuItem({ content: '分享' })
        .onClick(() => {
          shareSong(this.track);
        })
      MenuItem({ content: '歌曲信息' })
        .onClick(() => {
          Ui.inspected = this.track;
        })
    }
  }
}

/** A song in a list. Tap plays; long-press opens the song's menu. */
@ComponentV2
export struct TrackRow {
  @Require @Param track: Track;
  @Param subtitle: string = '';
  /** The track number, in place of the small cover. */
  @Param number: string = '';
  @Event tapped: () => void = () => {
  };

  @Computed
  get playing(): boolean {
    return Playback.current?.id === this.track.id;
  }

  @Builder
  menu() {
    SongMenu({ track: this.track })
  }

  build() {
    Row({ space: 14 }) {
      if (this.number.length > 0) {
        Stack({ alignContent: Alignment.Start }) {
          if (this.playing) {
            Image($r('app.media.ic_bars')).width(18).height(18).fillColor(Palette.accent)
          } else {
            Text(this.number).fontSize(14).fontColor(Palette.tertiary)
          }
        }
        .width(28)
      } else {
        Cover({ path: this.track.art, corner: 6 }).width(46)
      }
      Column() {
        Text(this.track.title)
          .fontSize(16)
          .fontWeight(this.playing ? 600 : FontWeight.Normal)
          .fontColor(this.playing ? Palette.accent : Palette.text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(13)
            .fontColor(Palette.secondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      if (Library.favorites.has(this.track.id)) {
        Image($r('app.media.ic_heart_fill')).width(14).height(14).fillColor(Palette.secondary)
      }
      Text(clock(this.track.duration / 1000)).fontSize(13).fontColor(Palette.tertiary)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 8 })
    .bindContextMenu(this.menu(), ResponseType.LongPress)
    .onClick(() => this.tapped())
  }
}

@ComponentV2
export struct EmptyNote {
  @Param title: string = '';
  @Param note: string = '';

  build() {
    Column({ space: 8 }) {
      if (this.title.length > 0) {
        Text(this.title).fontSize(18).fontWeight(600).fontColor(Palette.text)
      }
      Text(this.note).fontSize(14).lineHeight(21).fontColor(Palette.secondary).textAlign(TextAlign.Center)
    }
    .padding(32)
  }
}
