/**
 * README "Offline changes": starts the app's real AppContainer with its real network code against
 * a fake server and checks what the server ends up with, and what the user sees.
 */
import { describe, it, expect, beforeEach, afterEach, jest } from '@jest/globals';
import { device, resetDevice, rawRows } from '../scripts/harmony-kits-fake';
import { FakeUserServer } from './fakeUserServer';

jest.mock('@kit.ArkData', () =>
  (jest.requireActual('../scripts/harmony-kits-fake') as { harmonyKits: () => object }).harmonyKits());

let app: any;
let users: any;
let server: FakeUserServer;

/** Starts a new app process on the same device */
async function launch(): Promise<void> {
  await app?.dispose();
  jest.resetModules();
  device().restart();
  device().respond = server.respond;
  app = require('../entry/src/main/ets/core/di/AppContainer').AppContainer.getInstance();
  await app.initialize({});
  users = app.getUserService();
  await settle();
}

async function settle(): Promise<void> {
  for (let i = 0; i < 400; i++) await new Promise((resolve) => { setImmediate(resolve); });
}

const editedAda = { id: 1, email: 'ada@new.test', firstName: 'Augusta', lastName: 'King', avatar: 'https://new.test/ada.png' };
const editedRow = { id: 1, email: 'ada@new.test', first_name: 'Augusta', last_name: 'King', avatar: 'https://new.test/ada.png' };
const grace = { email: 'grace@new.test', firstName: 'Grace', lastName: 'Hopper', avatar: 'https://new.test/grace.png' };

const list = async (): Promise<any[]> => (await users.getUsers(1, true)).value.users;
const emails = async () => (await list()).map((u) => u.email).sort();
const waiting = () => app.getSyncManager().getState().pendingCount;
const refused = async (): Promise<any[]> => (await users.getRefusedChanges()).value;
const sync = async () => { await app.getSyncManager().triggerSync(); await settle(); };

async function goOnline(): Promise<void> {
  device().setOnline(true);
  await settle();
}

beforeEach(async () => {
  resetDevice();
  jest.spyOn(console, 'error').mockImplementation(() => undefined);
  server = new FakeUserServer();
  await launch();
  await list();
});
afterEach(async () => {
  jest.useRealTimers();
  await app?.dispose();
  app = undefined;
  jest.restoreAllMocks();
});

