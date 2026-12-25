const storage = new LocalStorage();

/** The desktop card: cover, song, the line being sung and the buttons. Works in 2×2 and 2×4. */
@Entry(storage)
@Component
struct MusicCard {
  @LocalStorageProp('title') title: string = '声屿';
  @LocalStorageProp('artist') artist: string = '';
  @LocalStorageProp('line') line: string = '';
  @LocalStorageProp('playing') playing: boolean = false;
  @LocalStorageProp('favorite') favorite: boolean = false;
  @LocalStorageProp('picture') picture: string = '';
  @LocalStorageProp('wide') wide: boolean = false;

  private call(method: string): void {
    postCardAction(this, { action: 'call', abilityName: 'EntryAbility', params: { method: method } });
  }

  @Builder
  button(icon: Resource, label: string, size: number, method: string) {
    Stack() {
      Image(icon).width(size).height(size).fillColor('#FFF2F0ED')
    }
    .width(size + 14)
    .height(size + 14)
    .accessibilityText(label)
    .onClick(() => this.call(method))
  }

  @Builder
  cover(side: number) {
    Stack() {
      Image($r('app.media.ic_note')).width(side * 0.36).height(side * 0.36).fillColor('#8CE8D6B5')
      if (this.picture.length > 0) {
        Image('memory://' + this.picture).width('100%').height('100%').objectFit(ImageFit.Cover)
      }
    }
    .width(side)
    .height(side)
    .borderRadius(12)
    .clip(true)
    .backgroundColor('#FF2B2723')
  }

  @Builder
  words() {
    Text(this.title).fontSize(15).fontWeight(FontWeight.Medium).fontColor('#FFF2F0ED').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    Text(this.line.length > 0 && this.playing ? this.line : this.artist)
      .fontSize(12)
      .fontColor('#A6F2F0ED')
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  build() {
    Stack() {
      // The cover fills the card, sunk into the dark.
      if (this.picture.length > 0) {
        Image('memory://' + this.picture).width('100%').height('100%').objectFit(ImageFit.Cover).blur(60)
      }
      Column().width('100%').height('100%').backgroundColor('#A6121110')
      if (this.wide) {
        Row() {
          this.cover(112)
          Column() {
            this.words()
            Blank()
            Row() {
              this.button($r('app.media.ic_backward'), '上一首', 22, 'previous')
              this.button(this.playing ? $r('app.media.ic_pause') : $r('app.media.ic_play'), this.playing ? '暂停' : '播放', 30, 'toggle')
              this.button($r('app.media.ic_forward'), '下一首', 22, 'next')
              this.button(this.favorite ? $r('app.media.ic_heart_fill') : $r('app.media.ic_heart'), '收藏', 20, 'favorite')
            }
            .width('100%')
            .justifyContent(FlexAlign.SpaceBetween)
          }
          .alignItems(HorizontalAlign.Start)
          .height(112)
          .layoutWeight(1)
          .margin({ left: 14 })
        }
        .padding(16)
      } else {
        Column() {
          Row() {
            this.cover(56)
            Blank()
            this.button(this.playing ? $r('app.media.ic_pause') : $r('app.media.ic_play'), this.playing ? '暂停' : '播放', 28, 'toggle')
          }
          .width('100%')
          Blank()
          this.words()
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .height('100%')
        .padding(14)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#FF121110')
    .onClick(() => {
      postCardAction(this, { action: 'router', abilityName: 'EntryAbility', params: { shortcut: 'player' } });
    })
  }
}
