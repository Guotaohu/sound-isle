import { clock } from '../core/Lyrics';
import { Library } from '../library/Library';
import { Track } from '../library/Models';
import { shareSong } from '../library/Share';
import { MusicServices, WikiProfile, WikiResult } from '../net/MusicServices';
import { App } from '../App';
import { Cover, Glyph, Pill } from './Components';
import { Palette, Ui } from './Theme';

class Fact {
  readonly name: string;
  readonly value: string;

  constructor(name: string, value: string) {
    this.name = name;
    this.value = value;
  }
}

/** 歌曲信息 */
@ComponentV2
export struct SongInfo {
  @Require @Param track: Track;

  private facts(): Fact[] {
    const d = this.track.data;
    const facts = [
      new Fact('格式', d.format + (d.codec.length > 0 && d.codec.toUpperCase() !== d.format ? ' · ' + d.codec : '')),
      new Fact('时长', clock(d.duration / 1000)),
      new Fact('采样率', d.sampleRate > 0 ? d.sampleRate + ' Hz' : ''),
      new Fact('位深', d.bits > 0 ? d.bits + ' bit' : ''),
      new Fact('声道', d.channels > 0 ? '' + d.channels : ''),
      new Fact('码率', d.bitRate > 0 ? Math.round(d.bitRate / 1000) + ' kbps' : ''),
      new Fact('流派', d.genre),
      new Fact('发行日期', d.year),
      new Fact('唱片公司', d.label),
      new Fact('位置', d.path.startsWith(Library.folder) ? Library.folderName + d.path.substring(Library.folder.length) : d.path)
    ];
    return facts.filter((f: Fact) => f.value.length > 0);
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Row({ space: 14 }) {
          Cover({ path: this.track.art, corner: 8 }).width(64)
          Column({ space: 2 }) {
            Text(this.track.title).fontSize(19).fontWeight(600).fontColor(Palette.text)
            Text(this.track.artist + ' · ' + this.track.album).fontSize(14).fontColor(Palette.secondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        ForEach(this.facts(), (fact: Fact) => {
          Row() {
            Text(fact.name).fontSize(14).fontColor(Palette.tertiary).width(76)
            Text(fact.value).fontSize(14).fontColor(Palette.text).copyOption(CopyOptions.LocalDevice).layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }, (fact: Fact) => fact.name)
        Row({ space: 12 }) {
          Pill({ text: '分享', icon: $r('app.media.ic_share'), tapped: () => {
            shareSong(this.track);
          } })
          Pill({ text: '移出音乐库', tapped: () => this.remove() })
        }
        .margin({ top: 6 })
      }
      .padding({ left: 20, right: 20, top: 4, bottom: 30 })
    }
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .width('100%')
    .height('100%')
  }

  private remove(): void {
    this.getUIContext().showAlertDialog({
      title: '移出音乐库？', message: '手机里的音乐文件会保留。以后可以在设置里找回。', autoCancel: true,
      primaryButton: { value: '取消', action: () => {
      } },
      secondaryButton: { value: '移出', fontColor: '#FFE5695F', action: () => {
        Library.hide(this.track.id);
        Ui.inspected = null;
      } }
    });
  }
}

/** Finds an article on Wikipedia for an album or a singer. */
@ComponentV2
struct WikiSearch {
  @Require @Param key1: string;
  @Require @Param term: string;
  @Event done: () => void = () => {
  };
  @Local query: string = '';
  @Local locale: string = 'zh';
  @Local results: WikiResult[] = [];
  @Local busy: boolean = false;
  @Local note: string = '';

  aboutToAppear(): void {
    this.query = this.term;
    this.search();
  }

  private async search(): Promise<void> {
    if (this.busy || this.query.trim().length === 0) {
      return;
    }
    this.busy = true;
    this.note = '';
    try {
      this.results = await MusicServices.searchWiki(this.query, this.locale);
      this.note = this.results.length === 0 ? '没有找到条目，可尝试切换语言。' : '';
    } catch (_) {
      this.note = '暂时无法连接维基百科。';
    }
    this.busy = false;
  }

  private async pick(result: WikiResult): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const profile = await MusicServices.wikiProfile(result, this.locale);
      if (profile !== null) {
        Library.setProfile(this.key1, profile);
        this.done();
      }
      this.note = '这个条目没有可用简介。';
    } catch (_) {
      this.note = '暂时无法连接维基百科。';
    }
    this.busy = false;
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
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
        Pill({ text: this.locale === 'zh' ? '中文' : 'English', tapped: () => {
          this.locale = this.locale === 'zh' ? 'en' : 'zh';
          this.search();
        } })
      }
      if (this.busy) {
        LoadingProgress().width(28).height(28).color(Palette.secondary).margin(16)
      }
      if (this.note.length > 0) {
        Text(this.note).fontSize(14).fontColor(Palette.tertiary)
      }
      List() {
        ForEach(this.results, (result: WikiResult) => {
          ListItem() {
            Text(result.title).fontSize(16).fontColor(Palette.text).width('100%').padding({ top: 12, bottom: 12 })
              .onClick(() => {
                this.pick(result);
              })
          }
        }, (result: WikiResult) => '' + result.pageid)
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

/** 专辑资料 / 歌手资料: one quiet row that opens into the encyclopedia text. */
@ComponentV2
export struct ProfileCard {
  /** "album:…" or "artist:…" */
  @Require @Param key1: string;
  @Require @Param kind: string;
  @Require @Param term: string;
  /** Shown while there is no text. */
  @Param facts: string = '';
  @Local open: boolean = false;
  @Local whole: boolean = false;
  @Local searching: boolean = false;

  @Computed
  get profile(): WikiProfile | undefined {
    return Library.profiles.get(this.key1);
  }

  @Builder
  sheet() {
    WikiSearch({ key1: this.key1, term: this.term, done: () => {
      this.searching = false;
    } })
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Text(this.kind + '资料').fontSize(14).fontWeight(600).fontColor(Palette.text)
        Text(this.open ? '' : (this.profile?.extract.replace(/\n/g, ' ') ?? this.facts))
          .fontSize(13)
          .fontColor(Palette.secondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Image($r('app.media.ic_down')).width(16).height(16).fillColor(Palette.secondary).rotate({ angle: this.open ? 180 : 0 })
      }
      .width('100%')
      .height(48)
      .padding({ left: 16, right: 14 })
      .onClick(() => {
        this.getUIContext().animateTo({ duration: 280, curve: Curve.EaseOut }, () => {
          this.open = !this.open;
        });
      })
      if (this.open) {
        Column({ space: 14 }) {
          if (this.profile !== undefined) {
            if (this.facts.length > 0) {
              Text(this.facts).fontSize(13).fontColor(Palette.tertiary)
            }
            Text(this.profile.extract)
              .fontSize(15)
              .lineHeight(24)
              .fontColor('#DBF2F0ED')
              .maxLines(this.whole ? 10000 : 9)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .copyOption(CopyOptions.LocalDevice)
              .onClick(() => {
                this.whole = !this.whole;
              })
            Text('来自维基百科 · ' + this.profile.title + ' · CC BY-SA 4.0')
              .fontSize(12)
              .fontColor(Palette.tertiary)
              .onClick(() => {
                App.context.openLink(this.profile!.link).catch(() => {
                });
              })
          } else {
            Text('还没有' + this.kind + '简介。可以从维基百科联网查找，找到后会保存在这里。').fontSize(14).lineHeight(21).fontColor(Palette.secondary)
          }
          Row({ space: 10 }) {
            Pill({ text: this.profile === undefined ? '联网查找简介' : '更换', icon: $r('app.media.ic_search'), tapped: () => {
              this.searching = true;
            } })
            if (this.profile !== undefined) {
              Pill({ text: '移除简介', tapped: () => Library.setProfile(this.key1, null) })
            }
          }
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 16 })
        .transition(TransitionEffect.OPACITY)
      }
    }
    .width('100%')
    .borderRadius(16)
    .clip(true)
    .backgroundColor('#0BFFFFFF')
    .bindSheet($$this.searching, this.sheet(), {
      height: '70%', title: { title: '查找百科简介' }, backgroundColor: Palette.sheet, dragBar: true
    })
  }
}

/** Move the lyrics earlier or later for this song. */
@ComponentV2
export struct TimingButtons {
  @Require @Param value: number;
  @Event changed: (delta: number) => void = () => {
  };

  build() {
    Column({ space: 14 }) {
      Text(this.value === 0 ? '未调整' : (this.value < 0 ? '提前 ' : '延后 ') + Math.abs(this.value).toFixed(1) + ' 秒')
        .fontSize(22)
        .fontWeight(600)
        .fontColor(Palette.text)
      Row({ space: 8 }) {
        ForEach([-0.5, -0.1, 0.1, 0.5], (delta: number) => {
          Pill({ text: (delta < 0 ? '早 ' : '晚 ') + Math.abs(delta), tapped: () => this.changed(delta) })
        }, (delta: number) => '' + delta)
      }
      Text('恢复原来的时间')
        .fontSize(14)
        .fontColor(this.value === 0 ? Palette.tertiary : Palette.secondary)
        .padding(8)
        .onClick(() => this.changed(0))
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 6, bottom: 20 })
  }
}
