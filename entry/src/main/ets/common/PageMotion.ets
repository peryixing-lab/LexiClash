import { curves, UIContext } from '@kit.ArkUI';

// Each path owns its layer. Two instances of the same route never share motion state.
export class PageLayer {
  move?: (x: number, opacity: number) => void;
  cover?: (covered: boolean) => void;
  canPop?: () => boolean;
  requestBack?: () => boolean;
  progress: number = 0;

  detach(): void {
    this.move = undefined;
    this.cover = undefined;
    this.canPop = undefined;
    this.requestBack = undefined;
    this.progress = 0;
  }
}

class BackDrag {
  front: PageLayer;
  back: PageLayer;
  width: number;
  deferred: boolean;

  constructor(front: PageLayer, back: PageLayer, width: number, deferred: boolean) {
    this.front = front;
    this.back = back;
    this.width = width;
    this.deferred = deferred;
  }
}

export class PageMotion {
  private static readonly pushSpring: curves.ICurve = curves.springMotion(0.30, 1, 0.06);
  private static readonly popSpring: curves.ICurve = curves.springMotion(0.25, 1, 0.06);
  private active?: NavigationTransitionProxy;
  private drag?: BackDrag;
  private generation: number = 0;
  readonly root: PageLayer = new PageLayer();

  static progress(distance: number, width: number): number {
    if (!Number.isFinite(distance) || !Number.isFinite(width) || width <= 0) { return 0; }
    return Math.max(0, Math.min(1, distance / width));
  }

  // A fast reversal cancels a long drag. A forward flick can finish before halfway.
  static shouldReturn(distance: number, velocity: number, width: number): boolean {
    if (!Number.isFinite(width) || width <= 0 || !Number.isFinite(distance) || distance < 18) { return false; }
    const speed: number = Number.isFinite(velocity) ? Math.max(-2, Math.min(2, velocity / width)) : 0;
    return PageMotion.progress(distance, width) + speed * 0.35 >= 0.4665;
  }

  static canStart(dx: number, dy: number): boolean {
    return dx > 0 && dx > Math.abs(dy) * 1.4;
  }

  // The previous surface remains visible during a drag, but only the top
  // destination should accept input or expose its content to a screen reader.
  willShow(from: NavDestinationContext | NavBar, to: NavDestinationContext | NavBar): void {
    this.cancel();
    const previous: PageLayer | undefined = from === 'navBar' ? this.root : from.pathInfo.param as PageLayer | undefined;
    const next: PageLayer | undefined = to === 'navBar' ? this.root : to.pathInfo.param as PageLayer | undefined;
    if (previous instanceof PageLayer) { previous.cover?.(true); }
    if (next instanceof PageLayer) { next.cover?.(false); }
  }

  private surface(info: NavContentInfo): PageLayer | undefined {
    if (info.index === -1) { return this.root; }
    return info.param instanceof PageLayer ? info.param : undefined;
  }

  private position(front: PageLayer, back: PageLayer, progress: number, wide: boolean): void {
    front.move?.(progress * (wide ? 8 : 100), wide ? 1 - progress : 1);
    back.move?.((progress - 1) * (wide ? 2 : 30), 1 - 0.09 * (1 - progress));
  }

  transition(context: UIContext, from: NavContentInfo, to: NavContentInfo, operation: NavigationOperation,
    reduced: boolean, width: number): NavigationAnimatedTransition | undefined {
    if (reduced || operation === NavigationOperation.REPLACE) { return undefined; }
    const push: boolean = operation === NavigationOperation.PUSH;
    const front: PageLayer | undefined = this.surface(push ? to : from);
    const back: PageLayer | undefined = this.surface(push ? from : to);
    if (!front || !back || front === back) { return undefined; }
    const start: number = push ? 1 : front.progress;
    const wide: boolean = width >= 720 && (push || !start);
    let current: NavigationTransitionProxy | undefined;
    return {
      transition: (proxy: NavigationTransitionProxy): void => {
        current = proxy;
        this.active = proxy;
        this.position(front, back, start, wide);
        context.animateTo({
          curve: push ? PageMotion.pushSpring : PageMotion.popSpring,
          onFinish: (): void => {
            if (this.active === proxy) { proxy.finishTransition(); }
          }
        }, (): void => { this.position(front, back, push ? 0 : 1, wide); });
      },
      onTransitionEnd: (): void => {
        if (!current || current !== this.active) { return; }
        this.active = undefined;
        front.progress = 0;
        front.move?.(0, 1);
        back.move?.(0, 1);
      }
    };
  }

  ready(stack: NavPathStack): boolean {
    return !this.active && !this.drag && stack.size() > 0 &&
      stack.getParamByIndex(stack.size() - 1) instanceof PageLayer;
  }

  start(stack: NavPathStack, width: number, reduced: boolean, distance: number): void {
    if (!this.ready(stack) || !Number.isFinite(width) || width <= 0) { return; }
    const top: number = stack.size() - 1;
    const front: PageLayer = stack.getParamByIndex(top) as PageLayer;
    const back: PageLayer = top === 0 ? this.root : stack.getParamByIndex(top - 1) as PageLayer;
    if (!(back instanceof PageLayer) || !front.move || !back.move || !front.requestBack) { return; }
    this.generation++;
    this.drag = new BackDrag(front, back, width, reduced || front.canPop?.() === false);
    this.update(distance);
  }

  // No animation or stack mutations while the finger is down.
  update(distance: number): void {
    const drag: BackDrag | undefined = this.drag;
    if (!drag || drag.deferred) { return; }
    drag.front.progress = PageMotion.progress(distance, drag.width);
    this.position(drag.front, drag.back, drag.front.progress, false);
  }

  end(context: UIContext, stack: NavPathStack, distance: number, velocity: number): void {
    const drag: BackDrag | undefined = this.drag;
    if (!drag) { return; }
    const samePage: boolean = stack.size() > 0 && stack.getParamByIndex(stack.size() - 1) === drag.front;
    if (!samePage) { this.cancel(); return; }
    this.update(distance);
    if (PageMotion.shouldReturn(distance, velocity, drag.width)) {
      // The toolbar back action owns dirty forms, nested screens and async operations.
      this.drag = undefined;
      drag.front.requestBack?.();
      if (stack.size() === 0 || stack.getParamByIndex(stack.size() - 1) !== drag.front) { return; }
      this.drag = drag;
    }
    this.cancel(context);
  }

  cancel(context?: UIContext): void {
    const request: number = ++this.generation;
    const drag: BackDrag | undefined = this.drag;
    this.drag = undefined;
    if (!drag || drag.deferred) { return; }
    drag.front.progress = 0;
    if (!context) {
      drag.front.move?.(0, 1);
      drag.back.move?.(0, 1);
      return;
    }
    context.animateTo({
      curve: PageMotion.popSpring,
      onFinish: (): void => {
        if (request === this.generation) { drag.back.move?.(0, 1); }
      }
    }, (): void => { this.position(drag.front, drag.back, 0, false); });
  }
}
