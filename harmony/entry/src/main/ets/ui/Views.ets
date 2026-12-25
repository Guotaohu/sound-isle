import { AnimatorResult } from '@kit.ArkUI';
import { clock } from '../core/Lyrics';
import { Album, Track } from '../library/Models';
import { Playback } from '../playback/Playback';
import { Prefs } from '../Prefs';
import { AlbumRow, Cover, EmptyNote, Pill } from './Components';
import { LIST_END } from './Lists';
import { Palette, Ui } from './Theme';

/** A cover with its back: the songs of the album, tap one to play from there. */
@ComponentV2
struct FlipCard {
  @Require @Param album: Album;
  @Param flipped: boolean = false;
  @Local turn: number = 0;
  @Local back: boolean = false;

  @Monitor('flipped')
  changed(): void {
    // Half a turn each: the side changes while the card stands on edge.
    const target = this.flipped;
    this.getUIContext().animateTo({
      duration: 260, curve: Curve.EaseIn, onFinish: () => {
        this.back = target;
        this.turn = target ? -90 : 90;
        this.getUIContext().animateTo({ duration: 300, curve: Curve.EaseOut }, () => {
          this.turn = 0;
        });
      }
    }, () => {
      this.turn = target ? 90 : -90;
    });
  }

  build() {
    Stack() {
      if (this.back) {
        Column() {
          Text(this.album.name)
            .fontSize(14)
            .fontWeight(600)
            .fontColor(Palette.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding({ left: 14, right: 14, top: 14, bottom: 6 })
          List() {
            ForEach(this.album.tracks, (track: Track, i: number) => {
              ListItem() {
                Row() {
                  Text('' + (track.data.track || i + 1)).fontSize(12).fontColor(Palette.tertiary).width(24)
                  Text(track.title)
                    .fontSize(13)
                    .fontWeight(Playback.current?.id === track.id ? 600 : FontWeight.Normal)
                    .fontColor(Palette.text)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  Text(clock(track.duration / 1000)).fontSize(12).fontColor(Palette.tertiary).margin({ left: 6 })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                .onClick(() => Playback.play(this.album.tracks, i))
              }
            }, (track: Track) => track.id)
          }
          .scrollBar(BarState.Off)
          .width('100%')
          .layoutWeight(1)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .height('100%')
        .borderRadius(12)
        .clip(true)
        .backgroundColor('#FF1B1917')
        .border({ width: 1, color: Palette.hairline })
      } else {
        Cover({ path: this.album.art, corner: 12 })
      }
    }
    .width('100%')
    .aspectRatio(1)
    .rotate({ y: 1, angle: this.turn, perspective: 900 })
  }
}

class Placed {
  readonly album: Album;
  readonly index: number;

  constructor(album: Album, index: number) {
    this.album = album;
    this.index = index;
  }
}

/**
 * Albums as a row of covers turned toward the middle. Tap the middle cover to turn it over and see its songs;
 * 「抽一张」 slides to a random album and lifts it out of the row.
 */
@ComponentV2
export struct CoverFlow {
  @Require @Param albums: Album[];
  /** The album in the middle; between two albums while moving. */
  @Local place: number = 0;
  @Local flipped: string = '';
  @Local lifted: string = '';
  @Local side: number = 240;
  private from: number = 0;
  private slide: AnimatorResult | undefined = undefined;

  aboutToDisappear(): void {
    this.slide?.cancel();
  }

  @Computed
  get middle(): number {
    return Math.max(0, Math.min(this.albums.length - 1, Math.round(this.place)));
  }

  /** Only the covers near the middle exist. */
  @Computed
  get near(): Placed[] {
    const first = Math.max(0, this.middle - 4);
    return this.albums.slice(first, this.middle + 5).map((a: Album, i: number) => new Placed(a, first + i));
  }

  private glide(target: number, duration: number, done: () => void = () => {
  }): void {
    this.slide?.cancel();
    const start = this.place;
    const slide = this.getUIContext().createAnimator({
      duration: duration, easing: 'ease-out', delay: 0, fill: 'forwards', direction: 'normal', iterations: 1, begin: 0, end: 1
    });
    slide.onFrame = (progress: number) => {
      this.place = start + (target - start) * progress;
    };
    slide.onFinish = () => {
      this.place = target;
      done();
    };
    this.slide = slide;
    slide.play();
  }

  private draw(): void {
    if (this.albums.length < 2) {
      return;
    }
    let target = this.middle;
    while (target === this.middle) {
      target = Math.floor(Math.random() * this.albums.length);
    }
    const id = this.albums[target].id;
    this.flipped = '';
    this.glide(target, 1100, () => {
      this.lifted = id;
      setTimeout(() => {
        this.lifted = '';
        if (Prefs.coverFlowFlip) {
          this.flipped = id;
        }
      }, 600);
    });
  }

  private tap(item: Placed): void {
    if (item.index !== this.middle) {
      this.flipped = '';
      this.glide(item.index, 320);
    } else if (Prefs.coverFlowFlip) {
      this.flipped = this.flipped === item.album.id ? '' : item.album.id;
    } else {
      Ui.open('album', item.album.id);
    }
  }

  /** -1 for the neighbour on the left, 1 for the one on the right. */
  private lean(index: number): number {
    return Math.max(-1, Math.min(1, index - this.place));
  }

  build() {
    if (this.albums.length === 0) {
      Column() {
        EmptyNote({ note: '还没有专辑' })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else {
      Column() {
        Stack() {
          ForEach(this.near, (item: Placed) => {
            Column() {
              FlipCard({ album: item.album, flipped: this.flipped === item.album.id })
            }
            .width(this.side)
            .rotate({ y: 1, angle: -50 * this.lean(item.index), perspective: 900 })
            .scale({ x: 1 - 0.16 * Math.abs(this.lean(item.index)), y: 1 - 0.16 * Math.abs(this.lean(item.index)) })
            .translate({ x: (item.index - this.place) * this.side * 0.42 + this.lean(item.index) * this.side * 0.24 })
            .offset({ y: this.lifted === item.album.id ? -26 : 0 })
            .animation({ duration: 360, curve: Curve.EaseOut })
            .opacity(Math.max(0, 1 - 0.28 * Math.abs(item.index - this.place)))
            .zIndex(100 - Math.round(Math.abs(item.index - this.place) * 10))
            .onClick(() => this.tap(item))
            .gesture(LongPressGesture().onAction(() => Ui.open('album', item.album.id)))
          }, (item: Placed) => item.album.id + item.album.art)
        }
        .width('100%')
        .height(this.side + 60)
        .clip(true)
        .gesture(
          PanGesture({ direction: PanDirection.Horizontal, distance: 6 })
            .onActionStart(() => {
              this.slide?.cancel();
              this.flipped = '';
              this.from = this.place;
            })
            .onActionUpdate((event: GestureEvent) => {
              this.place = Math.max(-0.4, Math.min(this.albums.length - 0.6, this.from - event.offsetX / (this.side * 0.6)));
            })
            .onActionEnd((event: GestureEvent) => {
              const target = Math.round(this.place - event.velocityX / 1400);
              this.glide(Math.max(0, Math.min(this.albums.length - 1, target)), 380);
            })
        )

        Text(this.albums[this.middle].name)
          .fontSize(19)
          .fontWeight(600)
          .fontColor(Palette.text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.albums[this.middle].artist + (this.albums[this.middle].year > 0 ? ' · ' + this.albums[this.middle].year : ''))
          .fontSize(14)
          .fontColor(Palette.secondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 2, bottom: 18 })
        Row({ space: 12 }) {
          Pill({ text: '播放', icon: $r('app.media.ic_play'), prominent: true, tapped: () => Playback.play(this.albums[this.middle].tracks) })
          Pill({ text: '抽一张', icon: $r('app.media.ic_dice'), tapped: () => this.draw() })
        }
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ left: 0, right: 0, bottom: 90 })
      .onAreaChange((_: Area, now: Area) => {
        this.side = Math.min(Number(now.width) * 0.64, 320);
      })
    }
  }
}

class Year {
  readonly year: number;
  readonly albums: Album[] = [];

  constructor(year: number) {
    this.year = year;
  }
}

class Decade {
  readonly title: string;
  readonly years: Year[] = [];

  constructor(title: string) {
    this.title = title;
  }
}

/** Albums along the years, grouped by decade; albums without a year come last. */
@ComponentV2
export struct Timeline {
  @Require @Param albums: Album[];

  @Computed
  get decades(): Decade[] {
    const sorted = this.albums.slice().sort((a: Album, b: Album) => (a.year || 9999) - (b.year || 9999));
    const result: Decade[] = [];
    for (const album of sorted) {
      const title = album.year > 0 ? Math.floor(album.year / 10) * 10 + ' 年代' : '年份未知';
      if (result.length === 0 || result[result.length - 1].title !== title) {
        result.push(new Decade(title));
      }
      const years = result[result.length - 1].years;
      if (years.length === 0 || years[years.length - 1].year !== album.year) {
        years.push(new Year(album.year));
      }
      years[years.length - 1].albums.push(album);
    }
    return result;
  }

  @Builder
  header(title: string) {
    Text(title)
      .fontSize(22)
      .fontWeight(FontWeight.Bold)
      .fontColor(Palette.text)
      .width('100%')
      .padding({ left: 20, top: 14, bottom: 8 })
      .backgroundColor('#F0121110')
  }

  build() {
    if (this.albums.length === 0) {
      Column() {
        EmptyNote({ note: '还没有专辑' })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else {
      List() {
        ForEach(this.decades, (decade: Decade) => {
          ListItemGroup({ header: this.header(decade.title) }) {
            ForEach(decade.years, (year: Year) => {
              ListItem() {
                Stack({ alignContent: Alignment.TopStart }) {
                  Divider().vertical(true).color(Palette.hairline).strokeWidth(1).height('100%').margin({ left: 34 })
                  Circle().width(9).height(9).fill('#CCF0F0F0').margin({ left: 30, top: 12 })
                  Column({ space: 8 }) {
                    Text(year.year > 0 ? '' + year.year : '').fontSize(13).fontWeight(600).fontColor(Palette.secondary)
                    AlbumRow({ albums: year.albums, tile: 118, inset: 0 })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .padding({ left: 68, top: 8, bottom: 8 })
                }
                .width('100%')
                .height(218)
              }
            }, (year: Year) => year.year + ':' + year.albums.map((a: Album) => a.id + a.art).join())
          }
        }, (decade: Decade) => decade.title + decade.years.map((y: Year) => y.year + ':' + y.albums.map((a: Album) => a.id + a.art).join()).join())
      }
      .sticky(StickyStyle.Header)
      .scrollBar(BarState.Off)
      .contentEndOffset(LIST_END)
      .width('100%')
      .height('100%')
    }
  }
}
