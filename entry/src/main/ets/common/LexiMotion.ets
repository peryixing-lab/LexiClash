import { curves, FrameCallback, UIContext } from '@kit.ArkUI';

export interface SectionEntry {
  duration: number;
  opacity: number;
  scale: number;
  x: number;
  y: number;
}

// Durations are in ms. Navigation moves the content, leaving its controls in place.
export class LexiMotion {
  static readonly SELECTION: number = 145;
  static readonly DISCLOSURE: number = 200;
  static readonly DOCK: number = 190;
  static readonly LAUNCH_EXIT: number = 155;
  private static readonly settle: curves.ICurve = curves.cubicBezierCurve(0.2, 0.78, 0.24, 1);
  private static readonly arrive: curves.ICurve = curves.cubicBezierCurve(0.18, 0.88, 0.28, 1.075);
  private static readonly alertSpring: curves.ICurve = curves.springMotion(0.275, 1, 0.06);
  private static readonly coverSpring: curves.ICurve = curves.springMotion(0.32, 1, 0.08);
  private static readonly tabSpring: curves.ICurve = curves.springMotion(0.29, 0.78, 0.07);
  private static readonly leave: curves.ICurve = curves.cubicBezierCurve(0.4, 0, 0.85, 0.65);
  private static readonly small: ClickEffect = { level: ClickEffectLevel.LIGHT, scale: 0.955 };
  private static readonly regular: ClickEffect = { level: ClickEffectLevel.LIGHT, scale: 0.975 };
  private static readonly wide: ClickEffect = { level: ClickEffectLevel.LIGHT, scale: 0.989 };

  // Commands outside build() (opening a dialog or pushing a route) read the live preference.
  static reduced(): boolean {
    return AppStorage.get<boolean>('lexiReduceMotion') === true;
  }

  static timing(duration: number, reduced: boolean = false): AnimateParam {
    return { duration: reduced ? 0 : duration, curve: LexiMotion.settle };
  }

  static selection(reduced: boolean): AnimateParam {
    return LexiMotion.timing(LexiMotion.SELECTION, reduced);
  }

  // ArkUI owns cancellation on a scroll, a drag outside the button or a second touch.
  static press(reduced: boolean, kind: 'icon' | 'button' | 'row' = 'button'): ClickEffect | null {
    if (reduced) { return null; }
    if (kind === 'icon') { return LexiMotion.small; }
    return kind === 'row' ? LexiMotion.wide : LexiMotion.regular;
  }

  // Use a physical spring only on the small indicator and icon. ArkUI can carry velocity
  // into a second tap. A zero-duration regular curve also stops a spring in reduced motion.
  static tabSelection(reduced: boolean): AnimateParam {
    return reduced ? LexiMotion.timing(0) : { curve: LexiMotion.tabSpring };
  }

  static tabIcon(active: boolean, reduced: boolean): ScaleOptions {
    const factor: number = active && !reduced ? 1.085 : 1;
    return { x: factor, y: factor };
  }

  static indicatorOffset(selected: number, slot: number = 0): string {
    return ((selected - slot) * 100).toString() + '%';
  }

  static section(from: number, to: number, workspace: boolean, reduced: boolean): SectionEntry {
    if (reduced || from === to) { return { duration: 0, opacity: 1, scale: 1, x: 0, y: 0 }; }
    const direction: number = to > from ? 1 : -1;
    if (workspace) { return { duration: 205, opacity: 0.8, scale: 0.994, x: 0, y: direction * 10 }; }
    return { duration: 235, opacity: 0.72, scale: 0.984, x: direction * 16, y: 0 };
  }

  static entryTiming(duration: number): AnimateParam {
    return { duration: duration, curve: LexiMotion.arrive };
  }

  // Only for a user-driven change in the size of a bounded disclosure.
  static disclose(context: UIContext, reduced: boolean, update: () => void): void {
    if (reduced) { update(); return; }
    context.animateTo(LexiMotion.timing(LexiMotion.DISCLOSURE), update);
  }

  static navigation(reduced: boolean, width: number): NavigationSystemTransitionType {
    if (reduced) { return NavigationSystemTransitionType.NONE; }
    return width >= 720 ? NavigationSystemTransitionType.FADE : NavigationSystemTransitionType.DEFAULT;
  }

