import { shouldCollapse } from '../core/CoverMotion';
import { AVCastPicker } from '@kit.AVSessionKit';
import { RepeatMode } from '../core/PlayOrder';
import { Library } from '../library/Library';
import { Track } from '../library/Models';
import { Playback } from '../playback/Playback';
import { Prefs } from '../Prefs';
import { Cover, Glyph, SongMenu } from './Components';
import { tap } from '../Haptics';
import { ProgressBar, Transport } from './Controls';
import { CoverBackground, LyricsPane } from './LyricsViews';
import { CoverLooks, Palette, Ui } from './Theme';

/** The bar at the bottom of every page: cover, song, play / pause, next. Tap or swipe up for 正在播放. */
@ComponentV2
export struct MiniPlayer {
  @Local ground: string = CoverLooks.neutral.ground;

  @Computed
  get art(): string {
    return Prefs.coverTint ? (Playback.current?.art ?? '') : '';
  }

  @Monitor('art')
  async look(): Promise<void> {
    const art = this.art;
    const look = await CoverLooks.load(art);
    if (art === this.art) {
      this.ground = look.ground;
    }
  }

  aboutToAppear(): void {
    this.look();
  }

  build() {
    Stack({ alignContent: Alignment.BottomStart }) {
      Row() {
        Cover({ path: Playback.current?.art ?? '', corner: 8 }).width(46)
        Column() {
          Text(Playback.current?.title ?? '')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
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
        .margin({ left: 12 })
        .layoutWeight(1)
        Glyph({
          icon: Playback.isPlaying ? $r('app.media.ic_pause') : $r('app.media.ic_play'),
          label: Playback.isPlaying ? '暂停' : '播放', tapped: () => Playback.toggle()
        })
        Glyph({ icon: $r('app.media.ic_forward'), label: '下一首', active: Playback.hasNext, tapped: () => Playback.next() })
      }
      .width('100%')
      .padding(8)
      Row()
        .width((Playback.duration > 0 ? Math.min(1, Playback.position / Playback.duration) * 90 : 0) + '%')
        .height(2)
        .margin({ left: '5%' })
        .borderRadius(1)
        .backgroundColor('#8CF0F0F0')
    }
    .width('100%')
    .borderRadius(18)
    .clip(true)
    // The system's own blurred material, with a breath of the cover's colour.
    .backgroundColor(this.ground.replace('#FF', '#66'))
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: ThemeColorMode.DARK, adaptiveColor: AdaptiveColor.DEFAULT })
    .border({ width: 1, color: '#17FFFFFF' })
    .shadow({ radius: 24, color: '#99000000', offsetY: 6 })
    .onClick(() => {
      Ui.nowPlaying = true;
    })
    // Only a deliberate swipe, so a brush on the way to the system's home gesture doesn't open it.
    .gesture(PanGesture({ direction: PanDirection.Up, distance: 10 }).onActionEnd((event: GestureEvent) => {
      if (event.offsetY < -56) {
        Ui.nowPlaying = true;
      }
    }))
  }
}

enum Pane {
  COVER,
  LYRICS,
  QUEUE
}

