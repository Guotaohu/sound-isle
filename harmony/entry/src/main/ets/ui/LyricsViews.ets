import { picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { window } from '@kit.ArkUI';
import { App } from '../App';
import { decodeText } from '../core/CueSheet';
import { clock, LyricLine, Lyrics } from '../core/Lyrics';
import { Files } from '../library/Files';
import { UNKNOWN_ARTIST } from '../core/TextKeys';
import { LyricCandidate, MusicServices } from '../net/MusicServices';
import { LyricsStatus, Playback } from '../playback/Playback';
import { Prefs } from '../Prefs';
import { Cover, Glyph, Pill } from './Components';
import { ProgressBar, Transport } from './Controls';
import { TimingButtons } from './Sheets';
import { CoverLooks, Palette, Ui } from './Theme';

/**
 * The background of 正在播放 and 沉浸歌词: soft colour fields from the cover on a dark ground. When flowing, the
 * fields drift slowly; when paused, the picture sinks: darker and paler.
 */
@ComponentV2
export struct CoverBackground {
  @Param flowing: boolean = false;
  @Local ground: string = CoverLooks.neutral.ground;
  @Local wash: image.PixelMap | null = null;
  @Local phase: number = 0;
  @Local diagonal: number = 1000;
  private timer: number = -1;

  @Computed
  get art(): string {
    return Prefs.coverTint ? (Playback.current?.art ?? '') : '';
  }

  @Computed
  get sunk(): boolean {
    return Prefs.pauseDim && !Playback.isPlaying;
  }

  @Computed
  get moving(): boolean {
    return this.flowing && Prefs.flowingBackground;
  }

  @Monitor('art')
  async look(): Promise<void> {
    const art = this.art;
    const look = await CoverLooks.load(art);
    if (art === this.art) {
      this.ground = look.ground;
      this.wash = look.wash;
    }
  }

  @Monitor('moving')
  drift(): void {
    clearInterval(this.timer);
    if (this.moving) {
      // One step a second, each spread over a second by the animation: smooth, and hardly any work.
      this.timer = setInterval(() => {
        this.phase += this.sunk ? 0.25 : 1;
      }, 1000);
    }
  }

  aboutToAppear(): void {
    this.look();
    this.drift();
  }

  aboutToDisappear(): void {
    clearInterval(this.timer);
  }

  build() {
    Stack() {
      if (this.wash !== null) {
        // Each layer is wider than the screen's diagonal, so however it turns no edge shows.
        Image(this.wash)
          .width(this.diagonal)
          .height(this.diagonal)
          .objectFit(ImageFit.Fill)
          .interpolation(ImageInterpolation.High)
          .rotate({ angle: this.phase * 1.2 })
          .animation({ duration: 1000, curve: Curve.Linear })
          .opacity(0.6)
          .saturate(this.sunk ? 0.55 : 1)
          .animation({ duration: 1400, curve: Curve.EaseInOut })
          .transition(TransitionEffect.OPACITY.animation({ duration: 900 }))
        Image(this.wash)
          .width(this.diagonal)
          .height(this.diagonal)
          .objectFit(ImageFit.Fill)
          .interpolation(ImageInterpolation.High)
          .scale({ x: -1 })
          .rotate({ angle: 140 - this.phase * 0.9 })
          .animation({ duration: 1000, curve: Curve.Linear })
          .opacity(0.35)
          .saturate(this.sunk ? 0.55 : 1)
          .animation({ duration: 1400, curve: Curve.EaseInOut })
          .transition(TransitionEffect.OPACITY.animation({ duration: 900 }))
      }
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.sunk ? '#B3000000' : '#80000000')
        .animation({ duration: 1400, curve: Curve.EaseInOut })
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .backgroundColor(this.ground)
    .animation({ duration: 900 })
    .hitTestBehavior(HitTestMode.None)
    .onAreaChange((_: Area, now: Area) => {
      const w = Number(now.width);
      const h = Number(now.height);
      this.diagonal = Math.sqrt(w * w + h * h) * 1.1;
    })
  }
}

/** Synced lyrics gliding line by line. */
@ComponentV2
struct SyncedLyrics {
  @Param fontSize: number = 22;
  /** How far down the current line sits, as a part of the height. */
  @Param anchor: number = 0.28;
  @Local active: number = -1;
  @Local room: number = 500;
  private scroller: ListScroller = new ListScroller();
  private timer: number = -1;
  private touched: number = 0;
  /** The person has scrolled away from the line being sung. */
  @Local away: boolean = false;

  aboutToAppear(): void {
    this.active = this.now();
    this.timer = setInterval(() => {
      const line = this.now();
      if (line !== this.active) {
        this.active = line;
        if (!this.away) {
          this.follow(true);
        }
      }
      // Left alone for a while: back to the song.
      if (this.away && Date.now() - this.touched > 8000) {
        this.back();
      }
    }, 60);
  }

  aboutToDisappear(): void {
    clearInterval(this.timer);
  }

  private now(): number {
    return Playback.activeLine();
  }

  private back(): void {
    this.away = false;
    this.follow(true);
  }

  /** Item 0 is the empty space above the first line. */
  private follow(smooth: boolean): void {
    if (this.active < 0) {
      this.scroller.scrollToIndex(0, smooth);
      return;
    }
    const rect = this.scroller.getItemRect(this.active + 1);
    if (rect.height > 0) {
      const to = this.scroller.currentOffset().yOffset + rect.y - this.room * this.anchor;
      this.scroller.scrollTo({ xOffset: 0, yOffset: Math.max(0, to), animation: smooth ? { duration: 650, curve: Curve.EaseInOut } : false });
    } else {
      this.scroller.scrollToIndex(this.active + 1, smooth, ScrollAlign.CENTER);
    }
  }

  @Builder
  lines() {
    Stack() {
      List({ scroller: this.scroller }) {
        ListItem() {
          Column().height(this.room * this.anchor)
        }
        ForEach(Playback.lyrics?.lines ?? [], (line: LyricLine, i: number) => {
          ListItem() {
            Text(line.text.length > 0 ? line.text : '♪')
              .fontSize(this.fontSize)
              .lineHeight(this.fontSize * 1.28)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.text)
              .width('100%')
              .padding({ top: this.fontSize * 0.42, bottom: this.fontSize * 0.42 })
              .opacity(i === this.active ? 1 : (i < this.active ? 0.26 : 0.34))
              .scale({ x: i === this.active ? 1 : 0.95, y: i === this.active ? 1 : 0.95, centerX: 0, centerY: '50%' })
              .animation({ duration: 480, curve: Curve.EaseInOut })
              .onClick(() => {
                Playback.seek(Math.max(0, line.time + Playback.lyricOffset) * 1000);
                if (!Playback.isPlaying) {
                  Playback.resume();
                }
                this.away = false;
              })
          }
        }, (line: LyricLine, i: number) => i + line.text)
        ListItem() {
          Column().height(this.room * 0.62)
        }
      }
      .scrollBar(BarState.Off)
      .cachedCount(20)
      .width('100%')
      .height('100%')
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Move) {
          this.touched = Date.now();
          this.away = true;
        }
      })
      .onAppear(() => {
        setTimeout(() => this.follow(false), 60);
      })

      // Fades the lines out at the top and bottom.
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({ direction: GradientDirection.Bottom, colors: [['#00000000', 0], ['#FF000000', 0.08], ['#FF000000', 0.85], ['#00000000', 1]] })
        .blendMode(BlendMode.DST_IN, BlendApplyType.OFFSCREEN)
        .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height('100%')
    .blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
    .onAreaChange((_: Area, now: Area) => {
      this.room = Number(now.height);
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      this.lines()
      if (this.away) {
        Pill({ text: '回到当前歌词', icon: $r('app.media.ic_down'), tapped: () => this.back() })
          .margin({ bottom: 22 })
          .transition(TransitionEffect.OPACITY.animation({ duration: 220 }))
      }
    }
    .width('100%')
    .height('100%')
  }
}

