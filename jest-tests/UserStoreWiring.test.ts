/**
 * README claims "RelationalStore (SQLite) storage" and "HUKS Encryption": starts the app's real
 * AppContainer (the one EntryAbility uses) and checks what ends up in the database, in Preferences
 * and in front of the user. Kits are the fakes in scripts/harmony-kits-fake.js.
 */
import { describe, it, expect, beforeEach, afterEach, jest } from '@jest/globals';
import { device, resetDevice, rawRows } from '../scripts/harmony-kits-fake';
import type { AppContainer } from '../entry/src/main/ets/core/di/AppContainer';
import type { LocalUser } from '../entry/src/main/ets/domain/models/User';

jest.mock('@kit.ArkData', () =>
  (jest.requireActual('../scripts/harmony-kits-fake') as { harmonyKits: () => object }).harmonyKits());

const PREFS = 'arcana_users';

function user(id: number, syncStatus = 'synced', extra: object = {}): object {
  return {
    id, email: `person${id}@example.com`, firstName: `First${id}`, lastName: `王${id}`, avatar: `https://a/${id}.png`,
    syncStatus, localId: `local_${id}`, createdAt: 1000 + id, updatedAt: 2000 + id, syncAttempts: 0, version: 1, ...extra,
  };
}

const OLD_USERS = [
  user(1),
  user(2, 'pending_update', { version: 4 }),
  user(3, 'pending_delete'),
  user(-77, 'pending_create'),
  user(5, 'sync_failed', { syncAttempts: 2, syncError: 'server said no' }),
];

function installOldVersionData(users: object[] = OLD_USERS, lastSync = 123456): void {
  device().disk.set(PREFS, new Map<string, string | number>([
    ['users_data', JSON.stringify(users)], ['last_sync_time', lastSync],
  ]));
}

let running: AppContainer | null = null;

/** Starts a new app process on the same device, offline */
async function launch(prepare: () => void = () => undefined): Promise<AppContainer> {
  await running?.dispose();
  jest.resetModules();
  device().restart();
  prepare();
  const network = require('../entry/src/main/ets/core/network/NetworkMonitor');
  jest.spyOn(network.NetworkMonitor, 'isNetworkAvailable').mockResolvedValue(false as never);
  const { AppContainer: Fresh } = require('../entry/src/main/ets/core/di/AppContainer');
  const app = Fresh.getInstance() as AppContainer;
  running = app;
  await app.initialize({} as never);
  return app;
}

async function storedUsers(app: AppContainer): Promise<LocalUser[]> {
  const result = await app.getUserRepository().getAllUsersFromLocal();
  expect(result.isSuccess).toBe(true);
  return (result as unknown as { value: LocalUser[] }).value;
}

const byId = (users: object[]) =>
  (JSON.parse(JSON.stringify(users)) as { id: number }[]).sort((a, b) => a.id - b.id);

const disk = () => device().disk.get(PREFS) ?? new Map();
const plainCopyOnDisk = () => disk().has('users_data');
const ada = { email: 'ada@example.com', firstName: 'Ada', lastName: 'Lovelace', avatar: '' };

beforeEach(() => {
  resetDevice();
  jest.spyOn(console, 'error').mockImplementation(() => undefined);
});
afterEach(async () => {
  await running?.dispose();
  running = null;
  jest.restoreAllMocks();
});

describe('running app: user store', () => {
  it('stores a created user in RelationalStore with personal data encrypted, and nothing in Preferences', async () => {
    const app = await launch();
    expect((await app.getUserService().createUser(ada)).isSuccess).toBe(true);

    const rows = rawRows('SELECT * FROM users');
    expect(rows).toHaveLength(1);
    const stored = JSON.stringify(rows);
    expect(stored).toContain('v1:');
    for (const secret of ['ada@example.com', 'Ada', 'Lovelace']) {
      expect(stored).not.toContain(secret);
    }
    expect(plainCopyOnDisk()).toBe(false);
  });

  it('shows the same users after a restart', async () => {
    await (await launch()).getUserService().createUser(ada);
    const users = await storedUsers(await launch());
    expect(users.map((u) => u.email)).toEqual(['ada@example.com']);
  });

  it('reports a failure instead of success when a new user cannot be encrypted', async () => {
    const app = await launch();
    device().onOperation = (name) => { if (name === 'huks:encrypt') throw new Error('keystore gone'); };
    expect((await app.getUserService().createUser(ada)).isFailure).toBe(true);
    expect(rawRows('SELECT * FROM users')).toHaveLength(0);
  });

  it('reports a failure and keeps the old values when an edit cannot be encrypted', async () => {
    installOldVersionData();
    const app = await launch();
    device().onOperation = (name) => { if (name === 'huks:encrypt') throw new Error('keystore gone'); };
    expect((await app.getUserService().updateUser({ id: 1, ...ada })).isFailure).toBe(true);
    device().onOperation = () => undefined;
    expect(byId(await storedUsers(app))).toEqual(byId(OLD_USERS));
  });

  it('reports a failure, not an empty list, when stored users cannot be decrypted', async () => {
    installOldVersionData();
    const app = await launch();
    device().keys.set('arcana_master_key', Buffer.alloc(32, 7));
    expect((await app.getUserRepository().getAllUsersFromLocal()).isFailure).toBe(true);
  });
});

