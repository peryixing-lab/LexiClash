const wideCardStorage: LocalStorage = new LocalStorage();

@Entry(wideCardStorage)
@Component
struct YueyingWideCard {
  @LocalStorageProp('running') isRunning: boolean = false;
  @LocalStorageProp('transitioning') isTransitioning: boolean = false;
  @LocalStorageProp('mode') activeMode: string = 'rule';
  @LocalStorageProp('statusLabel') statusLabel: string = '未连接';
  @LocalStorageProp('nodeName') nodeName: string = '未选择节点';
  @LocalStorageProp('profileName') profileName: string = '未添加配置';
  @LocalStorageProp('trafficText') trafficText: string = '0 B';
  @LocalStorageProp('localeLang') localeLang: string = 'zh_CN';
  @LocalStorageProp('accentHex') accentHex: string = '';
  @LocalStorageProp('onAccentHex') onAccentHex: string = '';

  private accent(): ResourceColor {
    return this.accentHex.length === 7 ? this.accentHex : $r('app.color.widget_primary');
  }

  private accentSoft(): ResourceColor {
    return this.accentHex.length === 7 ? ('#24' + this.accentHex.substring(1)) : $r('app.color.widget_primary_soft');
  }

  private onAccent(): ResourceColor {
    return this.onAccentHex.length === 7 ? this.onAccentHex : $r('app.color.widget_on_primary');
  }

  private isEnglish(): boolean {
    return this.localeLang === 'en_US';
  }

  private openDashboard(): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        lexiAction: 'open_dashboard'
      }
    });
  }

  private triggerToggle(): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        lexiAction: 'toggle_vpn'
      }
    });
  }

  private switchMode(nextMode: string): void {
    postCardAction(this, {
      action: 'message',
      params: {
        action: 'set_mode',
        mode: nextMode
      }
    });
  }

  private triggerRefresh(): void {
    postCardAction(this, {
      action: 'message',
      params: {
        action: 'refresh'
      }
    });
  }

  @Builder
  modeChip(modeKey: string, zhLabel: string, enLabel: string) {
    Text(this.isEnglish() ? enLabel : zhLabel)
      .fontSize(12)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.activeMode === modeKey ? this.onAccent() : $r('app.color.widget_on_surface'))
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .height(30)
      .borderRadius(15)
      .backgroundColor(this.activeMode === modeKey ? this.accent() : $r('app.color.widget_block'))
      .onClick((): void => {
        this.switchMode(modeKey);
      })
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Row()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor(this.isRunning ? $r('app.color.widget_ok') : $r('app.color.widget_muted'))
            Text(this.isEnglish() ? 'Yueying' : '跃萤')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.widget_on_surface'))
            Text(this.statusLabel)
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.isRunning ? $r('app.color.widget_ok') : $r('app.color.widget_on_surface_variant'))
          }
          .alignItems(VerticalAlign.Center)

          Text(this.nodeName)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.widget_on_surface'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Text(`${this.profileName} · ${this.trafficText}`)
            .fontSize(11)
            .fontColor($r('app.color.widget_on_surface_variant'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row({ space: 8 }) {
          Button({ type: ButtonType.Circle, stateEffect: true }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(14)
              .fontColor([$r('app.color.widget_on_surface_variant')])
          }
          .width(34)
          .height(34)
          .backgroundColor($r('app.color.widget_block'))
          .onClick((): void => {
            this.triggerRefresh();
          })

          Button({ type: ButtonType.Capsule, stateEffect: true }) {
            Row({ space: 5 }) {
              SymbolGlyph(this.isRunning ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                .fontSize(14)
                .fontColor([this.isRunning ? this.onAccent() : $r('app.color.widget_on_surface')])
              Text(this.isTransitioning
                ? (this.isEnglish() ? '…' : '切换中')
                : (this.isRunning ? (this.isEnglish() ? 'Off' : '断开') : (this.isEnglish() ? 'On' : '连接')))
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.isRunning ? this.onAccent() : $r('app.color.widget_on_surface'))
            }
          }
          .height(36)
          .padding({ left: 12, right: 12 })
          .backgroundColor(this.isRunning ? this.accent() : $r('app.color.widget_block'))
          .onClick((): void => {
            this.triggerToggle();
          })
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)

      Row({ space: 8 }) {
        this.modeChip('rule', '规则', 'Rule')
        this.modeChip('global', '全局', 'Global')
        this.modeChip('direct', '直连', 'Direct')
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .backgroundColor($r('app.color.widget_bg'))
    .onClick((): void => {
      this.openDashboard();
    })
  }
}
