import { discFocus, nearestAlbum } from '../core/CoverMotion';
import { displaySync } from '@kit.ArkGraphics2D';
import { AnimatorResult } from '@kit.ArkUI';
import { clock } from '../core/Lyrics';
import { Album, Track } from '../library/Models';
import { Playback } from '../playback/Playback';
import { Prefs } from '../Prefs';
import { tap } from '../Haptics';
import { AlbumRow, Cover, EmptyNote, Glyph, Pill } from './Components';
import { LIST_END } from './Lists';
import { Palette, Ui } from './Theme';

/**
 * The album's disc, turning while the music plays. It has weight: it slows to a stop when the music pauses
 * and speeds up again when it plays. The light on it stays still, like on a real CD.
 */
@ComponentV2
export struct Disc {
  @Param path: string = '';
  @Param active: boolean = false;
  @Local angle: number = 0;
  private speed: number = 0;
  private last: number = 0;
  private frames: displaySync.DisplaySync | null = null;

  @Computed
  get turning(): boolean {
    return this.active && Playback.isPlaying;
  }

  @Monitor('turning')
  wake(): void {
    if (this.frames === null) {
      this.frames = displaySync.create();
      this.frames.setExpectedFrameRateRange({ expected: 60, min: 30, max: 120 });
      this.frames.on('frame', () => this.step());
    }
    this.last = Date.now();
    this.frames.start();
  }

  aboutToAppear(): void {
    if (this.turning) {
      this.wake();
    }
  }

  aboutToDisappear(): void {
    this.frames?.stop();
    this.frames = null;
  }

  private step(): void {
    const now = Date.now();
    const passed = Math.max(0, Math.min(0.1, (now - this.last) / 1000));
    this.last = now;
    const target = this.turning ? 1 : 0;
    const settle = Prefs.discInertia ? (target === 1 ? 0.45 : 0.7) : 0.001;
    this.speed += (target - this.speed) * (1 - Math.exp(-passed / settle));
    this.angle = (this.angle + passed * 40 * this.speed) % 360;
    if (target === 0 && this.speed < 0.01) {
      this.speed = 0;
      this.frames?.stop();
    }
  }

  build() {
    Stack() {
      Cover({ path: this.path, round: true }).width('100%').rotate({ angle: this.angle })
      Circle().width('100%').height('100%').fillOpacity(0)
        .sweepGradient({
          center: ['50%', '50%'],
          colors: [['#00FFFFFF', 0], ['#3300FFFF', 0.12], ['#00FFFFFF', 0.25], ['#29FF80C0', 0.38], ['#00FFFFFF', 0.5],
            ['#24FFFF66', 0.62], ['#00FFFFFF', 0.75], ['#2EFFFFFF', 0.88], ['#00FFFFFF', 1]]
        })
        .borderRadius('50%')
      Circle().width('34%').height('34%').fill('#3DFFFFFF').stroke('#61FFFFFF').strokeWidth(1)
      Circle().width('22%').height('22%').fillOpacity(0).stroke('#33FFFFFF').strokeWidth(1)
      Circle().width('10%').height('10%').fill(Palette.ground)
    }
    .width('100%')
    .aspectRatio(1)
    .borderRadius('50%')
    .shadow({ radius: 20, color: '#80000000', offsetY: 8 })
  }
}

/** A cover with its back: the songs of the album, tap one to play from there. */
@ComponentV2
struct FlipCard {
  @Require @Param album: Album;
  @Param flipped: boolean = false;
  @Local turn: number = 0;
  @Local back: boolean = false;

  private revision: number = 0;

  aboutToAppear(): void {
    this.back = this.flipped;
  }

  aboutToDisappear(): void {
    this.revision++;
  }

