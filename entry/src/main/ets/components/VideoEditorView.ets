import { LexiMotion } from '../common/LexiMotion';
import { DetailSegment, DetailTitleBar, SheetAction } from './DetailChrome';
import { common } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { WORKSPACE_TOOL_MAX_WIDTH, WorkspaceLayout } from '../common/WorkspaceLayout';
import { Radius, TypeScale } from '../common/DesignTokens';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { ImmersiveNavDestination } from './ImmersiveTitlePage';
import { AppStateStore } from '../store/AppStateStore';
import { VideoEditorService } from '../core/VideoEditorService';
import { VideoExportBackground } from '../core/VideoExportBackground';
import { LexiVideoSource, LexiVideoExportSnapshot, LexiVideoQuality, VideoEditingModel } from '../core/VideoEditingModel';

@Component
export struct VideoEditorView {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onBack: () => void = (): void => {};
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;

  private tr(zh: string, en: string): string {
    return AppStateStore.getInstance().localeLang === 'en_US' ? en : zh;
  }

  @State source: LexiVideoSource = VideoEditingModel.emptySource();
  @State exportState: LexiVideoExportSnapshot = VideoEditingModel.idle();
  @State startSeconds: number = 0;
  @State endSeconds: number = 1;
  @State quality: LexiVideoQuality = '720p';
  @State backgroundMode: boolean = false;
  @State canBackground: boolean = false;
  @State canTranscode: boolean = true;
  @State selecting: boolean = false;
  @State showResult: boolean = false;
  @State feedback: string = '';
  @State feedbackIsError: boolean = false;
  @State sourcePreview: image.PixelMap | undefined = undefined;
  @State resultPreview: image.PixelMap | undefined = undefined;
  @State sourceRenderKey: string = '';
  @State resultRenderKey: string = '';
  private videoController: VideoController = new VideoController();
  private resultVideoController: VideoController = new VideoController();
  private scroller: Scroller = new Scroller();
  private service: VideoEditorService = VideoEditorService.getInstance();
  private alive: boolean = true;
  private sourcePreviewToken: number = 0;
  private resultPreviewToken: number = 0;
  private lastResultUri: string = '';
  private listener: (state: LexiVideoExportSnapshot) => void = (state: LexiVideoExportSnapshot): void => {
    this.exportState = state;
    if (state.phase === 'completed' && state.outputUri.length > 0 && state.outputUri !== this.lastResultUri) {
      this.lastResultUri = state.outputUri;
      this.resultRenderKey = `${state.outputUri}#${Date.now()}`;
      this.loadResultThumbnail(state.outputUri);
    } else if (state.phase !== 'completed' && this.lastResultUri.length > 0) {
      this.lastResultUri = '';
      this.resultRenderKey = '';
      this.clearResultPreview();
    }
  };

  aboutToAppear(): void {
    this.alive = true;
    this.canTranscode = this.service.supportsTranscode();
    const existing: LexiVideoSource = this.service.getSource();
    this.source = existing;
    if (existing.uri.length > 0) {
      this.startSeconds = 0;
      this.endSeconds = this.roundTenths(Math.max(1, existing.durationMs / 1000));
      this.sourceRenderKey = `${existing.uri}#${Date.now()}`;
      this.loadSourceThumbnail(existing.uri);
    } else {
      this.endSeconds = 1;
    }
    this.service.subscribe(this.listener);
    VideoExportBackground.hasPermission().then((granted: boolean): void => {
      if (this.alive) { this.canBackground = granted; }
    });
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.service.unsubscribe(this.listener);
    this.stopPlayers();
    this.clearSourcePreview();
    this.clearResultPreview();
  }

  private roundTenths(seconds: number): number {
    return Math.round(seconds * 10) / 10;
  }

  private durationSeconds(): number {
    return this.source.durationMs / 1000;
  }

  private canAdjustRange(): boolean {
    return this.durationSeconds() > 1.05;
  }

  private stopPlayers(): void {
    try { this.videoController.stop(); } catch (_error) {}
    try { this.resultVideoController.stop(); } catch (_error) {}
  }

  private pausePlayers(): void {
    try { this.videoController.pause(); } catch (_error) {}
    try { this.resultVideoController.pause(); } catch (_error) {}
  }

