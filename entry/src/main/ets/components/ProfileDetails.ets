import { LexiMotion } from '../common/LexiMotion';
import { LengthMetrics } from '@kit.ArkUI';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { DetailValue, SheetAction, SheetHeading } from './DetailChrome';
import { ProfileMetricsView } from './ProfileMetricsView';
import { PresentationStyle } from '../common/PresentationStyle';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import type { ProfileSubscriptionModel, OverrideRuleItem } from '../core/CoreProtocol';
import { ProfileSummary } from '../core/ProfileSummary';
import { ProfileVersionInfo, ProfileVersions } from '../core/ProfileVersions';
import { localDateTime } from '../common/LocalTime';
import { SavedChoicePanel } from './SavedChoicePanel';
import { AppStateStore } from '../store/AppStateStore';

@Component
export struct ProfileDetails {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiWindowWidthVp') editorWidth: number = 390;
  @StorageProp('lexiWindowHeightVp') editorHeight: number = 800;
  @Prop profileId: string = '';
  @Prop english: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onClose: () => void = (): void => {};
  onCompare: (versionId: number) => void = (): void => {};
  private store: AppStateStore = AppStateStore.getInstance();
  @State private label: string = '';
  @State private listIndex: number = 0;
  @State private error: string = '';
  @State private profile: ProfileSubscriptionModel | null = null;
  @State private versions: ProfileVersionInfo[] = [];
  @State private expanded: boolean = false;
  @State private removing: boolean = false;
  onRegister: (request: () => void) => void = (_request: () => void): void => {};
  private originalIds: string[] = [];
  private refreshVersions: () => void = (): void => {
    const next: ProfileVersionInfo[] = this.store.getProfileVersions(this.profileId);
    if (this.versions.length !== next.length ||
      next.some((v: ProfileVersionInfo, i: number): boolean => this.versions[i].id !== v.id)) {
      this.versions = next;
    }
  };

  aboutToAppear(): void {
    this.originalIds = this.store.profiles.map((item: ProfileSubscriptionModel): string => item.id);
    this.listIndex = this.originalIds.indexOf(this.profileId);
    if (this.listIndex < 0) { this.onClose(); return; }
    this.profile = this.store.profiles[this.listIndex];
    this.label = this.profile.label;
    this.onRegister((): void => { this.requestClose(); });
    this.refreshVersions();
    this.store.subscribe(this.refreshVersions);
  }

  aboutToDisappear(): void {
    this.store.unsubscribe(this.refreshVersions);
  }

  private hasEdits(): boolean {
    return this.label !== this.profile?.label || this.listIndex !== this.originalIds.indexOf(this.profileId);
  }

  private requestClose(): void {
    if (this.removing) { return; }
    if (!this.hasEdits()) { this.onClose(); return; }
    this.getUIContext().showAlertDialog(PresentationStyle.discard(this.palette, this.english,
      this.english ? 'The name and position will stay as they were.' : '配置名称和顺序将保留修改前的内容。',
      (): void => { this.onClose(); }));
  }

  private compare(versionId: number): void {
    if (this.hasEdits()) {
      this.error = this.english ? 'Save or cancel your changes before comparing.' : '请先保存或取消名称、顺序的修改。';
      return;
    }
    this.onCompare(versionId);
  }