  @Monitor('flipped')
  changed(): void {
    // Half a turn each: the side changes while the card stands on edge.
    const revision = ++this.revision;
    const target = this.flipped;
    if (target === this.back) {
      this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
        this.turn = 0;
      });
      return;
    }
    this.getUIContext().animateTo({
      duration: 260, curve: Curve.EaseIn, onFinish: () => {
        if (revision !== this.revision) {
          return;
        }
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
 * Albums as a row of covers turned toward the middle, as in the Mac app. Tapping the middle cover plays the album:
 * its disc slides out from behind the cover and turns. 「抽一张」 spins to a random album and plays it.
 */
@ComponentV2
export struct CoverFlow {
  @Require @Param albums: Album[];
  /** The album in the middle; between two albums while moving. */
  @Local place: number = 0;
  @Local flipped: string = '';
  @Local side: number = 240;
  private from: number = 0;
  private slide: AnimatorResult | undefined = undefined;

  aboutToAppear(): void {
    // Starts at the album that is playing.
    this.place = Math.max(0, this.albums.findIndex((a: Album) => a.id === Playback.current?.albumId));
  }

  aboutToDisappear(): void {
    this.stopSlide();
  }

  private stopSlide(): void {
    const old = this.slide;
    this.slide = undefined;
    old?.cancel();
  }

  @Monitor('albums')
  libraryChanged(): void {
    this.stopSlide();
    this.place = nearestAlbum(this.place, this.albums.length);
    this.flipped = '';
  }

  @Monitor('middle')
  passed(): void {
    tap();
  }

  @Computed
  get playingHere(): string {
    return Playback.current?.albumId ?? '';
  }

  private playMiddle(): void {
    const album = this.albums[this.middle];
    if (album.id === this.playingHere) {
      Playback.toggle();
    } else {
      Playback.play(album.tracks);
    }
  }

  private flip(): void {
    const id = this.albums[this.middle].id;
    this.flipped = this.flipped === id ? '' : id;
  }

  /** How far the disc looks out from behind its cover. */
  private out(item: Placed): number {
    return item.album.id === this.playingHere && this.flipped.length === 0 ? discFocus(this.place, item.index) : 0;
  }

  @Computed
  get middle(): number {
    return nearestAlbum(this.place, this.albums.length);
  }

  /** Only the covers near the middle exist. */
  @Computed
  get near(): Placed[] {
    const first = Math.max(0, this.middle - 4);
    return this.albums.slice(first, this.middle + 5).map((a: Album, i: number) => new Placed(a, first + i));
  }

  private glide(target: number, duration: number, done: () => void = () => {
  }): void {
    this.stopSlide();
    const start = this.place;
    const slide = this.getUIContext().createAnimator({
      duration: duration, easing: 'ease-out', delay: 0, fill: 'forwards', direction: 'normal', iterations: 1, begin: 0, end: 1
    });
    slide.onFrame = (progress: number) => {
      if (this.slide === slide) {
        this.place = start + (target - start) * progress;
      }
    };
    slide.onFinish = () => {
      if (this.slide !== slide) {
        return;
      }
      this.slide = undefined;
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
    this.flipped = '';
    this.glide(target, Math.min(2600, 1100 + Math.abs(target - this.middle) * 40), () => {
      if (this.albums[target].id !== this.playingHere || !Playback.isPlaying) {
        Playback.play(this.albums[target].tracks);
      }
    });
  }

  private touch(item: Placed): void {
    if (item.index !== this.middle) {
      this.flipped = '';
      this.glide(item.index, 320);
    } else if (this.flipped.length > 0) {
      this.flipped = '';
    } else {
      this.playMiddle();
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
            Stack() {
              if (item.index === this.middle) {
                Column() {
                  Disc({ path: item.album.art, active: item.album.id === this.playingHere })
                }
                .width('94%')
                .translate({ x: this.out(item) * this.side * 0.42 })
                .opacity(this.out(item))
                .animation({ duration: this.place === item.index ? 520 : 0, curve: Curve.EaseOut })
              }
              Column() {
                FlipCard({ album: item.album, flipped: this.flipped === item.album.id })
              }
              .translate({ x: -this.out(item) * this.side * 0.2 })
              .animation({ duration: this.place === item.index ? 520 : 0, curve: Curve.EaseOut })
            }
            .width(this.side)
            .rotate({ y: 1, angle: -50 * this.lean(item.index), perspective: 900 })
            .scale({ x: 1 - 0.16 * Math.abs(this.lean(item.index)), y: 1 - 0.16 * Math.abs(this.lean(item.index)) })
            .translate({ x: (item.index - this.place) * this.side * 0.42 + this.lean(item.index) * this.side * 0.24 })
            .opacity(Math.max(0, 1 - 0.28 * Math.abs(item.index - this.place)))
            .zIndex(100 - Math.round(Math.abs(item.index - this.place) * 10))
            .onClick(() => this.touch(item))
            .gesture(LongPressGesture().onAction(() => Ui.open('album', item.album.id)))
          }, (item: Placed) => item.index.toString() + ":" + item.album.id + item.album.art)
        }
        .width('100%')
        .height(this.side + 60)
        .clip(true)
        .gesture(
          PanGesture({ direction: PanDirection.Horizontal, distance: 6 })
            .onActionStart(() => {
              this.stopSlide();
              this.flipped = '';
              this.from = this.place;
            })
            .onActionUpdate((event: GestureEvent) => {
              this.place = Math.max(-0.4, Math.min(this.albums.length - 0.6, this.from - event.offsetX / (this.side * 0.6)));
            })
            .onActionEnd((event: GestureEvent) => {
              const target = Math.round(this.place - event.velocityX / 1400);
              this.glide(nearestAlbum(target, this.albums.length), 380);
            })
            .onActionCancel(() => {
              this.glide(this.middle, 220);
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
          Glyph({ icon: $r('app.media.ic_dice'), label: '抽一张唱片', iconSize: 22, tint: Palette.secondary, tapped: () => this.draw() })
          Pill({
            text: this.albums[this.middle].id === this.playingHere && Playback.isPlaying ? '暂停' : '播放',
            icon: this.albums[this.middle].id === this.playingHere && Playback.isPlaying ? $r('app.media.ic_pause') : $r('app.media.ic_play'),
            prominent: true, tapped: () => this.playMiddle()
          })
          Pill({ text: '查看专辑', tapped: () => Ui.open('album', this.albums[this.middle].id) })
          Glyph({ icon: $r('app.media.ic_flip'), label: this.flipped.length > 0 ? '翻回正面' : '翻到背面', iconSize: 22, tint: Palette.secondary, tapped: () => this.flip() })
        }
        // The line being sung, when the song is from this album.
        Text(this.albums[this.middle].id === this.playingHere ? Playback.line : '')
          .fontSize(16)
          .fontWeight(600)
          .fontColor('#EBF2F0ED')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .height(24)
          .margin({ top: 18 })
          .onClick(() => {
            Ui.immersive = true;
          })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ left: 0, right: 0, bottom: 90 })
      .onAreaChange((_: Area, now: Area) => {
        this.side = Math.min(Number(now.width) * 0.56, Number(now.height) * 0.42, 340);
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
