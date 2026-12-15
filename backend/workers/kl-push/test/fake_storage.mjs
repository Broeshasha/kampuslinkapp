// Fake Durable Object storage (key-value API) for the Outbox tests.
export class FakeStorage {
  constructor() { this.m = new Map(); this.alarm = null; }
  async get(k) { const v = this.m.get(k); return v === undefined ? undefined : structuredClone(v); }
  async put(k, v) { this.m.set(k, structuredClone(v)); }
  async delete(k) { for (const x of Array.isArray(k) ? k : [k]) this.m.delete(x); }
  async list({ prefix = '', limit = 1e9 } = {}) {
    const keys = [...this.m.keys()].filter((k) => k.startsWith(prefix)).sort().slice(0, limit);
    return new Map(keys.map((k) => [k, structuredClone(this.m.get(k))]));
  }
  async setAlarm(t) { this.alarm = t; }
  async getAlarm() { return this.alarm; }
}