  private clearVersions(): void {
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: this.english ? 'Clear version history?' : '清空历史版本？',
      message: this.english ? 'The current profile stays in place. Old versions will no longer be available.' :
        '当前配置保持不变。清空后将无法恢复此配置的历史版本。',
      primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: { value: this.english ? 'Clear history' : '清空历史', action: (): void => {
        this.store.clearProfileVersions(this.profileId);
        this.expanded = false;
      } }
    }));
  }

  private save(): void {
    if (this.originalIds.length !== this.store.profiles.length ||
      this.originalIds.some((id: string, i: number): boolean => this.store.profiles[i].id !== id)) {
      this.error = this.english ? 'The list changed. Reopen the profile.' : '列表已变更，请重新打开配置详情。';
      return;
    }
    this.error = this.store.updateProfileDetails(this.profileId, this.label, this.listIndex);
    if (!this.error) { this.onClose(); }
  }

  private remove(): void {
    const active: boolean = this.store.isRunning && this.store.currentProfileId === this.profileId;
    const warning: string = active ? (this.english ? 'This may switch or stop the current connection.\n' :
      '删除可能切换配置或停止当前连接。\n') : '';
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: this.english ? 'Delete profile?' : '删除配置？',
      message: (this.profile?.label ?? '') + '\n' + warning + (this.english ?
        'This also removes local nodes, version history, the proxy chain and overrides saved only for this profile.' :
        '此配置中的本地节点、历史版本、代理链和仅对它生效的覆写规则也将删除。'),
      primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: { value: this.english ? 'Delete' : '确认删除', action: async (): Promise<void> => {
        if (this.store.profiles.some((p: ProfileSubscriptionModel): boolean => p.id === this.profileId && p.isUpdating)) {
          this.error = this.english ? 'Wait for the update to finish.' : '请等更新完成后再删除。';
          return;
        }
        this.removing = true;
        this.error = await this.store.deleteProfile(this.profileId);
        this.removing = false;
        if (!this.error) { this.onClose(); }
      } }
    }));
  }

  @Builder
  detailRow(title: string, value: string) {
    DetailValue({ palette: this.palette, labelText: title, valueText: value })
  }

  private syncTime(p: ProfileSubscriptionModel): string {
    const next: number = ProfileSummary.nextSync(p);
    if (next === 0) { return this.english ? 'Manual' : '手动更新'; }
    if (next <= Date.now()) { return this.english ? 'Due on next check' : '下次检查时更新'; }
    return ProfileSummary.dateTime(next);
  }

  @Builder
  summary(p: ProfileSubscriptionModel) {
    Column({ space: 10 }) {
      ProfileMetricsView({
        palette: this.palette, english: this.english,
        groups: p.groupsCount, proxies: p.proxiesCount, rules: p.rulesCount
      })
      Divider().color(this.palette.divider)
      if (p.sourceType === 'url' && p.totalBytes > 0) {
        ProfileMetricsView({
          palette: this.palette, english: this.english,
          usedBytes: p.usedUploadBytes + p.usedDownloadBytes, totalBytes: p.totalBytes,
          hasUsage: ProfileSummary.hasUsage(p)
        })
      }
      Column() {
        if (p.sourceType === 'url') {
          if (ProfileSummary.hasUsage(p)) {
            this.detailRow(this.english ? 'Upload / download' : '上传 / 下载',
              ThemeManager.formatBytes(p.usedUploadBytes) + ' / ' + ThemeManager.formatBytes(p.usedDownloadBytes))
            if (p.totalBytes > 0) {
              this.detailRow(this.english ? 'Remaining' : '剩余流量',
                ThemeManager.formatBytes(Math.max(0, p.totalBytes - p.usedUploadBytes - p.usedDownloadBytes)))
            }
          }
          if (p.expireTimestamp > 0) {
            DetailValue({
              palette: this.palette, labelText: ProfileSummary.expired(p) ? (this.english ? 'Expired' : '已到期') :
                (this.english ? 'Expires' : '到期时间'),
              valueText: ProfileSummary.dateTime(p.expireTimestamp * 1000),
              valueColor: ProfileSummary.expired(p) ? this.palette.error : this.palette.onSurface
            })
          }
          this.detailRow(this.english ? 'Last sync' : '上次同步', ProfileSummary.dateTime(p.lastUpdatedTimestamp ?? 0))
          this.detailRow(this.english ? 'Next sync' : '下次更新', this.syncTime(p))
          if (p.suggestedIntervalMinutes) {
            this.detailRow(this.english ? 'Suggested interval' : '服务端建议周期',
              ProfileSummary.interval(p.suggestedIntervalMinutes, this.english))
          }
        }
        if (p.lastEditedTimestamp || p.sourceType !== 'url') {
          this.detailRow(this.english ? 'Last modified' : '本地修改',
            ProfileSummary.dateTime(p.lastEditedTimestamp ?? p.lastUpdatedTimestamp ?? 0))
        }
        this.detailRow(this.english ? 'Profile overrides' : '专属覆写规则',
          String(this.store.overrideRules.filter((item: OverrideRuleItem): boolean => item.profileId === p.id).length))
      }.width('100%')
    }.width('100%').padding(16).backgroundColor(this.palette.block).borderRadius(Radius.L)
  }

  @Builder
  versionHistory() {
    Column({ space: 12 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 8 }) {
          Text((this.english ? 'Version history' : '历史版本') + '  ·  ' + this.versions.length)
            .layoutWeight(1).fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
          SymbolGlyph($r('sys.symbol.chevron_down'))
            .rotate({ angle: this.expanded ? 180 : 0 })
            .fontSize(14).fontColor([this.palette.onSurfaceVariant])
        }.width('100%')
      }
      .height(46).width('100%').padding(0).backgroundColor(Color.Transparent)
      .accessibilitySelected(this.expanded)
      .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
      .onClick((): void => {
        LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => { this.expanded = !this.expanded; });
      })
      if (this.expanded) {
        Column({ space: 12 }) {
          Text(this.english ? 'Saved in memory before changes, up to 3 per profile within a shared limit. Cleared on restart. Excluded from backups.' :
            '内容变更前自动记录，每份配置最多 3 个版本，所有配置共用有限内存。重启后清空，不写入备份。')
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).width('100%')
          ForEach(this.versions, (item: ProfileVersionInfo) => {
            Divider().color(this.palette.divider)
            Row({ space: 8 }) {
              Column({ space: 4 }) {
                Text(ProfileVersions.action(item.before, this.english)).width('100%')
                  .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
                Text(localDateTime(item.savedAt, true)).width('100%')
                  .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).fontFeature('"tnum" on')
                Text(item.nodes + (this.english ? ' nodes · ' : ' 节点 · ') + item.groups +
                  (this.english ? ' groups · ' : ' 组 · ') + item.rules + (this.english ? ' rules' : ' 规则'))
                  .width('100%').fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
              }.layoutWeight(1)
              Button(this.english ? 'Compare' : '比较').height(44).fontSize(TypeScale.SUB)
                .backgroundColor(this.palette.primarySoft).fontColor(this.palette.primaryText)
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => { this.compare(item.id); })
            }.width('100%')
          }, (item: ProfileVersionInfo): string => String(item.id))
          if (this.versions.length) {
            Button(this.english ? 'Clear history' : '清空历史版本').height(44).fontSize(TypeScale.SUB)
              .fontColor(this.palette.error).backgroundColor(Color.Transparent)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.clearVersions(); })
          }
        }
        .width('100%')
        .transition(LexiMotion.panel(this.reduceMotion))
      }
    }.width('100%').padding({ left: 14, right: 14, top: 4, bottom: this.expanded ? 12 : 4 })
    .backgroundColor(this.palette.block).borderRadius(Radius.L)
  }

  @Builder
  moveButton(up: boolean) {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(up ? $r('sys.symbol.arrow_up') : $r('sys.symbol.arrow_down'))
        .fontSize(17).fontWeight(FontWeight.Medium).fontColor([this.palette.primaryText])
    }
    .width(44).height(44).padding(0).backgroundColor(this.palette.primarySoft)
    .accessibilityText(up ? (this.english ? 'Move up' : '上移') : (this.english ? 'Move down' : '下移'))
    .enabled(up ? this.listIndex > 0 : this.listIndex + 1 < this.originalIds.length)
    .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
    .onClick((): void => { this.listIndex += up ? -1 : 1; })
  }

  build() {
    Flex({ direction: FlexDirection.Column, space: { main: LengthMetrics.vp(12) } }) {
      SheetHeading({
        palette: this.palette, english: this.english, titleText: this.english ? 'Profile details' : '配置详情',
        subtitle: this.profile ? ProfileSummary.kind(this.profile, this.english) + ' · ' +
          ProfileSummary.subtitle(this.profile, this.english) : '',
        canClose: !this.removing, onClose: (): void => { this.requestClose(); }
      }).flexShrink(0)
      Scroll() {
        Column({ space: 12 }) {
          Column({ space: 6 }) {
            Text(this.english ? 'Display name' : '显示名称')
              .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).width('100%')
            TextInput({ text: this.label, placeholder: this.english ? 'Profile name' : '配置名称' })
              .id('profile-display-name').width('100%').height(48).fontSize(TypeScale.BODY).borderRadius(Radius.M).fontColor(this.palette.onSurface)
              .placeholderColor(this.palette.onSurfaceVariant).backgroundColor(this.palette.block)
              .cancelButton({ style: CancelButtonStyle.INPUT }).maxLength(Math.max(80, this.profile?.label.length ?? 0))
              .onChange((value: string): void => { this.label = value; this.error = ''; })
              .onSubmit((): void => { this.save(); })
            if (this.profile?.sourceType === 'url' && this.profile?.suggestedLabel) {
              Row({ space: 8 }) {
                Text((this.english ? 'Suggested name · ' : '服务端建议名称 · ') + this.profile.suggestedLabel)
                  .layoutWeight(1).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
                Button(this.english ? 'Use name' : '填入').height(44).fontSize(TypeScale.SUB)
                  .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
                  .enabled(this.label !== this.profile.suggestedLabel)
                  .clickEffect(LexiMotion.press(this.reduceMotion))
                  .onClick((): void => {
                    this.label = this.profile?.suggestedLabel ?? this.label;
                    this.error = '';
                  })
              }
              .width('100%')
            }
          }
          if (this.originalIds.length > 1) {
            Row({ space: 8 }) {
              Text((this.english ? 'Position ' : '配置顺序  ') + (this.listIndex + 1) + ' / ' + this.originalIds.length)
                .fontSize(TypeScale.BODY).fontColor(this.palette.onSurface).fontFeature('"tnum" on').layoutWeight(1)
              this.moveButton(true)
              this.moveButton(false)
            }.width('100%')
          }
          if (this.profile) { this.summary(this.profile) }
          SavedChoicePanel({ profileId: this.profileId, english: this.english, palette: this.palette })
          this.versionHistory()
          SheetAction({
            palette: this.palette, role: 'destructive',
            labelText: this.removing ? (this.english ? 'Deleting…' : '删除中…') :
              (this.english ? 'Delete profile' : '删除配置'),
            onPress: (): void => { this.remove(); }
          })
        }.width('100%').padding({ top: 4, bottom: 6 })
      }.layoutWeight(ResponsiveLayout.isCompact(this.editorWidth) ? 1 : 0)
      .flexShrink(ResponsiveLayout.isCompact(this.editorWidth) ? 0 : 1)
      .width('100%').align(Alignment.Top).scrollBar(BarState.Auto)
      if (this.error) {
        Text(this.error).fontSize(TypeScale.SUB).fontColor(this.palette.error).width('100%').flexShrink(0)
      }
      Row({ space: 10 }) {
        SheetAction({
          palette: this.palette, labelText: this.english ? 'Cancel' : '取消',
          onPress: (): void => { this.requestClose(); }
        }).layoutWeight(1)
        SheetAction({
          palette: this.palette, role: 'primary', labelText: this.english ? 'Save' : '保存',
          available: this.label.trim().length > 0, onPress: (): void => { this.save(); }
        }).layoutWeight(1)
      }.width('100%').flexShrink(0)
    }.width('100%').height(ResponsiveLayout.isCompact(this.editorWidth) ? '100%' : 'auto')
    .constraintSize({ maxHeight: PresentationStyle.editorMaxHeight(this.editorWidth, this.editorHeight) })
    .padding({ left: 18, right: 18, top: 14, bottom: 24 }).enabled(!this.removing)
  }
}
