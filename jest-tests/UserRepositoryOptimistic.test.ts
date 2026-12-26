/**
 * README claims "Offline-First Strategy" and "Optimistic Updates": exercises the shipped
 * UserRepositoryImpl write paths (create/update/delete) with the local store faked in memory and
 * the network either down or failing. Run by the Jenkins "Jest Coverage" lane (tools/run-jest.sh).
 */
import { describe, it, expect, beforeEach, afterEach, jest } from '@jest/globals';
import { UserRepositoryImpl } from '../entry/src/main/ets/data/repository/UserRepositoryImpl';
import { NetworkMonitor } from '../entry/src/main/ets/core/network/NetworkMonitor';
import { LocalUser, LocalUserImpl, SyncStatus } from '../entry/src/main/ets/domain/models/User';
import { Success, Failure } from '../entry/src/main/ets/domain/models/Result';
import { AppErrorFactory } from '../entry/src/main/ets/domain/models/AppError';

class InMemoryLocal {
  users = new Map<number, LocalUser>();
  async saveUser(u: LocalUser) { this.users.set(u.id, u); return new Success(u); }
  async getUserById(id: number) { return new Success(this.users.get(id)); }
  async deleteUser(id: number) { this.users.delete(id); return new Success(undefined); }
  async getPendingSyncUsers() { return new Success([...this.users.values()].filter((u) => LocalUserImpl.needsSync(u))); }
}

function makeRepo(online: boolean) {
  const repo = new UserRepositoryImpl({} as never);
  const local = new InMemoryLocal();
  const fail = async () => new Failure(AppErrorFactory.networkError('network down'));
  const api = { createUser: jest.fn(fail), updateUser: jest.fn(fail), deleteUser: jest.fn(fail) };
  (repo as unknown as { localDataSource: InMemoryLocal }).localDataSource = local;
  (repo as unknown as { apiService: typeof api }).apiService = api;
  jest.spyOn(NetworkMonitor, 'isNetworkAvailable').mockResolvedValue(online);
  return { repo, local, api };
}

const req = { email: 'a@b.co', firstName: 'Ada', lastName: 'Lovelace', avatar: '' };

describe('UserRepositoryImpl optimistic offline-first writes', () => {
  afterEach(() => jest.restoreAllMocks());

  it('offline create returns success immediately and stores a pending_create row locally', async () => {
    const { repo, local, api } = makeRepo(false);
    const r = await repo.createUser(req);
    expect(r.isSuccess).toBe(true);
    expect(api.createUser).not.toHaveBeenCalled();
    const rows = [...local.users.values()];
    expect(rows).toHaveLength(1);
    expect(rows[0].syncStatus).toBe(SyncStatus.PENDING_CREATE);
    expect(rows[0].email).toBe('a@b.co');
  });

  it('online create whose network call fails keeps the optimistic local row for later sync', async () => {
    const { repo, local, api } = makeRepo(true);
    const r = await repo.createUser(req);
    expect(api.createUser).toHaveBeenCalledTimes(1);
    expect(r.isSuccess).toBe(true);
    expect([...local.users.values()][0].syncStatus).toBe(SyncStatus.PENDING_CREATE);
  });

  it('offline update applies immediately, bumps version and marks pending_update', async () => {
    const { repo, local } = makeRepo(false);
    const base = LocalUserImpl.createPending('old@b.co', 'Old', 'Name', '');
    const synced = LocalUserImpl.markAsSynced(base, 7);
    local.users.set(7, synced);
    const r = await repo.updateUser({ id: 7, ...req });
    expect(r.isSuccess).toBe(true);
    const row = local.users.get(7)!;
    expect(row.email).toBe('a@b.co');
    expect(row.syncStatus).toBe(SyncStatus.PENDING_UPDATE);
    expect(row.version).toBe(synced.version + 1);
  });

  it('offline delete succeeds and marks the row pending_delete instead of losing it', async () => {
    const { repo, local } = makeRepo(false);
    local.users.set(9, LocalUserImpl.markAsSynced(LocalUserImpl.createPending('x@b.co', 'X', 'Y', ''), 9));
    const r = await repo.deleteUser(9);
    expect(r.isSuccess).toBe(true);
    expect(local.users.get(9)!.syncStatus).toBe(SyncStatus.PENDING_DELETE);
  });
});