  private clearSourcePreview(): void {
    this.sourcePreviewToken += 1;
    const old: image.PixelMap | undefined = this.sourcePreview;
    this.sourcePreview = undefined;
    if (old !== undefined) {
      try { old.release(); } catch (_error) {}
    }
  }

  private clearResultPreview(): void {
    this.resultPreviewToken += 1;
    const old: image.PixelMap | undefined = this.resultPreview;
    this.resultPreview = undefined;
    if (old !== undefined) {
      try { old.release(); } catch (_error) {}
    }
  }

  private loadSourceThumbnail(uri: string): void {
    this.clearSourcePreview();
    const token: number = this.sourcePreviewToken;
    this.service.createThumbnail(uri, 0).then((pixelMap: image.PixelMap | null): void => {
      if (pixelMap === null) { return; }
      if (!this.alive || token !== this.sourcePreviewToken) {
        try { pixelMap.release(); } catch (_error) {}
        return;
      }
      this.sourcePreview = pixelMap;
    });
  }

  private loadResultThumbnail(uri: string): void {
    this.clearResultPreview();
    const token: number = this.resultPreviewToken;
    this.service.createThumbnail(uri, 0).then((pixelMap: image.PixelMap | null): void => {
      if (pixelMap === null) { return; }
      if (!this.alive || token !== this.resultPreviewToken) {
        try { pixelMap.release(); } catch (_error) {}
        return;
      }
      this.resultPreview = pixelMap;
    });
  }

  private getAbilityContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private busy(): boolean { return VideoEditingModel.busy(this.exportState.phase) || this.selecting; }

  private acceptSource(source: LexiVideoSource): void {
    this.source = source;
    this.startSeconds = 0;
    this.endSeconds = this.roundTenths(source.durationMs / 1000);
    this.showResult = false;
    this.sourceRenderKey = `${source.uri}#${Date.now()}`;
    this.loadSourceThumbnail(source.uri);
  }

  private async choose(mode: 'gallery' | 'file' | 'example'): Promise<void> {
    this.feedback = '';
    this.feedbackIsError = false;
    this.selecting = true;
    try {
      this.stopPlayers();
      let selected: LexiVideoSource | null = null;
      if (mode === 'example') {
        selected = await this.service.openExample(this.getAbilityContext());
      } else if (mode === 'file') {
        selected = await this.service.chooseVideoFile(this.getAbilityContext());
      } else {
        selected = await this.service.chooseVideo(this.getAbilityContext());
      }
      if (selected !== null) { this.acceptSource(selected); }
    } catch (error) {
      this.feedback = (error as BusinessError).message || String(error);
      this.feedbackIsError = true;
    } finally {
      this.selecting = false;
    }
  }

  private async exportClip(): Promise<void> {
    this.feedback = '';
    this.feedbackIsError = false;
    this.showResult = false;
    try {
      this.pausePlayers();
      const startMs: number = Math.max(0, Math.round(this.startSeconds * 1000));
      const endMs: number = Math.min(this.source.durationMs, Math.round(this.endSeconds * 1000));
      await this.service.exportVideo(this.getAbilityContext(), {
        startMs: startMs,
        endMs: endMs,
        quality: this.quality,
        background: this.backgroundMode
      });
    } catch (error) {
      this.feedback = (error as BusinessError).message || String(error);
      this.feedbackIsError = true;
    }
  }

  private async save(): Promise<void> {
    this.feedback = '';
    this.feedbackIsError = false;
    try {
      if (await this.service.saveOutput(this.getAbilityContext())) {
        this.feedback = this.tr('视频已保存到你选择的位置', 'Saved to the selected location.');
        this.feedbackIsError = false;
      }
    } catch (error) {
      this.feedback = (error as BusinessError).message || String(error);
      this.feedbackIsError = true;
    }
  }

  private togglePreview(): void {
    this.stopPlayers();
    this.showResult = !this.showResult;
    this.scroller.scrollEdge(Edge.Top);
  }

