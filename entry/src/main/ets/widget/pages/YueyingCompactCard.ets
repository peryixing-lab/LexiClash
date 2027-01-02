const compactCardStorage: LocalStorage = new LocalStorage();

@Entry(compactCardStorage)
@Component
struct YueyingCompactCard {
  @LocalStorageProp('running') isRunning: boolean = false;
  @LocalStorageProp('transitioning') isTransitioning: boolean = false;
  @LocalStorageProp('modeLabel') modeLabel: string = '规则';
  @LocalStorageProp('statusLabel') statusLabel: string = '未连接';
  @LocalStorageProp('nodeName') nodeName: string = '未选择节点';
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

  private triggerToggle(): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        lexiAction: 'toggle_vpn'
      }
    });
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

  build() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Row({ space: 5 }) {
          Row()
            .width(8)
            .height(8)
            .borderRadius(4)
            .backgroundColor(this.isRunning ? $r('app.color.widget_ok') : $r('app.color.widget_muted'))
          Text(this.isEnglish() ? 'Yueying' : '跃萤')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.widget_on_surface'))
        }
        .alignItems(VerticalAlign.Center)

        Blank()

        Text(this.modeLabel)
          .fontSize(10)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.widget_on_surface'))
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .borderRadius(10)
          .backgroundColor(this.accentSoft())
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Column({ space: 2 }) {
        Text(this.statusLabel)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isRunning ? $r('app.color.widget_ok') : $r('app.color.widget_on_surface'))
          .maxLines(1)
        Text(this.nodeName)
          .fontSize(11)
          .fontColor($r('app.color.widget_on_surface_variant'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.trafficText)
          .fontSize(10)
          .fontColor($r('app.color.widget_on_surface_variant'))
          .maxLines(1)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)

      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Row({ space: 5 }) {
          SymbolGlyph(this.isRunning ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
            .fontSize(13)
            .fontColor([this.isRunning ? this.onAccent() : $r('app.color.widget_on_surface')])
          Text(this.isTransitioning
            ? (this.isEnglish() ? 'Working…' : '切换中…')
            : (this.isRunning ? (this.isEnglish() ? 'Disconnect' : '断开连接') : (this.isEnglish() ? 'Connect' : '一键连接')))
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.isRunning ? this.onAccent() : $r('app.color.widget_on_surface'))
        }
      }
      .width('100%')
      .height(34)
      .backgroundColor(this.isRunning ? this.accent() : $r('app.color.widget_block'))
      .onClick((): void => {
        this.triggerToggle();
      })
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