/** Search LRCLIB and NetEase by hand; the picked lyrics stay with the song. */
@ComponentV2
struct LyricsSearch {
  @Event done: () => void = () => {
  };
  @Local query: string = '';
  @Local results: LyricCandidate[] = [];
  @Local busy: boolean = false;
  @Local note: string = '';

  aboutToAppear(): void {
    const track = Playback.current;
    if (track !== null) {
      this.query = (track.title + ' ' + (track.artist === UNKNOWN_ARTIST ? '' : track.artist)).trim();
      this.search();
    }
  }

  private async quietly(run: Promise<LyricCandidate[]>): Promise<LyricCandidate[] | null> {
    try {
      return await run;
    } catch (_) {
      return null;
    }
  }

  private async search(): Promise<void> {
    if (this.busy || this.query.trim().length === 0) {
      return;
    }
    this.busy = true;
    this.note = '';
    const first = this.quietly(MusicServices.searchLrclib(this.query));
    const second = this.quietly(MusicServices.searchNetease(this.query));
    const lrclib = await first;
    const netease = await second;
    const synced = (lrclib ?? []).filter((c: LyricCandidate) => c.synced);
    const plain = (lrclib ?? []).filter((c: LyricCandidate) => !c.synced);
    this.results = synced.concat(plain, netease ?? []);
    if (lrclib === null && netease === null) {
      this.note = '暂时无法连接歌词服务';
    } else if (this.results.length === 0) {
      this.note = '没有找到，换个关键词试试';
    }
    this.busy = false;
  }

