// Stable, locale-independent column widths for local event times and profile dates.
export function localDateTime(ms: number, seconds: boolean = false): string {
  if (!Number.isFinite(ms) || ms <= 0 || ms > 253402300799999) { return '—'; }
  const d: Date = new Date(ms);
  return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' +
    String(d.getDate()).padStart(2, '0') + ' ' + String(d.getHours()).padStart(2, '0') + ':' +
    String(d.getMinutes()).padStart(2, '0') + (seconds ? ':' + String(d.getSeconds()).padStart(2, '0') : '');
}
