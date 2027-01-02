// DesignTokens.ets — 统一字号 / 圆角规范

export class TypeScale {
  static readonly HERO: number = 34;     // 启动页/超大展示
  static readonly PAGE: number = 30;     // 主页面标题（Large Title）
  static readonly NUMBER: number = 26;   // 大指标数字
  static readonly TITLE_L: number = 22;  // 页面标题、次级大数字
  static readonly TITLE: number = 19;    // 面板/弹层标题
  static readonly HEADLINE: number = 17; // 卡片标题、列表主标题（Bold）
  static readonly BODY: number = 15;     // 正文、按钮文字
  static readonly SUB: number = 13;      // 次要信息
  static readonly CAPTION: number = 12;  // 说明、标签
  static readonly MICRO: number = 11;    // 坐标轴/徽标，最小字号
  static readonly TRACKING_DISPLAY: number = -0.4; // 大标题/大指标紧缩字距
  static readonly TRACKING_HEADING: number = -0.2; // 卡片/分组标题紧缩字距
}

export class Radius {
  static readonly XS: number = 6;
  static readonly S: number = 10;
  static readonly M: number = 14;
  static readonly L: number = 18;
  static readonly XL: number = 22;
  static readonly XXL: number = 26;
  static readonly SHEET: number = 28;
}
