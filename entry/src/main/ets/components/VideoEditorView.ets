import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { ImmersiveTitleHeader } from './ImmersiveTitlePage';
import { ImmersiveBackButton } from './ImmersiveBackButton';
import { AppStateStore } from '../store/AppStateStore';
import { VideoEditorService } from '../core/VideoEditorService';
import { VideoExportBackground } from '../core/VideoExportBackground';
import { LexiVideoSource, LexiVideoExportSnapshot, LexiVideoQuality, VideoEditingModel } from '../core/VideoEditingModel';

@Component
export struct VideoEditorView {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onBack: () => void = (): void => {};
  @StorageProp('lexiTopInset') topInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @State source: LexiVideoSource = VideoEditingModel.emptySource();
  @State exportState: LexiVideoExportSnapshot = VideoEditingModel.idle();
  @State startSeconds: number = 0;
  @State endSeconds: number = 1;
  @State quality: LexiVideoQuality = '720p';
  @State backgroundMode: boolean = false;
  @State canBackground: boolean = false;
  @State selecting: boolean = false;
  @State showResult: boolean = false;
  @State feedback: string = '';
  private videoController: VideoController = new VideoController();
  private scroller: Scroller = new Scroller();
  private service: VideoEditorService = VideoEditorService.getInstance();
  private listener: (state: LexiVideoExportSnapshot) => void = (state: LexiVideoExportSnapshot): void => {
    this.exportState = state;
  };

  aboutToAppear(): void {
    this.source = this.service.getSource();
    this.endSeconds = Math.max(1, this.source.durationMs / 1000);
    this.service.subscribe(this.listener);
    VideoExportBackground.hasPermission().then((granted: boolean): void => { this.canBackground = granted; });
  }

  aboutToDisappear(): void {
    this.service.unsubscribe(this.listener);
    try { this.videoController.stop(); } catch (_error) {}
  }

  private getAbilityContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private busy(): boolean { return VideoEditingModel.busy(this.exportState.phase) || this.selecting; }

  private acceptSource(source: LexiVideoSource): void {
    this.source = source;
    this.startSeconds = 0;
    this.endSeconds = source.durationMs / 1000;
    this.showResult = false;
  }

  private async choose(example: boolean): Promise<void> {
    this.feedback = '';
    this.selecting = true;
    try {
      try { this.videoController.stop(); } catch (_previewError) {}
      const selected: LexiVideoSource | null = example
        ? await this.service.openExample(this.getAbilityContext()) : await this.service.chooseVideo(this.getAbilityContext());
      if (selected !== null) { this.acceptSource(selected); }
    } catch (error) { this.feedback = (error as BusinessError).message || String(error); }
    finally { this.selecting = false; }
  }

  private async exportClip(): Promise<void> {
    this.feedback = '';
    this.showResult = false;
    try {
      try { this.videoController.pause(); } catch (_previewError) {}
      await this.service.exportVideo(this.getAbilityContext(), { startMs: Math.round(this.startSeconds * 1000),
        endMs: Math.round(this.endSeconds * 1000), quality: this.quality, background: this.backgroundMode });
    } catch (error) { this.feedback = (error as BusinessError).message || String(error); }
  }

  private async save(): Promise<void> {
    this.feedback = '';
    try {
      if (await this.service.saveOutput(this.getAbilityContext())) { this.feedback = '视频已保存到你选择的位置'; }
    } catch (error) { this.feedback = (error as BusinessError).message || String(error); }
  }

  private togglePreview(): void {
    try { this.videoController.stop(); } catch (_previewError) {}
    this.showResult = !this.showResult;
    this.scroller.scrollEdge(Edge.Top);
  }