  private async pick(c: LyricCandidate): Promise<void> {
    const track = Playback.current;
    try {
      const lyrics = await MusicServices.resolve(c);
      if (lyrics !== null && track !== null) {
        Playback.useLyrics(track, lyrics.withSource(c.source));
        this.done();
        return;
      }
      this.note = '这首没有可用的歌词';
    } catch (_) {
      this.note = '暂时无法连接歌词服务';
    }
  }

  private about(c: LyricCandidate): string {
    const parts = [c.artist, c.source, c.duration > 0 ? clock(c.duration) : '', c.synced ? '' : '纯文本'];
    return parts.filter((p: string) => p.length > 0).join(' · ');
  }

  build() {
    Column({ space: 10 }) {
      Row() {
        TextInput({ text: this.query })
          .fontSize(15)
          .fontColor(Palette.text)
          .caretColor(Palette.accent)
          .backgroundColor(Palette.glass)
          .borderRadius(10)
          .enterKeyType(EnterKeyType.Search)
          .layoutWeight(1)
          .onChange((value: string) => {
            this.query = value;
          })
          .onSubmit(() => {
            this.search();
          })
        Glyph({ icon: $r('app.media.ic_search'), label: '搜索', iconSize: 20, tapped: () => {
          this.search();
        } })
      }
      if (this.busy) {
        LoadingProgress().width(28).height(28).color(Palette.secondary).margin(24)
      }
      if (this.note.length > 0) {
        Text(this.note).fontSize(14).fontColor(Palette.tertiary)
      }
      List() {
        ForEach(this.results, (c: LyricCandidate) => {
          ListItem() {
            Column({ space: 2 }) {
              Text(c.title).fontSize(15).fontColor(Palette.text).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.about(c)).fontSize(12).fontColor(Palette.secondary).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding({ top: 9, bottom: 9 })
            .onClick(() => {
              this.pick(c);
            })
          }
        }, (c: LyricCandidate, i: number) => i + c.title)
      }
      .scrollBar(BarState.Off)
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 20, right: 20 })
  }
}

/** Synced lyrics, plain text, or what to do when there are none. */
@ComponentV2
export struct LyricsPane {
  @Param fontSize: number = 22;
  @Param anchor: number = 0.28;
  @Local searching: boolean = false;
  @Local timing: boolean = false;

  @Builder
  timingSheet() {
    TimingButtons({ value: Playback.lyricOffset, changed: (delta: number) => Playback.adjustLyrics(delta) })
  }

