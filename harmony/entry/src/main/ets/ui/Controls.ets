import { clock } from '../core/Lyrics';
import { Playback } from '../playback/Playback';
import { Glyph } from './Components';
import { Palette } from './Theme';

/** A thin line that thickens while dragged, with the times underneath. */
@ComponentV2
export struct ProgressBar {
  @Local dragging: boolean = false;
  @Local fraction: number = 0;
  private room: number = 1;

  private get shown(): number {
    return this.dragging ? this.fraction * Playback.duration : Playback.position;
  }

  private get part(): number {
    return Playback.duration > 0 ? Math.max(0, Math.min(1, this.shown / Playback.duration)) : 0;
  }

  private place(x: number): number {
    return Math.max(0, Math.min(1, x / this.room));
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Start }) {
        Row().width('100%').height(this.dragging ? 8 : 4).borderRadius(4).backgroundColor('#2BFFFFFF').animation({ duration: 160 })
        Row()
          .width(this.part * 100 + '%')
          .height(this.dragging ? 8 : 4)
          .borderRadius(4)
          .backgroundColor(this.dragging ? '#FFF0F0F0' : '#D9F0F0F0')
      }
      .width('100%')
      .height(28)
      .onAreaChange((_: Area, now: Area) => {
        this.room = Math.max(1, Number(now.width));
      })
      .gesture(
        GestureGroup(GestureMode.Exclusive,
          PanGesture({ direction: PanDirection.Horizontal, distance: 3 })
            .onActionStart((event: GestureEvent) => {
              this.fraction = this.place(event.fingerList[0].localX);
              this.dragging = true;
            })
            .onActionUpdate((event: GestureEvent) => {
              this.fraction = this.place(event.fingerList[0].localX);
            })
            .onActionEnd(() => {
              Playback.seek(this.fraction * Playback.duration);
              this.dragging = false;
            })
            .onActionCancel(() => {
              this.dragging = false;
            }),
          TapGesture().onAction((event: GestureEvent) => {
            Playback.seek(this.place(event.fingerList[0].localX) * Playback.duration);
          })
        )
      )
      Row() {
        Text(clock(this.shown / 1000)).fontSize(12).fontColor(Palette.tertiary)
        Blank()
        Text('-' + clock((Playback.duration - this.shown) / 1000)).fontSize(12).fontColor(Palette.tertiary)
      }
      .width('100%')
    }
    .width('100%')
  }
}

@ComponentV2
export struct Transport {
  @Param compact: boolean = false;

  build() {
    Row() {
      Glyph({ icon: $r('app.media.ic_backward'), label: '上一首', iconSize: this.compact ? 26 : 34, tapped: () => Playback.previous() })
      Glyph({
        icon: Playback.isPlaying ? $r('app.media.ic_pause') : $r('app.media.ic_play'),
        label: Playback.isPlaying ? '暂停' : '播放', iconSize: this.compact ? 34 : 46, tapped: () => Playback.toggle()
      })
      Glyph({ icon: $r('app.media.ic_forward'), label: '下一首', iconSize: this.compact ? 26 : 34, active: Playback.hasNext, tapped: () => Playback.next() })
    }
    .width('100%')
    .justifyContent(FlexAlign.SpaceEvenly)
  }
}