describe('offline changes reach the server', () => {
  it('sends an offline edit with every field when the connection returns', async () => {
    device().setOnline(false);
    expect((await users.updateUser(editedAda)).isSuccess).toBe(true);
    expect(server.writes).toEqual([]);

    await goOnline();
    expect(server.users.get(1)).toEqual(editedRow);
    expect(waiting()).toBe(0);
    expect(await emails()).toEqual(['ada@new.test', 'bob@server.test']);
  });

  it('sends an offline edit after a restart of the app', async () => {
    device().setOnline(false);
    await users.updateUser(editedAda);
    device().setOnline(true, false);
    await launch();
    expect(server.users.get(1)).toEqual(editedRow);
  });

  it('sends an offline edit when the app comes to the foreground', async () => {
    device().setOnline(false);
    await users.updateUser(editedAda);
    device().setOnline(true, false);
    await app.onForeground();
    await settle();
    expect(server.users.get(1)).toEqual(editedRow);
  });

  it('sends an offline creation with every field and lists the user once', async () => {
    device().setOnline(false);
    const created = (await users.createUser(grace)).value;
    expect((await users.getUserById(created.id)).value.email).toBe('grace@new.test');
    await goOnline();
    expect(server.users.get(100)).toEqual({
      id: 100, email: 'grace@new.test', first_name: 'Grace', last_name: 'Hopper', avatar: 'https://new.test/grace.png',
    });
    expect(await emails()).toEqual(['ada@server.test', 'bob@server.test', 'grace@new.test']);
    // A screen that still shows the first id
    expect((await users.getUserById(created.id)).value.id).toBe(100);
  });

  it('sends an offline deletion; the user does not come back', async () => {
    device().setOnline(false);
    await users.deleteUser(1);
    expect(await emails()).toEqual(['bob@server.test']);
    expect((await users.searchUsers('ada')).value).toEqual([]);
    await goOnline();
    expect(server.emails()).toEqual(['bob@server.test']);
    expect(await emails()).toEqual(['bob@server.test']);
  });

  it.each([408, 425, 429, 500, 503])('a deletion answered with %i is still a deletion afterwards', async (status) => {
    server.refuseWrites(status);
    expect((await users.deleteUser(1)).isSuccess).toBe(true);
    for (let i = 0; i < 5; i++) await sync();
    expect(await emails()).toEqual(['bob@server.test']);
    expect(waiting()).toBe(1);

    server.acceptWrites();
    await sync();
    expect(server.emails()).toEqual(['bob@server.test']);
    expect(new Set(server.writes)).toEqual(new Set(['DELETE /users/1']));
  });

  it('server data does not overwrite unsent changes', async () => {
    server.refuseWrites(503);
    await users.updateUser(editedAda);
    await users.deleteUser(2);
    await users.createUser(grace);
    expect(await emails()).toEqual(['ada@new.test', 'grace@new.test']);
    expect((await users.getUserById(1)).value.email).toBe('ada@new.test');
    expect((await users.getUserById(2)).isFailure).toBe(true);
    // Straight from the server, as another caller could do it
    await app.getUserRepository().fetchUserFromNetwork(1);
    expect((await app.getUserRepository().fetchUserFromNetwork(2)).isFailure).toBe(true);
    device().setOnline(false);
    expect(await emails()).toEqual(['ada@new.test', 'grace@new.test']);
  });

  it('loading the list sends unsent changes first', async () => {
    device().setOnline(false);
    await users.updateUser(editedAda);
    device().setOnline(true, false);
    await list();
    expect(server.users.get(1)).toEqual(editedRow);
  });

  it('an unreachable server counts as no connection', async () => {
    server.isUnreachable = true;
    expect((await users.updateUser(editedAda)).isSuccess).toBe(true);
    await users.deleteUser(2);
    expect(waiting()).toBe(2);
    server.isUnreachable = false;
    await sync();
    expect(server.users.get(1)).toEqual(editedRow);
    expect(server.emails()).toEqual(['ada@new.test']);
  });

  it('editing a user created offline changes what is created', async () => {
    device().setOnline(false);
    const created = (await users.createUser(grace)).value;
    await users.updateUser({ ...grace, id: created.id, email: 'hopper@new.test' });
    await goOnline();
    expect(server.writes).toEqual(['POST /users']);
    expect(server.users.get(100)!.email).toBe('hopper@new.test');
  });

  it('a user created and deleted offline is not sent', async () => {
    device().setOnline(false);
    const created = (await users.createUser(grace)).value;
    expect((await users.deleteUser(created.id)).isSuccess).toBe(true);
    expect(waiting()).toBe(0);
    await goOnline();
    expect(server.writes).toEqual([]);
    expect(await emails()).toEqual(['ada@server.test', 'bob@server.test']);
  });

  it.each(['edit', 'delete'])('an %s while the creation is being sent follows the user to the id of the server', async (change) => {
    let open: () => void = () => undefined;
    server.gate = new Promise((resolve) => { open = resolve; });
    const creation = users.createUser(grace);
    await settle();
    expect(server.writes).toEqual(['POST /users']);
    const localId = (await users.searchUsers('grace')).value[0].id;
    const later = change === 'edit'
      ? users.updateUser({ ...grace, id: localId, email: 'hopper@new.test' }) : users.deleteUser(localId);
    await settle();
    open();
    expect((await later).isSuccess).toBe(true);
    await creation;
    await settle();

    expect(server.writes).toEqual(['POST /users', change === 'edit' ? 'PUT /users/100' : 'DELETE /users/100']);
    expect(server.emails()).toEqual(change === 'edit'
      ? ['ada@server.test', 'bob@server.test', 'hopper@new.test'] : ['ada@server.test', 'bob@server.test']);
    expect(await emails()).toEqual(server.emails());
    expect(waiting()).toBe(0);
  });

  it('a newer edit made while the first one is being sent is sent too', async () => {
    let open: () => void = () => undefined;
    server.gate = new Promise((resolve) => { open = resolve; });
    const first = users.updateUser({ ...editedAda, email: 'first@new.test' });
    await settle();
    const second = users.updateUser(editedAda);
    await settle();
    open();
    await Promise.all([first, second]);
    expect(server.writes).toEqual(['PUT /users/1', 'PUT /users/1']);
    expect(server.users.get(1)).toEqual(editedRow);
    expect(await emails()).toEqual(['ada@new.test', 'bob@server.test']);
  });

  it('online writes are sent exactly once', async () => {
    const created = (await users.createUser(grace)).value;
    expect(created.id).toBe(100);
    await users.updateUser(editedAda);
    await users.deleteUser(100);
    await settle();
    expect(server.writes).toEqual(['POST /users', 'PUT /users/1', 'DELETE /users/100']);
  });

  it('several triggers at once send a change once', async () => {
    device().setOnline(false);
    await users.updateUser(editedAda);
    await users.createUser(grace);
    device().setOnline(true, false);
    const repository = app.getUserRepository();
    await Promise.all([repository.sendPendingChanges(), users.getUsers(1, true), repository.sendPendingChanges(), sync()]);
    expect(server.writes.sort()).toEqual(['POST /users', 'PUT /users/1']);
  });

  it('deleting a user the server no longer has is done', async () => {
    server.users.delete(1);
    expect((await users.deleteUser(1)).isSuccess).toBe(true);
    expect(waiting()).toBe(0);
    expect(await refused()).toEqual([]);
  });

  it('an accepted edit with an answer that cannot be read is done', async () => {
    server.onWrite = () => ({ status: 204, body: '' });
    expect((await users.updateUser(editedAda)).value.email).toBe('ada@new.test');
    expect(waiting()).toBe(0);
  });

  it('tries again on a timer that slows down, also without a connection event', async () => {
    jest.useFakeTimers({ doNotFake: ['setImmediate', 'nextTick', 'queueMicrotask'] });
    server.refuseWrites(503);
    await users.updateUser(editedAda);
    await settle();
    const attempts = async (ms: number) => {
      const before = server.writes.length;
      jest.advanceTimersByTime(ms);
      await settle();
      return server.writes.length - before;
    };
    expect(await attempts(29000)).toBe(0);
    expect(await attempts(1000)).toBeGreaterThan(0);
    expect(await attempts(59000)).toBe(0);
    expect(await attempts(1000)).toBeGreaterThan(0);
    server.acceptWrites();
    await attempts(120000);
    expect(server.users.get(1)).toEqual(editedRow);
    const done = server.writes.length;
    await attempts(900000);
    expect(server.writes).toHaveLength(done);
  });
});

