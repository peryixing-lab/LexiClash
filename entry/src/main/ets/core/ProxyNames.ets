// A proxy and a group share one outbound namespace in mihomo.
// Keep a cursor per label so very large batches of identical labels remain linear.
export class ProxyNames {
  private next: Map<string, number> = new Map<string, number>();
  private taken: Set<string>;

  constructor(existing: string[] = []) {
    this.taken = new Set<string>(existing);
  }

  static forProfile(existing: string[] = []): ProxyNames {
    return new ProxyNames(['DIRECT', 'REJECT', 'REJECT-DROP', 'PASS', 'PASS-RULE', 'COMPATIBLE', 'GLOBAL'].concat(existing));
  }

  reserve(name: string): void {
    this.taken.add(name);
  }

  claim(name: string): string {
    let value: string = name;
    if (this.taken.has(name)) {
      let n: number = this.next.get(name) ?? 2;
      do {
        value = name + ' (' + n + ')';
        n++;
      } while (this.taken.has(value));
      this.next.set(name, n);
    }
    this.taken.add(value);
    return value;
  }
}