  /** 导入歌词文件 */
  private async importLyrics(): Promise<void> {
    const track = Playback.current;
    if (track === null) {
      return;
    }
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = ['歌词|.lrc,.txt'];
      const uris = await new picker.DocumentViewPicker(App.context).select(options);
      if (uris.length === 0) {
        return;
      }
      const lyrics = Lyrics.parse(decodeText(Files.bytes(uris[0], 4 * 1024 * 1024)), '导入的歌词');
      if (lyrics !== null) {
        Playback.useLyrics(track, lyrics);
      } else {
        Playback.notice = '这个文件里没有歌词。';
      }
    } catch (_) {
      Playback.notice = '没能读取歌词文件。';
    }
  }

  @Builder
  searchSheet() {
    LyricsSearch({ done: () => {
      this.searching = false;
    } })
  }

  @Builder
  menu() {
    Menu() {
      if (Playback.lyrics !== null) {
        MenuItem({ content: '来源：' + Playback.lyrics.source }).enabled(false)
      }
      MenuItem({ content: '搜索其他歌词' })
        .onClick(() => {
          this.searching = true;
        })
      MenuItem({ content: '导入歌词文件' })
        .onClick(() => {
          this.importLyrics();
        })
      if (Playback.lyrics?.synced) {
        MenuItem({ content: '调整歌词时间' })
          .onClick(() => {
            this.timing = true;
          })
      }
      MenuItem({ content: '重新自动查找' }).onClick(() => Playback.retryLyrics())
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (Playback.lyrics !== null) {
        if (Playback.lyrics.synced) {
          SyncedLyrics({ fontSize: this.fontSize, anchor: this.anchor })
        } else {
          Scroll() {
            Column({ space: 16 }) {
              Text(Playback.lyrics.plain).fontSize(this.fontSize * 0.8).lineHeight(this.fontSize * 1.35).fontColor('#DBF2F0ED').width('100%')
              Text('这份歌词没有时间信息，不会随播放滚动').fontSize(12).fontColor(Palette.tertiary).width('100%')
            }
            .padding({ top: 16, bottom: 120 })
          }
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
          .width('100%')
          .height('100%')
        }
      } else {
        Column({ space: 14 }) {
          if (Playback.lyricsStatus === LyricsStatus.SEARCHING) {
            LoadingProgress().width(28).height(28).color(Palette.secondary)
            Text('正在查找歌词…').fontSize(15).fontColor(Palette.secondary)
          } else if (Playback.lyricsStatus === LyricsStatus.MISSING) {
            Text('没有找到歌词').fontSize(16).fontColor(Palette.secondary)
            Pill({ text: '搜索歌词', icon: $r('app.media.ic_search'), tapped: () => {
              this.searching = true;
            } })
            Pill({ text: '导入歌词文件', tapped: () => {
              this.importLyrics();
            } })
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
      }
      if (Playback.lyrics !== null) {
        Stack() {
          Image($r('app.media.ic_more')).width(20).height(20).fillColor(Palette.tertiary)
        }
        .width(40)
        .height(40)
        .accessibilityText('歌词选项')
        .bindMenu(this.menu())
        .bindSheet($$this.timing, this.timingSheet(), {
          height: SheetSize.FIT_CONTENT, title: { title: '歌词时间' }, backgroundColor: Palette.sheet, dragBar: true, maskColor: '#33000000'
        })
      }
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.searching, this.searchSheet(), {
      height: '70%', title: { title: '搜索歌词' }, backgroundColor: Palette.sheet, dragBar: true
    })
  }
}

/** 沉浸歌词: the whole screen for the lyrics over the flowing cover colours. Tap to show the controls. */
@ComponentV2
export struct ImmersiveLyrics {
  @Local controls: boolean = false;
  /** An unfolded phone: the cover beside the lyrics, as on the Mac. */
  @Local wide: boolean = false;
  private timer: number = -1;

  aboutToAppear(): void {
    this.keepScreenOn(true);
  }

  aboutToDisappear(): void {
    clearTimeout(this.timer);
    this.keepScreenOn(false);
  }

  private async keepScreenOn(on: boolean): Promise<void> {
    try {
      const main: window.Window = await window.getLastWindow(App.context);
      await main.setWindowKeepScreenOn(on);
    } catch (_) {
      // The screen just goes dark as usual.
    }
  }

  private showControls(): void {
    clearTimeout(this.timer);
    this.controls = !this.controls;
    if (this.controls) {
      this.timer = setTimeout(() => {
        this.controls = false;
      }, 4500);
    }
  }

  build() {
    Stack() {
      CoverBackground({ flowing: true })
      Column() {
        Row({ space: 12 }) {
          Cover({ path: Playback.current?.art ?? '', corner: 6 }).width(44)
          Column() {
            Text(Playback.current?.title ?? '')
              .fontSize(15)
              .fontWeight(600)
              .fontColor(Palette.text)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(Playback.current?.artist ?? '')
              .fontSize(13)
              .fontColor(Palette.secondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Glyph({ icon: $r('app.media.ic_close'), label: '退出沉浸歌词', iconSize: 22, tint: Palette.secondary, tapped: () => {
            Ui.immersive = false;
          } })
        }
        .width('100%')
        .padding({ top: 10 })

        Row({ space: 32 }) {
          if (this.wide) {
            Column() {
              Cover({ path: Playback.current?.art ?? '', corner: 20 })
            }
            .width('40%')
            .shadow({ radius: 40, color: '#66000000', offsetY: 14 })
          }
          Column() {
            LyricsPane({ fontSize: Prefs.immersiveLyricSize, anchor: 0.36 })
          }
          .layoutWeight(1)
          .height('100%')
        }
        .width('100%')
        .layoutWeight(1)

        if (this.controls) {
          Column({ space: 6 }) {
            ProgressBar()
            Transport({ compact: true })
          }
          .padding({ bottom: 12 })
          .transition(TransitionEffect.OPACITY.animation({ duration: 300 }))
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: 28, right: 28, top: Ui.top, bottom: Ui.bottom })
    }
    .width('100%')
    .height('100%')
    .onAreaChange((_: Area, now: Area) => {
      this.wide = Number(now.width) >= 600;
    })
    .onClick(() => this.showControls())
  }
}