describe('running app: migration from Preferences', () => {
  it('moves every field, encrypts it and then removes the plain copy', async () => {
    installOldVersionData();
    const app = await launch();

    expect(byId(await storedUsers(app))).toEqual(byId(OLD_USERS));
    expect(await app.getUserRepository().getLastSyncTime()).toBe(123456);
    expect([...disk().keys()]).toEqual(['migration_version']);
    expect(JSON.stringify(rawRows('SELECT * FROM users'))).not.toContain('example.com');
  });

  it('accepts users written before syncAttempts and version existed', async () => {
    installOldVersionData([user(1, 'synced', { syncAttempts: undefined, version: undefined })]);
    expect(byId(await storedUsers(await launch()))).toEqual([user(1)]);
  });

  it('runs once: later starts do not touch the migrated data', async () => {
    installOldVersionData();
    await (await launch()).getUserRepository().deleteUserFromLocal(1);
    const app = await launch();
    expect((await storedUsers(app)).map((u) => u.id)).not.toContain(1);
    expect(device().log).not.toContain('sql:DELETE');
    expect(device().log).not.toContain('prefs:flush');
  });

  it('keeps using the plain copy, untouched, while encryption is unavailable, and retries on the next start', async () => {
    installOldVersionData();
    const app = await launch(() => {
      device().onOperation = (name) => { if (name === 'huks:encrypt') throw new Error('no keystore'); };
    });
    expect(byId(await storedUsers(app))).toEqual(byId(OLD_USERS));
    expect((await app.getUserService().createUser(ada)).isSuccess).toBe(true);
    expect(rawRows('SELECT name FROM sqlite_master')).toHaveLength(0);

    const users = await storedUsers(await launch());
    expect(users).toHaveLength(OLD_USERS.length + 1);
    expect(users.map((u) => u.email)).toContain('ada@example.com');
    expect(plainCopyOnDisk()).toBe(false);
  });

  it('keeps the plain copy when the encrypted one reads back differently', async () => {
    installOldVersionData();
    const app = await launch(() => {
      let reads = 0;
      device().onOperation = (name) => {
        if (name === 'sql:SELECT' && reads++ === 0) {
          device().databases.get('arcana.db')!.run('UPDATE users SET version = 99 WHERE id = 2');
        }
      };
    });
    expect(plainCopyOnDisk()).toBe(true);
    expect(byId(await storedUsers(app))).toEqual(byId(OLD_USERS));
  });

  it('keeps the plain copy when a record is missing from the encrypted one', async () => {
    installOldVersionData();
    await launch(() => {
      device().onOperation = (name) => {
        if (name === 'sql:SELECT') device().databases.get('arcana.db')!.run('DELETE FROM users WHERE id = 2');
      };
    });
    expect(plainCopyOnDisk()).toBe(true);
  });

  it('keeps serving all users when removing the plain copy fails', async () => {
    installOldVersionData();
    const app = await launch(() => {
      let flushes = 0;
      device().onOperation = (name) => {
        if (name === 'prefs:flush' && flushes++ === 0) throw new Error('disk full');
      };
    });
    expect(byId(await storedUsers(app))).toEqual(byId(OLD_USERS));
    await app.getUserService().createUser(ada);
    expect(await storedUsers(await launch())).toHaveLength(OLD_USERS.length + 1);
  });

  it('leaves unreadable old data in place', async () => {
    device().disk.set(PREFS, new Map([['users_data', '{broken']]));
    await launch();
    expect(disk().get('users_data')).toBe('{broken');
  });

  it('loses nothing when the process dies before any single step', async () => {
    installOldVersionData();
    await launch();
    const steps = device().log.length;
    expect(steps).toBeGreaterThan(20);

    for (let deadAt = 0; deadAt < steps; deadAt++) {
      resetDevice();
      installOldVersionData();
      // Every operation from this step on fails, then the process is gone
      await launch(() => {
        device().onOperation = (_name, index) => { if (index >= deadAt) throw new Error('process died'); };
      }).catch(() => undefined);

      const app = await launch();
      expect({ deadAt, users: byId(await storedUsers(app)) }).toEqual({ deadAt, users: byId(OLD_USERS) });
      expect(await app.getUserRepository().getLastSyncTime()).toBe(123456);
      expect(plainCopyOnDisk()).toBe(false);
    }
  // One full app launch per recorded step: runtime scales with step count, so the 5s default is too tight
  }, 60_000);
});

