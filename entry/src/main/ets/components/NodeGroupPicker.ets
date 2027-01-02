import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { AppStateStore } from '../store/AppStateStore';

// The first option follows the subscription order. Explicitly choosing the
// first group is different: that choice stays attached to the group's name.
@Component
export struct NodeGroupPicker {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop @Watch('refresh') groups: string[] = [];
  @Link selection: string;
  @State private query: string = '';
  @State private visible: string[] = [];

  aboutToAppear(): void { this.refresh(); }

  refresh(): void {
    const term: string = this.query.toLowerCase().trim();
    const matches: string[] = term ? this.groups.filter((group: string): boolean =>
      group.toLowerCase().includes(term)) : this.groups.slice();
    this.visible = [''].concat(matches);
  }

  private title(group: string): string {
    return group || (this.english ? 'Automatic · ' : '自动 · ') + (this.groups[0] ?? '');
  }

  private options(): SelectOption[] {
    return this.visible.map((group: string): SelectOption => {
      return { value: this.title(group) };
    });
  }

  private hint(): string {
    if (this.query.trim() && this.visible.length === 1) {
      return this.english ? 'No matches. Your destination is unchanged.' : '未找到匹配项，当前目标组未改变。';
    }
    if (this.selection) {
      return this.english ? 'Keep this group by name. Existing group filters still apply.' :
        '按名称保留目标组，组内原有的排除条件仍会生效。';
    }
    return this.english ? 'Automatic follows the first manual group. Choose a name to keep that group.' :
      '自动跟随首个手动组。选择具体组可按组名保留。';
  }

  build() {
    Column({ space: 5 }) {
      if (this.groups.length > 12) {
        TextInput({ text: this.query, placeholder: this.english ? 'Filter manual groups' : '筛选手动策略组' })
          .height(46).borderRadius(Radius.M).width('100%').fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
          .backgroundColor(this.palette.inset).placeholderColor(this.palette.onSurfaceVariant)
          .enableKeyboardOnFocus(false).cancelButton({ style: CancelButtonStyle.INPUT })
          .onChange((value: string): void => { this.query = value; this.refresh(); })
      }
      Row({ space: 8 }) {
        Text(this.english ? 'Add to' : '目标组').fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        Select(this.options())
          .id('import-target-group')
          .selected(this.visible.indexOf(this.selection)).value(this.title(this.selection))
          .layoutWeight(1).height(46).borderRadius(Radius.M)
          .backgroundColor(ImmersiveTitleStyle.selectBackground(this.palette, this.liquidGlassEnabled))
          .font({ size: TypeScale.SUB, weight: FontWeight.Medium }).fontColor(this.palette.onSurface)
          .optionFont({ size: TypeScale.SUB }).selectedOptionFont({ size: TypeScale.SUB })
          .menuSystemMaterial(ImmersiveTitleStyle.menuMaterial(this.palette, this.liquidGlassEnabled))
          .systemMaterial(ImmersiveTitleStyle.selectMaterial(
            this.palette, this.liquidGlassEnabled, this.reduceMotion
          ))
          .accessibilityDescription(this.english ? 'Import destination group' : '导入目标策略组')
          .onSelect((index: number, label: string): void => {
            if (index >= 0 && index < this.visible.length && this.title(this.visible[index]) === label) {
              this.selection = this.visible[index];
              this.query = '';
              this.refresh();
            }
          })
      }.width('100%')
      Text(this.hint()).width('100%').fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
    }.width('100%')
  }
}