  private previewMetaText(): string {
    if (this.showResult && this.exportState.phase === 'completed') {
      const width: number = this.exportState.outputWidth && this.exportState.outputWidth > 0
        ? this.exportState.outputWidth : this.source.width;
      const height: number = this.exportState.outputHeight && this.exportState.outputHeight > 0
        ? this.exportState.outputHeight : this.source.height;
      const durationMs: number = this.exportState.outputDurationMs && this.exportState.outputDurationMs > 0
        ? this.exportState.outputDurationMs
        : Math.max(0, this.exportState.actualEndMs - this.exportState.actualStartMs);
      return `${width} × ${height} · ${VideoEditingModel.time(durationMs)}`;
    }
    return `${this.source.width} × ${this.source.height} · ${VideoEditingModel.time(this.source.durationMs)}`;
  }

  @Builder
  header() {
    DetailTitleBar({
      palette: this.palette, immersive: this.liquidGlassEnabled,
      english: AppStateStore.getInstance().localeLang === 'en_US',
      titleText: this.tr('视频剪辑', 'Video trimmer'),
      onBack: (): void => { this.onBack(); }
    })
  }

  @Builder
  qualityOption(label: string, target: LexiVideoQuality) {
    DetailSegment({
      palette: this.palette, textLabel: label, selected: this.quality === target,
      onSelect: (): void => { this.quality = target; }
    }).layoutWeight(1).enabled(!this.busy())
  }

  @Builder
  sourceActions() {
    SheetAction({
      palette: this.palette, role: 'primary', available: !this.busy(),
      labelText: this.selecting ? this.tr('读取中…', 'Loading…') : this.tr('从相册选择', 'Choose from Gallery'),
      onPress: (): void => { this.choose('gallery'); }
    })
    Row({ space: 10 }) {
      SheetAction({
        palette: this.palette, labelText: this.tr('本地文件', 'Files'), available: !this.busy(),
        onPress: (): void => { this.choose('file'); }
      }).layoutWeight(1)
      SheetAction({
        palette: this.palette, labelText: this.tr('使用示例', 'Try sample'), available: !this.busy(),
        onPress: (): void => { this.choose('example'); }
      }).layoutWeight(1)
    }.width('100%')
  }