/** 接下来播放: the songs still to come, in the order they will play. */
@ComponentV2
struct QueueList {
  build() {
    Column() {
      Row() {
        Text(Playback.upNext.length > 0 ? '接下来 · ' + Playback.upNext.length + ' 首' : '接下来').fontSize(17).fontWeight(600).fontColor(Palette.text)
        Blank()
        if (Playback.upNext.length > 0) {
          Text('清空').fontSize(14).fontColor(Palette.secondary).padding(8).onClick(() => Playback.clearUpcoming())
        }
      }
      .width('100%')
      .height(40)
      if (Playback.upNext.length === 0) {
        Text('这首播完就结束了。\n长按歌曲，可以选「下一首播放」或「添加到播放队列」。').fontSize(14).lineHeight(22).fontColor(Palette.tertiary)
      }
      List() {
        ForEach(Playback.upNext, (i: number) => {
          ListItem() {
            this.row(Playback.queue[i], i)
          }
        }, (i: number) => i + ':' + Playback.queue[i]?.id)
          .onMove((from: number, to: number) => {
            tap();
            Playback.moveUpcoming(from, to);
          })
      }
      .scrollBar(BarState.Off)
      .width('100%')
      .layoutWeight(1)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .height('100%')
  }

  @Builder
  row(track: Track | undefined, index: number) {
    if (track !== undefined) {
      Row({ space: 12 }) {
        Cover({ path: track.art, corner: 6 }).width(42)
        Column() {
          Text(track.title).fontSize(15).fontColor(Palette.text).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(track.artist).fontSize(13).fontColor(Palette.secondary).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Glyph({ icon: $r('app.media.ic_close'), label: '移出队列', iconSize: 18, tint: Palette.tertiary, tapped: () => Playback.remove(index) })
      }
      .width('100%')
      .padding({ top: 7, bottom: 7 })
      .onClick(() => Playback.jump(index))
    }
  }
}

/** 正在播放: big cover, or the lyrics, or the queue; controls below. Swipe down to close. */
@ComponentV2
export struct NowPlaying {
  @Local pane: Pane = Pane.COVER;
  @Local drag: number = 0;
  @Local side: number = 300;

  @Computed
  get favorite(): boolean {
    return Library.favorites.has(Playback.current?.id ?? '');
  }

  private resetPull(): void {
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
      this.drag = 0;
    });
  }

  private finishPull(event: GestureEvent): void {
    if (shouldCollapse(event.offsetY, event.velocityY)) {
      Ui.nowPlaying = false;
    } else {
      this.resetPull();
    }
  }

  private show(pane: Pane): void {
    this.getUIContext().animateTo({ duration: 300 }, () => {
      this.pane = this.pane === pane ? Pane.COVER : pane;
    });
  }

  private tint(on: boolean): string {
    return on ? Palette.text : Palette.tertiary;
  }

  @Builder
  menu() {
    if (Playback.current !== null) {
      SongMenu({ track: Playback.current })
    }
  }