describe('refused changes are kept for the user', () => {
  const refuseEdit = async (status = 422) => {
    server.refuseWrites(status);
    const result = await users.updateUser(editedAda);
    expect(result.isFailure).toBe(true);
    expect(result.error.userMessage).toContain('kept in the user list');
    await settle();
  };

  it.each([400, 401, 403, 404, 409, 422])('%i is reported, kept over a restart and not sent again', async (status) => {
    await refuseEdit(status);
    for (let i = 0; i < 3; i++) await sync();
    await launch();
    await sync();

    expect(server.writes).toEqual(['PUT /users/1']);
    expect(waiting()).toBe(0);
    const changes = await refused();
    expect(changes).toHaveLength(1);
    expect(changes[0]).toMatchObject({ operation: 'update', reason: `HTTP ${status}`, user: { email: 'ada@new.test' } });
    expect(await emails()).toEqual(['ada@new.test', 'bob@server.test']);
  });

  it('does not hold up other changes', async () => {
    await refuseEdit();
    server.acceptWrites();
    await users.deleteUser(2);
    expect(server.emails()).toEqual(['ada@server.test']);
    expect(await refused()).toHaveLength(1);
  });

  it('is replaced by a corrected edit', async () => {
    await refuseEdit();
    server.acceptWrites();
    expect((await users.updateUser(editedAda)).isSuccess).toBe(true);
    expect(server.users.get(1)).toEqual(editedRow);
    expect(await refused()).toEqual([]);
  });

  it('a corrected edit made while the first one is being refused is sent', async () => {
    let open: () => void = () => undefined;
    server.gate = new Promise((resolve) => { open = resolve; });
    let answers = 0;
    server.onWrite = () => (answers++ === 0 ? { status: 422, body: '{}' } : undefined);
    const first = users.updateUser({ ...editedAda, email: 'bad' });
    await settle();
    const second = users.updateUser(editedAda);
    await settle();
    open();
    await Promise.all([first, second]);
    expect(server.users.get(1)).toEqual(editedRow);
    expect(await refused()).toEqual([]);
  });

  it('a refusal that came later is not reported again for a new edit', async () => {
    device().setOnline(false);
    await users.updateUser(editedAda);
    server.refuseWrites(422);
    await goOnline();
    expect(await refused()).toHaveLength(1);
    device().setOnline(false);
    expect((await users.updateUser(editedAda)).isSuccess).toBe(true);
    expect(waiting()).toBe(1);
  });

  it('a created user without an id in the answer is not created again and again', async () => {
    server.onWrite = () => ({ status: 201, body: '{}' });
    expect((await users.createUser(grace)).isFailure).toBe(true);
    for (let i = 0; i < 3; i++) await sync();
    expect(server.writes).toEqual(['POST /users']);
    expect((await refused())[0]).toMatchObject({ operation: 'create', reason: 'E6000' });
  });

  it('the list screen shows them, sends them again and discards them', async () => {
    const screen = app.createUserListViewModel();
    screen.onEvent({ type: 'LoadUsers', forceRefresh: true });
    await refuseEdit();
    await users.createUser(grace);
    const errors: string[] = [];
    screen.subscribeToEffects((effect: { type: string; message: string }) => { if (effect.type === 'ShowError') errors.push(effect.message); });
    screen.onEvent({ type: 'ConfirmDeleteUser', userId: 2 });
    await settle();
    expect(errors).toHaveLength(1);
    expect(screen.state.refusedChanges.map((c: any) => c.operation).sort()).toEqual(['create', 'delete', 'update']);
    expect(screen.state.users.map((u: any) => u.email).sort()).toEqual(['ada@new.test', 'grace@new.test']);

    screen.onEvent({ type: 'ResendRefusedChanges' });
    await settle();
    expect(server.writes).toHaveLength(6);
    expect(screen.state.refusedChanges).toHaveLength(3);

    screen.onEvent({ type: 'DiscardRefusedChanges' });
    await settle();
    expect(server.writes).toHaveLength(6);
    expect(screen.state.refusedChanges).toEqual([]);
    expect(screen.state.users.map((u: any) => u.email).sort()).toEqual(['ada@server.test', 'bob@server.test']);
    device().setOnline(false);
    expect(await emails()).toEqual(['ada@server.test', 'bob@server.test']);
    screen.destroy();
  });

  it('resend delivers the change once the server accepts it', async () => {
    await refuseEdit();
    server.acceptWrites();
    await users.resendRefusedChanges();
    expect(server.users.get(1)).toEqual(editedRow);
    expect(await refused()).toEqual([]);
  });

  it('a discarded edit of a user the server no longer has disappears', async () => {
    server.users.delete(1);
    await refuseEdit();
    await users.discardRefusedChanges();
    device().setOnline(false);
    expect(await emails()).toEqual(['bob@server.test']);
  });

  it('discard works without a connection; the next refresh brings the version of the server', async () => {
    await refuseEdit();
    await users.deleteUser(2);
    server.isUnreachable = true;
    await users.discardRefusedChanges();
    expect(await refused()).toEqual([]);
    server.isUnreachable = false;
    expect(await emails()).toEqual(['ada@server.test', 'bob@server.test']);
  });
});