  @Builder
  body() {
    Scroll(this.scroller) {
      Column({ space: 18 }) {
        Column({ space: 14 }) {
          if (this.source.uri.length > 0) {
            if (this.showResult && this.exportState.outputUri.length > 0) {
              ForEach(
                [this.resultRenderKey],
                (_key: string) => {
                  Video({
                    src: this.exportState.outputUri,
                    previewUri: this.resultPreview,
                    controller: this.resultVideoController
                  })
                    .height(220).width('100%').controls(true).autoPlay(false).objectFit(ImageFit.Contain)
                    .backgroundColor(Color.Black).borderRadius(Radius.L)
                },
                (key: string): string => key
              )
            } else {
              ForEach(
                [this.sourceRenderKey],
                (_key: string) => {
                  Video({
                    src: this.source.uri,
                    previewUri: this.sourcePreview,
                    controller: this.videoController
                  })
                    .height(220).width('100%').controls(true).autoPlay(false).objectFit(ImageFit.Contain)
                    .backgroundColor(Color.Black).borderRadius(Radius.L)
                },
                (key: string): string => key
              )
            }
            Row({ space: 8 }) {
              Text(this.showResult ? this.tr('导出成片', 'Exported clip') : this.source.name).fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onSurface).layoutWeight(1)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.previewMetaText())
                .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
            }.width('100%')
          } else {
            Column({ space: 10 }) {
              Stack() {
                SymbolGlyph($r('sys.symbol.play_circle')).fontSize(36).fontColor([this.palette.primaryText])
              }.width(68).height(68).backgroundColor(this.palette.primarySoft).borderRadius(Radius.XL)
              .margin({ bottom: 6 }).accessibilityLevel('no')
              Text(this.tr('选择视频', 'Choose a video')).fontSize(TypeScale.TITLE_L)
                .fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface).textAlign(TextAlign.Center)
              Text(this.tr('选择起止时间，将片段另存为 MP4。\n原视频会完整保留。',
                'Choose the start and end times to save a new MP4. The original stays unchanged.'))
                .fontSize(TypeScale.BODY).fontColor(this.palette.onSurfaceVariant).textAlign(TextAlign.Center)
            }.padding({ top: 20, bottom: 16, left: 8, right: 8 }).width('100%')
          }
          this.sourceActions()
        }.width('100%').padding(ResponsiveLayout.cardPadding(this.windowWidthVp)).backgroundColor(this.palette.card).borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))

        if (this.source.uri.length > 0) {
          Column({ space: 12 }) {
            Row() {
              Text(this.tr('裁剪范围', 'Trim range')).fontSize(TypeScale.TITLE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface).layoutWeight(1)
              Text(Math.max(0, this.endSeconds - this.startSeconds).toFixed(1) + this.tr(' 秒', ' s')).fontSize(TypeScale.SUB).fontColor(this.palette.primaryText).fontFeature('"tnum" on')
            }.width('100%')
            Row() {
              Text(this.tr('开始', 'Start')).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
              Text(VideoEditingModel.time(this.startSeconds * 1000)).fontSize(TypeScale.BODY).fontColor(this.palette.onSurface)
            }.width('100%')
            Slider({
              value: this.startSeconds,
              min: 0,
              max: Math.max(0.1, this.roundTenths(this.durationSeconds() - 1)),
              step: 0.1
            })
              .selectedColor(this.palette.primary).blockColor(this.palette.primary)
              .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.liquidGlassEnabled))
              .enabled(!this.busy() && this.canAdjustRange())
              .onChange((position: number, _mode: SliderChangeMode): void => {
                const maxStart: number = Math.max(0, this.endSeconds - 1);
                this.startSeconds = this.roundTenths(Math.max(0, Math.min(position, maxStart)));
              })
            Row() {
              Text(this.tr('结束', 'End')).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
              Text(VideoEditingModel.time(this.endSeconds * 1000)).fontSize(TypeScale.BODY).fontColor(this.palette.onSurface)
            }.width('100%')
            Slider({
              value: this.endSeconds,
              min: 1,
              max: Math.max(1.1, this.roundTenths(this.durationSeconds())),
              step: 0.1
            })
              .selectedColor(this.palette.primary).blockColor(this.palette.primary)
              .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.liquidGlassEnabled))
              .enabled(!this.busy() && this.canAdjustRange())
              .onChange((position: number, _mode: SliderChangeMode): void => {
                const minEnd: number = Math.min(this.durationSeconds(), this.startSeconds + 1);
                this.endSeconds = this.roundTenths(Math.max(minEnd, Math.min(position, this.durationSeconds())));
              })
            Text(this.tr('起点会对齐到附近关键帧，导出后可查看实际范围。', 'The start snaps to a nearby keyframe. Check the exact range after export.'))
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).width('100%')
          }.width('100%').padding(20).backgroundColor(this.palette.card).borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))

          Column({ space: 14 }) {
            Text(this.tr('导出设置', 'Export settings')).fontSize(TypeScale.TITLE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface).width('100%')
            if (this.canTranscode) {
              Row({ space: 2 }) {
                this.qualityOption('720p', '720p')
                this.qualityOption('1080p', '1080p')
                this.qualityOption(this.tr('高画质', 'High'), 'original')
              }.width('100%').padding(4).backgroundColor(this.palette.block).borderRadius(Radius.M)
            } else {
              Column({ space: 6 }) {
                Row({ space: 8 }) {
                  Text(this.tr('原画无损直出（MP4）', 'Original quality (MP4)'))
                    .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.primaryText)
                }
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .backgroundColor(this.palette.primarySoft).borderRadius(Radius.M)
                Text(this.tr('当前设备不支持系统重编码，将保留原画质快速裁剪并重新封装为 MP4。', 'This device cannot re-encode video. The clip will be saved as an MP4 at the original quality.'))
                  .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).width('100%')
              }.width('100%').alignItems(HorizontalAlign.Start)
            }
            Divider().color(this.palette.divider)
            Row({ space: 12 }) {
              Column({ space: 4 }) {
                Text(this.tr('后台导出', 'Background export')).fontSize(TypeScale.BODY).fontColor(this.palette.onSurface)
                Text(this.canBackground ? this.tr('导出时可以切换到其他应用', 'You can switch apps during export.') : this.tr('后台导出待授权，当前支持前台导出', 'Background access is pending. Keep the app open during export.'))
                  .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Toggle({ type: ToggleType.Switch, isOn: this.backgroundMode }).selectedColor(this.palette.primary)
                .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.liquidGlassEnabled))
                .accessibilityText(this.tr('后台导出', 'Background export'))
                .enabled(this.canBackground && !this.busy()).onChange((enabled: boolean): void => { this.backgroundMode = enabled; })
            }.width('100%')
            if (this.canBackground && !this.backgroundMode) {
              Text(this.tr('前台导出时，请保持应用在前台直至完成。', 'Keep the app open until export finishes.')).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).width('100%')
            }
          }.width('100%').padding(20).backgroundColor(this.palette.card).borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))

          if (VideoEditingModel.busy(this.exportState.phase)) {
            Column({ space: 12 }) {
              Row() {
                Text(this.exportState.message).fontSize(TypeScale.BODY).fontColor(this.palette.onSurface).layoutWeight(1)
                Text(`${this.exportState.progress}%`).fontSize(TypeScale.BODY).fontColor(this.palette.primaryText).fontFeature('"tnum" on')
              }.width('100%')
              Progress({ value: this.exportState.progress, total: 100, type: ProgressType.Linear }).color(this.palette.primary).width('100%')
              Button() { Text(this.tr('取消导出', 'Cancel export')).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface) }
                .width('100%').height(44).backgroundColor(this.palette.block)
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => { this.service.cancel(); })
            }.width('100%').padding(20).backgroundColor(this.palette.card).borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
          } else {
            Button() { Text(this.tr('导出片段', 'Export clip')).fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onPrimary) }
              .width('100%').height(52).borderRadius(Radius.L).backgroundColor(this.palette.primary)
              .enabled(!this.selecting)
              .clickEffect(LexiMotion.press(this.reduceMotion || this.selecting))
              .onClick((): void => { this.exportClip(); })
          }
        }

        if (this.exportState.phase === 'completed') {
          Column({ space: 12 }) {
            Text(this.exportState.message || this.tr('片段已导出', 'Clip exported')).fontSize(TypeScale.TITLE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface).width('100%')
            Text(`${VideoEditingModel.time(this.exportState.actualStartMs)} — ${VideoEditingModel.time(this.exportState.actualEndMs)} · ${(this.exportState.outputBytes / 1048576).toFixed(2)} MB`)
              .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).width('100%')
            Row({ space: 10 }) {
              Button() { Text(this.showResult ? this.tr('查看原视频', 'View original') : this.tr('预览成片', 'Preview clip')).fontColor(this.palette.onSurface).fontSize(TypeScale.SUB) }
                .layoutWeight(1).height(44).backgroundColor(this.palette.block)
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => { this.togglePreview(); })
              Button() { Text(this.tr('另存为…', 'Save as…')).fontColor(this.palette.onPrimary).fontSize(TypeScale.SUB) }
                .layoutWeight(1).height(44).backgroundColor(this.palette.primary)
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => { this.save(); })
            }.width('100%')
          }.width('100%').padding(20).backgroundColor(this.palette.card).borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
        }
        if (this.feedback.length > 0 || this.exportState.phase === 'failed' || this.exportState.phase === 'cancelled') {
          Text(this.feedback || this.exportState.message).fontSize(TypeScale.SUB)
            .fontColor((this.feedbackIsError || this.exportState.phase === 'failed') ? this.palette.error : this.palette.onSurfaceVariant)
            .width('100%')
        }
      }
      .width('100%').constraintSize({
        maxWidth: WorkspaceLayout.useWorkspace(this.windowWidthVp, deviceInfo.deviceType)
          ? WORKSPACE_TOOL_MAX_WIDTH
          : ResponsiveLayout.readingMaxWidth(this.windowWidthVp)
      })
      .padding({ left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
        right: ResponsiveLayout.horizontalPadding(this.windowWidthVp), top: 10, bottom: 0 })
    }
    .width('100%').height('100%')
    .scrollBar(WorkspaceLayout.useWorkspace(this.windowWidthVp, deviceInfo.deviceType) ? BarState.Auto : BarState.Off)
    .align(Alignment.Top)
    .contentEndOffset(28 + this.bottomInset)
  }

  build() {
    ImmersiveNavDestination({
      palette: this.palette,
      immersiveEnabled: this.liquidGlassEnabled,
      scrollUnderTitle: false,
      header: (): void => { this.header(); },
      bodyContent: (): void => { this.body(); },
      onBackRequest: (): boolean => { this.onBack(); return true; }
    })
  }
}