  @Builder
  smallHeader() {
    Row({ space: 12 }) {
      Cover({ path: Playback.current?.art ?? '', corner: 8 }).width(54)
      Column() {
        Text(Playback.current?.title ?? '')
          .fontSize(16)
          .fontWeight(600)
          .fontColor(Palette.text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(Playback.current?.artist ?? '')
          .fontSize(14)
          .fontColor(Palette.secondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
    .gesture(
      PanGesture({ direction: PanDirection.Down, distance: 6 })
        .onActionUpdate((event: GestureEvent) => {
          this.drag = Math.max(0, event.offsetY);
        })
        .onActionEnd((event: GestureEvent) => this.finishPull(event))
        .onActionCancel(() => this.resetPull())
    )
  }

  build() {
    Stack() {
      CoverBackground()
      Column() {
        Stack() {
          Row().width(38).height(5).borderRadius(3).backgroundColor('#47FFFFFF')
          Row() {
            Glyph({ icon: $r('app.media.ic_down'), label: '收起', iconSize: 28, tint: Palette.secondary, tapped: () => {
              Ui.nowPlaying = false;
            } })
          }
          .width('100%')
        }
        .width('100%')
        .height(44)
        .gesture(
          PanGesture({ direction: PanDirection.Down, distance: 6 })
            .onActionUpdate((event: GestureEvent) => {
              this.drag = Math.max(0, event.offsetY);
            })
            .onActionEnd((event: GestureEvent) => this.finishPull(event))
            .onActionCancel(() => this.resetPull())
        )

        Column() {
          if (this.pane === Pane.COVER) {
            // The cover shrinks a little while paused, like a record set down.
            Column() {
              Column() {
                Cover({ path: Playback.current?.art ?? '', corner: 14 })
              }
              .width(this.side)
              .borderRadius(14)
              .shadow({ radius: Playback.isPlaying ? 48 : 20, color: '#80000000', offsetY: 14 })
              .scale({ x: Playback.isPlaying ? 1 : 0.84, y: Playback.isPlaying ? 1 : 0.84 })
              .animation({ curve: Curve.EaseOut, duration: 420 })
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .gesture(
              PanGesture({ direction: PanDirection.Down, distance: 6 })
                .onActionUpdate((event: GestureEvent) => {
                  this.drag = Math.max(0, event.offsetY);
                })
                .onActionEnd((event: GestureEvent) => this.finishPull(event))
                .onActionCancel(() => this.resetPull())
            )
            .transition(TransitionEffect.OPACITY)
          } else {
            Column() {
              this.smallHeader()
              Column() {
                if (this.pane === Pane.LYRICS) {
                  LyricsPane({ fontSize: Prefs.lyricSize })
                } else {
                  QueueList()
                }
              }
              .width('100%')
              .layoutWeight(1)
            }
            .width('100%')
            .height('100%')
            .transition(TransitionEffect.OPACITY)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .onAreaChange((_: Area, now: Area) => {
          this.side = Math.min(Number(now.width), Number(now.height) - 16);
        })

        if (this.pane === Pane.COVER) {
          Row() {
            Column() {
              Text(Playback.current?.title ?? '')
                .fontSize(21)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.text)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(Playback.current?.artist ?? '')
                .fontSize(17)
                .fontColor(Palette.secondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .onClick(() => Ui.open('artist', Playback.current?.artistId))
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Glyph({
              icon: this.favorite ? $r('app.media.ic_heart_fill') : $r('app.media.ic_heart'), label: this.favorite ? '取消收藏' : '收藏',
              iconSize: 22, tint: this.favorite ? Palette.accent : Palette.secondary, tapped: () => {
                Library.toggleFavorite(Playback.current?.id ?? '');
                Playback.report();
              }
            })
            Stack() {
              Image($r('app.media.ic_more')).width(22).height(22).fillColor(Palette.secondary)
            }
            .width(42)
            .height(42)
            .accessibilityText('更多')
            .bindMenu(this.menu())
          }
          .width('100%')
          .padding({ top: 8 })
        }

        Column({ space: 8 }) {
          ProgressBar()
          if (Playback.preparing) {
            Row({ space: 8 }) {
              LoadingProgress().width(18).height(18).color(Palette.secondary)
              Text('正在解码 ' + (Playback.current?.data.format ?? '')).fontSize(12).fontColor(Palette.secondary)
            }
          }
          Transport()
          Row() {
            Glyph({ icon: $r('app.media.ic_lyrics'), label: '歌词', iconSize: 22, tint: this.tint(this.pane === Pane.LYRICS), tapped: () => this.show(Pane.LYRICS) })
            Glyph({ icon: $r('app.media.ic_shuffle'), label: '随机播放', iconSize: 22, tint: this.tint(Playback.shuffle), tapped: () => Playback.toggleShuffle() })
            Glyph({
              icon: Playback.repeat === RepeatMode.ONE ? $r('app.media.ic_repeat_one') : $r('app.media.ic_repeat'), label: '重复',
              iconSize: 22, tint: this.tint(Playback.repeat !== RepeatMode.OFF), tapped: () => Playback.cycleRepeat()
            })
            // Speakers, headphones and other devices nearby: the system's own list.
            Column() {
              AVCastPicker({ normalColor: Palette.tertiary, activeColor: Palette.text })
            }
            .width(24)
            .height(24)
            .accessibilityText('选择播放设备')
            Glyph({ icon: $r('app.media.ic_fullscreen'), label: '沉浸歌词', iconSize: 22, tint: Palette.tertiary, tapped: () => {
              Ui.immersive = true;
            } })
            Glyph({ icon: $r('app.media.ic_queue'), label: '播放队列', iconSize: 22, tint: this.tint(this.pane === Pane.QUEUE), tapped: () => this.show(Pane.QUEUE) })
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
        }
        .padding({ top: 14, bottom: 6 })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 24, right: 24, top: Ui.top, bottom: Ui.bottom })
    }
    .width('100%')
    .height('100%')
    .borderRadius(this.drag > 1 ? 24 : 0)
    .clip(true)
    .translate({ y: this.drag })
  }
}
