// LazyDataSource.ets — Reusable ArkUI IDataSource wrapper for virtualized LazyForEach lists & grids.

export class LexiLazyDataSource<T> implements IDataSource {
  private items: T[] = [];
  private listeners: DataChangeListener[] = [];
  private lastSignature: string = '';
  private virtual: ((index: number) => T) | null = null;
  private length: number = 0;

  totalCount(): number {
    return this.virtual ? this.length : this.items.length;
  }

  getData(index: number): T {
    return this.virtual ? this.virtual(index) : this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx: number = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  replaceAll(nextItems: T[], signature: string = ''): void {
    if (signature.length > 0 && signature === this.lastSignature && nextItems.length === this.items.length) {
      return;
    }
    this.lastSignature = signature;
    this.virtual = null;
    this.items = nextItems;
    this.reload();
  }

  replaceVirtual(count: number, itemAt: (index: number) => T): void {
    this.lastSignature = '';
    this.items = [];
    this.length = count;
    this.virtual = itemAt;
    this.reload();
  }

  private reload(): void {
    for (let i: number = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }
}
