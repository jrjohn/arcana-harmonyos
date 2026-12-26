/** The reqres.in user API with a memory, for tests that run the app's real network code */
export interface Row { id: number; email: string; first_name: string; last_name: string; avatar: string }

type Options = { method: string; extraData?: string };
type Answer = { status: number; body: string };

export class FakeUserServer {
  users = new Map<number, Row>();
  /** "METHOD /path" of every write that reached the server */
  writes: string[] = [];
  /** Decides the answer to a write instead of the server; undefined lets the write through */
  onWrite: (request: string) => Answer | undefined = () => undefined;
  /** The connection breaks before the server hears anything */
  isUnreachable = false;
  /** Writes wait for this */
  gate: Promise<void> | undefined;
  private nextId = 100;

  constructor() {
    for (const [id, name] of [[1, 'Ada'], [2, 'Bob']] as [number, string][]) {
      this.users.set(id, { id, email: `${name.toLowerCase()}@server.test`, first_name: name, last_name: 'Test', avatar: '' });
    }
  }

  refuseWrites(status: number): void {
    this.onWrite = () => ({ status, body: '{"error":"no"}' });
  }

  acceptWrites(): void {
    this.onWrite = () => undefined;
  }

  emails(): string[] {
    return [...this.users.values()].map((u) => u.email).sort();
  }

  respond = async (url: string, options: Options): Promise<Answer> => {
    if (this.isUnreachable) throw new Error('Failed to connect to the server');
    const path = url.replace(/^.*?\/api/, '').replace(/\?.*$/, '');
    const id = Number(path.split('/')[2]);
    if (options.method === 'GET') {
      if (!id) {
        return { status: 200, body: JSON.stringify({ page: 1, per_page: 6, total: this.users.size, total_pages: 1, data: [...this.users.values()] }) };
      }
      return this.users.has(id) ? { status: 200, body: JSON.stringify({ data: this.users.get(id) }) } : { status: 404, body: '{}' };
    }

    const request = `${options.method} ${path}`;
    this.writes.push(request);
    await this.gate;
    const answer = this.onWrite(request);
    if (answer) return answer;
    if (options.method === 'POST') {
      const row = { ...JSON.parse(options.extraData!), id: this.nextId++ } as Row;
      this.users.set(row.id, row);
      return { status: 201, body: JSON.stringify({ ...row, id: String(row.id), createdAt: 'now' }) };
    }
    if (!this.users.has(id)) return { status: 404, body: '{}' };
    if (options.method === 'DELETE') {
      this.users.delete(id);
      return { status: 204, body: '' };
    }
    this.users.set(id, { ...JSON.parse(options.extraData!), id });
    return { status: 200, body: JSON.stringify({ ...this.users.get(id), updatedAt: 'now' }) };
  };
}