  // A dialog settles down to its reading size. Fade in place on dismissal, so
  // dismissing an alert during its entrance never starts a second zoom.
  static dialog(reduced: boolean): TransitionEffect {
    if (reduced) { return TransitionEffect.IDENTITY; }
    const width: number = AppStorage.get<number>('lexiWindowWidthVp') ?? 390;
    const start: number = width >= 600 ? 1.16 : 1.08;
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0).combine(TransitionEffect.scale({ x: start, y: start }))
        .animation({ curve: LexiMotion.alertSpring }),
      TransitionEffect.opacity(0).animation({ duration: 155, curve: LexiMotion.settle })
    );
  }

  static actionSheet(reduced: boolean): TransitionEffect {
    if (reduced) { return TransitionEffect.IDENTITY; }
    const width: number = AppStorage.get<number>('lexiWindowWidthVp') ?? 390;
    if (width >= 600) {
      return LexiMotion.dialog(false);
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0).combine(TransitionEffect.translate({ y: 28 }))
        .animation({ curve: LexiMotion.alertSpring }),
      TransitionEffect.opacity(0).combine(TransitionEffect.translate({ y: 18 }))
        .animation({ duration: 155, curve: LexiMotion.settle })
    );
  }

  // Inline pop-out panels, dropdown filters and expandable cards.
  static panel(reduced: boolean): TransitionEffect {
    if (reduced) { return TransitionEffect.IDENTITY; }
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0)
        .combine(TransitionEffect.scale({ x: 0.97, y: 0.97 }).combine(TransitionEffect.translate({ y: -8 })))
        .animation(LexiMotion.entryTiming(200)),
      TransitionEffect.opacity(0)
        .combine(TransitionEffect.translate({ y: -6 }))
        .animation({ duration: 145, curve: LexiMotion.leave })
    );
  }

  // Top-right anchored floating popover window.
  static popover(reduced: boolean): TransitionEffect {
    if (reduced) { return TransitionEffect.IDENTITY; }
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0)
        .combine(TransitionEffect.scale({ x: 0.92, y: 0.92, centerX: '88%', centerY: '0%' })
          .combine(TransitionEffect.translate({ y: -8 })))
        .animation({ curve: LexiMotion.alertSpring }),
      TransitionEffect.opacity(0)
        .combine(TransitionEffect.scale({ x: 0.95, y: 0.95, centerX: '88%', centerY: '0%' })
          .combine(TransitionEffect.translate({ y: -6 })))
        .animation({ duration: 145, curve: LexiMotion.leave })
    );
  }

  static backdropScale(coverage: number, reduced: boolean, wide: boolean): number {
    if (reduced || !Number.isFinite(coverage)) { return 1; }
    return 1 - (wide ? 0.008 : 0.026) * Math.max(0, Math.min(1, coverage));
  }

  static backdropTiming(): AnimateParam {
    return { curve: LexiMotion.coverSpring };
  }

  // Animate the incoming step inside a sheet, leaving the native drag handle and title in place.
  static step(reduced: boolean, back?: boolean): TransitionEffect {
    if (reduced) { return TransitionEffect.IDENTITY; }
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0.65).combine(TransitionEffect.translate({
        x: back === undefined ? 0 : (back ? -14 : 14), y: back === undefined ? 6 : 0
      }))
        .animation(LexiMotion.entryTiming(back === undefined ? 175 : 205)), TransitionEffect.IDENTITY);
  }

  static dock(reduced: boolean): TransitionEffect {
    if (reduced) { return TransitionEffect.IDENTITY; }
    return TransitionEffect.asymmetric(
      TransitionEffect.opacity(0).combine(TransitionEffect.translate({ y: 10 }))
        .animation(LexiMotion.timing(LexiMotion.DOCK)),
      TransitionEffect.opacity(0).combine(TransitionEffect.translate({ y: 6 }))
        .animation({ duration: 125, curve: LexiMotion.leave })
    );
  }

  static launch(reduced: boolean): TransitionEffect {
    if (reduced) { return TransitionEffect.IDENTITY; }
    return TransitionEffect.asymmetric(TransitionEffect.IDENTITY,
      TransitionEffect.opacity(0).animation(LexiMotion.timing(LexiMotion.LAUNCH_EXIT)));
  }
}

// Start after ArkUI has mounted a newly visited tab, including a lazily built first page.
class SectionFrame extends FrameCallback {
  private run: () => void;

  constructor(run: () => void) {
    super();
    this.run = run;
  }

  onFrame(_frameTime: number): void { this.run(); }
}

// Each window owns its pending frame. A new selection supersedes the previous one,
// even when a rapid A → B → A gesture revisits the same destination.
export class SectionAnimator {
  private generation: number = 0;

  cancel(): void { this.generation++; }

  settle(context: UIContext, entry: SectionEntry, finish: () => void): void {
    const request: number = ++this.generation;
    if (entry.duration === 0) { finish(); return; }
    context.postFrameCallback(new SectionFrame((): void => {
      if (request !== this.generation) { return; }
      context.animateTo(LexiMotion.entryTiming(entry.duration), finish);
    }));
  }
}