/** Both stores implement IUserLocalDataSource, so the app must not notice which one it got */
describe.each(['RelationalStore', 'Preferences'])('%s user store behaviour', (kind) => {
  async function open() {
    installOldVersionData();
    const app = await launch(() => {
      if (kind === 'Preferences') {
        device().onOperation = (name) => { if (name === 'huks:encrypt') throw new Error('no keystore'); };
      }
    });
    expect(plainCopyOnDisk()).toBe(kind === 'Preferences');
    return app.getUserRepository();
  }
  const value = <T,>(result: unknown) => (result as { value: T }).value;

  it('pages through visible users: server users first, then those created offline', async () => {
    const repo = await open();
    await repo.updateSyncStatus(3, 'synced' as never);
    await repo.deleteUserFromLocal(5);
    const ids = async (page: number) => value<LocalUser[]>(await repo.getUsersFromLocal(page, 3)).map((u) => u.id);
    expect(await ids(1)).toEqual([1, 2, 3]);
    expect(await ids(2)).toEqual([-77]);
    expect(value<number>(await repo.getLocalUserCount())).toBe(4);
  });

  it('hides users waiting to be deleted from pages and count', async () => {
    const repo = await open();
    expect(value<LocalUser[]>(await repo.getUsersFromLocal(1, 10)).map((u) => u.id)).not.toContain(3);
    expect(value<number>(await repo.getLocalUserCount())).toBe(4);
  });

  it('lists everything that still has to be synced', async () => {
    const pending = value<LocalUser[]>(await (await open()).getPendingSyncUsers()).map((u) => u.id);
    expect(pending.sort((a, b) => a - b)).toEqual([-77, 2, 3, 5]);
  });

  it('replaces the offline record when the server assigns an id', async () => {
    const repo = await open();
    const offline = value<LocalUser>(await repo.getUserFromLocal(-77));
    await repo.saveUserToLocal({ ...offline, id: 900 });
    expect(value(await repo.getUserFromLocal(-77))).toBeUndefined();
    expect(value<LocalUser>(await repo.getUserFromLocal(900)).email).toBe('person-77@example.com');
  });

  it('tracks sync failures and clears them on success', async () => {
    const repo = await open();
    await repo.updateSyncStatus(5, 'sync_failed' as never, 'timeout');
    expect(value(await repo.getUserFromLocal(5))).toMatchObject({ syncStatus: 'sync_failed', syncAttempts: 3, syncError: 'timeout' });
    await repo.updateSyncStatus(5, 'synced' as never);
    const synced = value<LocalUser>(await repo.getUserFromLocal(5));
    expect(synced).toMatchObject({ syncStatus: 'synced', syncAttempts: 0 });
    expect(synced.syncError).toBeUndefined();
    await repo.updateSyncStatus(5, 'pending_update' as never);
    expect(value(await repo.getUserFromLocal(5))).toMatchObject({ syncStatus: 'pending_update', syncAttempts: 0 });
  });

  it('clears users and sync time', async () => {
    const repo = await open();
    expect((await repo.clearLocalData()).isSuccess).toBe(true);
    expect(value(await repo.getAllUsersFromLocal())).toEqual([]);
    expect(await repo.getLastSyncTime()).toBeUndefined();
  });
});

describe('RelationalStore errors', () => {
  it('surface as failures from every operation', async () => {
    installOldVersionData();
    const repo = (await launch()).getUserRepository();
    device().onOperation = (name) => { if (name.startsWith('sql:')) throw new Error('disk I/O error'); };
    const results = [
      await repo.getAllUsersFromLocal(), await repo.getUsersFromLocal(1, 5), await repo.getUserFromLocal(1),
      await repo.getPendingSyncUsers(), await repo.getLocalUserCount(), await repo.saveUserToLocal(user(1) as LocalUser),
      await repo.saveUsersToLocal([user(1) as LocalUser]), await repo.deleteUserFromLocal(1),
      await repo.updateSyncStatus(1, 'synced' as never), await repo.clearLocalData(),
    ];
    expect(results.map((r) => r.isFailure)).toEqual(results.map(() => true));
    expect(await repo.getLastSyncTime()).toBeUndefined();
    await expect(repo.setLastSyncTime(1)).resolves.toBeUndefined();
  });
});