  @Builder
  header() {
    Row({ space: 12 }) {
      ImmersiveBackButton({ palette: this.palette, immersiveEnabled: AppStateStore.getInstance().liquidGlass,
        onBack: (): void => { this.onBack(); } })
      Text('视频剪辑').fontSize(24).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface).layoutWeight(1)
    }.width('100%').padding({ left: 18, right: 18 })
  }

  @Builder
  qualityOption(label: string, target: LexiVideoQuality) {
    Button() {
      Text(label).fontSize(13).fontWeight(FontWeight.Medium)
        .fontColor(this.quality === target ? this.palette.onPrimary : this.palette.onSurface)
    }
    .layoutWeight(1).height(42).borderRadius(14)
    .backgroundColor(this.quality === target ? this.palette.primary : this.palette.block)
    .enabled(!this.busy()).onClick((): void => { this.quality = target; })
  }

  @Builder
  body() {
    Scroll(this.scroller) {
      Column({ space: 18 }) {
        Column({ space: 7 }) {
          Text('把精彩留成片段').fontSize(25).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
          Text('选择起止时间，导出一段新的 MP4 视频。').fontSize(14).fontColor(this.palette.onSurfaceVariant)
        }.width('100%').alignItems(HorizontalAlign.Start)

        Column({ space: 14 }) {
          if (this.source.uri.length > 0) {
            Video({ src: this.showResult ? this.exportState.outputUri : this.source.uri, controller: this.videoController })
              .height(220).width('100%').controls(true).autoPlay(false).objectFit(ImageFit.Contain)
              .backgroundColor(Color.Black).borderRadius(18)
            Row() {
              Text(this.showResult ? '导出成片' : this.source.name).fontSize(14).fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onSurface).layoutWeight(1)
              Text(`${this.source.width} × ${this.source.height} · ${VideoEditingModel.time(this.source.durationMs)}`)
                .fontSize(11).fontColor(this.palette.onSurfaceVariant)
            }.width('100%')
          } else {
            Column({ space: 14 }) {
              SymbolGlyph($r('sys.symbol.play_circle')).fontSize(52).fontColor([this.palette.primary])
              Text('从相册选择一个视频').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
              Text('原视频会完整保留').fontSize(12).fontColor(this.palette.onSurfaceVariant)
            }.height(200).width('100%').justifyContent(FlexAlign.Center)
          }
          Row({ space: 10 }) {
            Button() { Text(this.selecting ? '正在读取…' : '选择视频').fontColor(this.palette.onPrimary).fontSize(14) }
              .layoutWeight(1).height(44).borderRadius(14).backgroundColor(this.palette.primary)
              .enabled(!this.busy()).onClick((): void => { this.choose(false); })
            Button() { Text('使用示例').fontColor(this.palette.onSurface).fontSize(14) }
              .layoutWeight(1).height(44).borderRadius(14).backgroundColor(this.palette.block)
              .enabled(!this.busy()).onClick((): void => { this.choose(true); })
          }
        }.width('100%').padding(18).backgroundColor(this.palette.card).borderRadius(26)

        if (this.source.uri.length > 0) {
          Column({ space: 12 }) {
            Row() {
              Text('裁剪范围').fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface).layoutWeight(1)
              Text(`${(this.endSeconds - this.startSeconds).toFixed(1)} 秒`).fontSize(13).fontColor(this.palette.primary)
            }.width('100%')
            Row() {
              Text('开始').fontSize(13).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
              Text(VideoEditingModel.time(this.startSeconds * 1000)).fontSize(16).fontColor(this.palette.onSurface)
            }.width('100%')
            Slider({ value: this.startSeconds, min: 0, max: Math.max(0.1, this.source.durationMs / 1000 - 1), step: 0.1 })
              .selectedColor(this.palette.primary).blockColor(this.palette.primary).enabled(!this.busy())
              .onChange((position: number, _mode: SliderChangeMode): void => {
                this.startSeconds = Math.min(position, this.endSeconds - 1);
              })
            Row() {
              Text('结束').fontSize(13).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
              Text(VideoEditingModel.time(this.endSeconds * 1000)).fontSize(16).fontColor(this.palette.onSurface)
            }.width('100%')
            Slider({ value: this.endSeconds, min: 1, max: Math.max(1.1, this.source.durationMs / 1000), step: 0.1 })
              .selectedColor(this.palette.primary).blockColor(this.palette.primary).enabled(!this.busy())
              .onChange((position: number, _mode: SliderChangeMode): void => {
                this.endSeconds = Math.max(this.startSeconds + 1, Math.min(position, this.source.durationMs / 1000));
              })
            Text('起点会对齐到所选时刻之后的关键帧；导出后可查看实际范围。')
              .fontSize(12).fontColor(this.palette.onSurfaceVariant).width('100%')
          }.width('100%').padding(20).backgroundColor(this.palette.card).borderRadius(26)

          Column({ space: 14 }) {
            Text('导出设置').fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface).width('100%')
            Row({ space: 8 }) {
              this.qualityOption('720p', '720p')
              this.qualityOption('1080p', '1080p')
              this.qualityOption('高画质', 'original')
            }.width('100%')
            Divider().color(this.palette.divider)
            Row({ space: 12 }) {
              Column({ space: 5 }) {
                Text('后台导出').fontSize(15).fontColor(this.palette.onSurface)
                Text(this.canBackground ? '导出时可以切换到其他应用' : '后台导出待授权，当前支持前台导出')
                  .fontSize(12).fontColor(this.palette.onSurfaceVariant)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Toggle({ type: ToggleType.Switch, isOn: this.backgroundMode }).selectedColor(this.palette.primary)
                .enabled(this.canBackground && !this.busy()).onChange((enabled: boolean): void => { this.backgroundMode = enabled; })
            }.width('100%')
            if (!this.backgroundMode) {
              Text('前台导出时，请保持应用在前台直至完成。').fontSize(12).fontColor(this.palette.onSurfaceVariant).width('100%')
            }
          }.width('100%').padding(20).backgroundColor(this.palette.card).borderRadius(26)

          if (VideoEditingModel.busy(this.exportState.phase)) {
            Column({ space: 12 }) {
              Row() {
                Text(this.exportState.message).fontSize(15).fontColor(this.palette.onSurface).layoutWeight(1)
                Text(`${this.exportState.progress}%`).fontSize(15).fontColor(this.palette.primary)
              }.width('100%')
              Progress({ value: this.exportState.progress, total: 100, type: ProgressType.Linear }).color(this.palette.primary).width('100%')
              Button() { Text('取消导出').fontSize(14).fontColor(this.palette.onSurface) }
                .width('100%').height(44).backgroundColor(this.palette.block)
                .onClick((): void => { this.service.cancel(); })
            }.width('100%').padding(20).backgroundColor(this.palette.card).borderRadius(26)
          } else {
            Button() { Text('导出片段').fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.palette.onPrimary) }
              .width('100%').height(52).borderRadius(18).backgroundColor(this.palette.primary)
              .enabled(!this.selecting).onClick((): void => { this.exportClip(); })
          }
        }

        if (this.exportState.phase === 'completed') {
          Column({ space: 12 }) {
            Text('片段已导出').fontSize(19).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface).width('100%')
            Text(`${VideoEditingModel.time(this.exportState.actualStartMs)} — ${VideoEditingModel.time(this.exportState.actualEndMs)} · ${(this.exportState.outputBytes / 1048576).toFixed(2)} MB`)
              .fontSize(13).fontColor(this.palette.onSurfaceVariant).width('100%')
            Row({ space: 10 }) {
              Button() { Text(this.showResult ? '查看原视频' : '预览成片').fontColor(this.palette.onSurface).fontSize(14) }
                .layoutWeight(1).height(44).backgroundColor(this.palette.block)
                .onClick((): void => { this.togglePreview(); })
              Button() { Text('另存为…').fontColor(this.palette.onPrimary).fontSize(14) }
                .layoutWeight(1).height(44).backgroundColor(this.palette.primary).onClick((): void => { this.save(); })
            }.width('100%')
          }.width('100%').padding(20).backgroundColor(this.palette.card).borderRadius(26)
        }
        if (this.feedback.length > 0 || this.exportState.phase === 'failed' || this.exportState.phase === 'cancelled') {
          Text(this.feedback || this.exportState.message).fontSize(13)
            .fontColor(this.exportState.phase === 'failed' ? this.palette.error : this.palette.onSurfaceVariant).width('100%')
        }
      }
      .width('100%').constraintSize({ maxWidth: ResponsiveLayout.readingMaxWidth(this.windowWidthVp) })
      .padding({ left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
        right: ResponsiveLayout.horizontalPadding(this.windowWidthVp), bottom: 28 + this.bottomInset })
    }
    .width('100%').height('100%').scrollBar(BarState.Off).align(Alignment.Top)
    .contentStartOffset(78 + this.topInset).contentEndOffset(this.bottomInset)
  }

  @Builder
  materialTitle() {
    ImmersiveTitleHeader({
      palette: this.palette,
      immersiveEnabled: AppStateStore.getInstance().liquidGlass,
      header: (): void => { this.header(); }
    })
  }

  build() {
    NavDestination() {
      WithTheme({ theme: ImmersiveTitleStyle.titleTheme(this.palette) }) {
        Column() {
          this.body()
        }
        .width('100%')
        .height('100%')
      }
    }
    .mode(NavDestinationMode.STANDARD)
    .hideBackButton(true)
    .hideToolBar(true)
    .systemTransition(this.reduceMotion ? NavigationSystemTransitionType.NONE : NavigationSystemTransitionType.DEFAULT)
    .title(
      { builder: (): void => { this.materialTitle(); }, height: 64 + this.topInset },
      ImmersiveTitleStyle.titleBarOptions(AppStateStore.getInstance().liquidGlass, true)
    )
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.page)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onBackPressed((): boolean => {
      this.onBack();
      return true;
    })
  }
}