describe('the delete button of the list', () => {
  it('deletes the user on the server', async () => {
    const screen = app.createUserListViewModel();
    screen.onEvent({ type: 'LoadUsers', forceRefresh: true });
    await settle();
    screen.onEvent({ type: 'ConfirmDeleteUser', userId: 1 });
    await settle();
    expect(server.emails()).toEqual(['bob@server.test']);
    expect(screen.state.users.map((u: any) => u.email)).toEqual(['bob@server.test']);
    screen.destroy();
  });
});

describe('changes stored by app version 1.0.0', () => {
  const old = (id: number, syncStatus: string, syncError?: string) => ({
    id, email: `old${id}@new.test`, firstName: 'Old', lastName: 'Row', avatar: '', syncStatus,
    localId: `local_${id}`, createdAt: 1000, updatedAt: 2000, syncAttempts: 3, syncError, version: 2,
  });

  /** 1.0.0 gave up after three attempts, forgot the operation, and gave offline users an update */
  const OLD = [
    old(1, 'sync_failed', 'Delete failed'), old(2, 'sync_failed', 'Update failed'),
    old(3, 'pending_update', 'Update failed'), old(-5, 'sync_failed', 'Create failed'),
    old(-6, 'pending_update'), old(-7, 'pending_delete'),
  ];

  it.each(['Preferences', 'RelationalStore'])('survive the upgrade and are sent (%s)', async (store) => {
    server.users.set(3, { id: 3, email: 'cy@server.test', first_name: 'Cy', last_name: 'Test', avatar: '' });
    device().setOnline(false);
    if (store === 'RelationalStore') {
      await app.getUserRepository().clearLocalData();
      await app.getUserRepository().saveUsersToLocal(OLD);
      expect(rawRows('SELECT * FROM users')).toHaveLength(OLD.length);
    } else {
      await app.dispose();
      resetDevice();
      device().online = false;
      device().disk.set('arcana_users', new Map<string, string | number>([['users_data', JSON.stringify(OLD)]]));
    }
    await launch();
    // Users waiting to be deleted are not shown, also when the deletion failed before
    expect(await emails()).toEqual(['old-5@new.test', 'old-6@new.test', 'old2@new.test', 'old3@new.test']);

    await goOnline();
    expect(server.writes.sort()).toEqual(['DELETE /users/1', 'POST /users', 'POST /users', 'PUT /users/2', 'PUT /users/3']);
    expect(server.emails()).toEqual(['old-5@new.test', 'old-6@new.test', 'old2@new.test', 'old3@new.test']);
    expect(await emails()).toEqual(server.emails());
    expect(waiting()).toBe(0);
  });
});
