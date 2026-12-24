/**
 * Uses the app the way a person would, against a fake server, and reads everything it wrote to
 * hilog: no email, name, avatar, search text or API key may be there. hilog is written in release
 * builds too.
 */
import { describe, it, expect, beforeEach, afterEach, jest } from '@jest/globals';
import { device, resetDevice } from '../scripts/harmony-kits-fake';
import { ApiConfig } from '../entry/src/main/ets/data/api/ApiConfig';

jest.mock('@kit.PerformanceAnalysisKit', () =>
  (jest.requireActual('../scripts/harmony-kits-fake') as { harmonyKits: () => object }).harmonyKits());

const API_KEY = ApiConfig.API_KEY;
const GRACE = { id: 7, email: 'grace.hopper@navy.example', first_name: 'Grace', last_name: 'Hopper', avatar: 'https://img.example/grace.png' };
const NEW_USER = { email: 'katherine@nasa.example', firstName: 'Katherine', lastName: 'Johnson', avatar: 'https://img.example/kj.png' };
const PERSONAL = /grace|hopper|katherine|johnson|margaret|hamilton|navy\.example|nasa\.example|img\.example/i;

let app: any;
let online = true;

function server(url: string, options: { method: string; extraData?: string }) {
  if (options.method === 'POST') return { status: 201, body: JSON.stringify({ ...JSON.parse(options.extraData!), id: '900', createdAt: '2026-01-01' }) };
  if (options.method === 'PUT') return { status: 200, body: JSON.stringify({ ...JSON.parse(options.extraData!), updatedAt: '2026-01-01' }) };
  if (options.method === 'DELETE') return { status: 204, body: '' };
  if (/\/users\/\d+$/.test(url)) return { status: 200, body: JSON.stringify({ data: GRACE }) };
  return { status: 200, body: JSON.stringify({ page: 1, per_page: 6, total: 1, total_pages: 1, data: [GRACE] }) };
}

async function start() {
  await app?.dispose();
  jest.resetModules();
  device().restart();
  const { NetworkMonitor } = require('../entry/src/main/ets/core/network/NetworkMonitor');
  jest.spyOn(NetworkMonitor, 'isNetworkAvailable').mockImplementation(async () => online);
  app = require('../entry/src/main/ets/core/di/AppContainer').getContainer();
  await app.initialize({});
}

const settle = () => new Promise((resolve) => { setTimeout(resolve, 60); });
const leaks = () => device().logLines.filter((line: string) => PERSONAL.test(line) || line.includes(API_KEY));

async function fillAndSubmit(form: any, user: typeof NEW_USER) {
  form.onEvent({ type: 'UpdateFirstName', value: user.firstName });
  form.onEvent({ type: 'UpdateLastName', value: user.lastName });
  form.onEvent({ type: 'UpdateEmail', value: user.email });
  form.onEvent({ type: 'Submit' });
  await settle();
}

/** List, search, detail, edit, create, delete */
async function useEveryScreen() {
  app.createHomeViewModel().onEvent({ type: 'LoadData' });
  const list = app.createUserListViewModel();
  list.onEvent({ type: 'LoadUsers', page: 1, forceRefresh: true });
  await settle();
  list.onEvent({ type: 'SearchUsers', query: 'hopper' });
  await app.getUserService().searchUsers('grace.hopper@navy.example');
  app.createUserDetailViewModel(7);
  await settle();
  const edit = app.createUserFormViewModel('edit', 7);
  await settle();
  await fillAndSubmit(edit, { ...NEW_USER, firstName: 'Margaret', lastName: 'Hamilton' });
  await fillAndSubmit(app.createUserFormViewModel('create'), NEW_USER);
  await app.getUserService().deleteUser(7);
  await app.getSyncManager().triggerSync();
  await app.getAnalyticsService().flush();
  await settle();
}

beforeEach(async () => {
  resetDevice();
  online = true;
  device().respond = server;
  await start();
});
afterEach(async () => {
  await app.dispose();
  app = null;
  jest.restoreAllMocks();
});

describe('what the app writes to the log', () => {
  it('contains no personal data and no API key while online', async () => {
    const sent: { method: string; header: Record<string, string>; extraData?: string }[] = [];
    device().respond = (url: string, options: any) => { sent.push(options); return server(url, options); };
    await useEveryScreen();

    // The app really handled the data and the key this test looks for
    expect(new Set(sent.map((r) => r.method))).toEqual(new Set(['GET', 'POST', 'PUT', 'DELETE']));
    expect(sent.every((r) => r.header['x-api-key'] === API_KEY)).toBe(true);
    expect(sent.some((r) => PERSONAL.test(r.extraData ?? ''))).toBe(true);
    // ... and logging was on
    expect(device().logLines.some((l: string) => l.includes('REQUEST: POST'))).toBe(true);
    expect(device().logLines.some((l: string) => l.includes('x-api-key: ***MASKED***'))).toBe(true);
    expect(device().logLines.some((l: string) => l.includes('user_created'))).toBe(true);

    expect(leaks()).toEqual([]);
    expect(device().logLines.join('\n')).not.toContain('server-cookie');
  });

  it('contains no personal data while offline and when changes are synced later', async () => {
    await app.getUserService().getUsers(1, true);
    online = false;
    await useEveryScreen();
    online = true;
    await app.getSyncManager().triggerSync();
    await settle();
    expect(leaks()).toEqual([]);
  });

  it('contains no personal data when the server fails or sends something that is not JSON', async () => {
    for (const respond of [
      () => ({ status: 500, body: JSON.stringify(GRACE) }),
      () => ({ status: 200, body: 'Grace Hopper grace.hopper@navy.example' }),
      () => { throw new Error('connection reset'); },
    ]) {
      device().respond = respond as never;
      await useEveryScreen();
      const result = await app.getUserRepository().fetchUsersFromNetwork(1);
      expect(result.isFailure).toBe(true);
      // Screens pass this message on to analytics and the log
      expect(result.error.message).not.toMatch(PERSONAL);
    }
    expect(leaks()).toEqual([]);
  });

  it('contains no personal data when stored data of an earlier version is damaged', async () => {
    resetDevice();
    device().respond = server;
    device().disk.set('arcana_users', new Map([['users_data', 'Grace Hopper grace.hopper@navy.example']]));
    online = false;
    await start();
    await app.getUserService().searchUsers('x');
    expect(device().logLines.some((l: string) => l.includes('stored user data is not valid JSON'))).toBe(true);
    expect(leaks()).toEqual([]);
  });

  it('contains no personal data while users are migrated', async () => {
    resetDevice();
    device().disk.set('arcana_users', new Map([['users_data', JSON.stringify([{
      id: 7, email: GRACE.email, firstName: 'Grace', lastName: 'Hopper', avatar: GRACE.avatar,
      syncStatus: 'synced', localId: 'local_7', createdAt: 1, updatedAt: 1, syncAttempts: 0, version: 1,
    }])]]));
    online = false;
    await start();
    expect(device().logLines.some((l: string) => l.includes('Migrated 1 users'))).toBe(true);
    expect(leaks()).toEqual([]);
  });
});

describe('HttpInterceptor configuration', () => {
  const interceptor = () => require('../entry/src/main/ets/core/network/HttpInterceptor').HttpInterceptor;
  const text = () => device().logLines.join('\n');

  it('logs bodies only after an explicit opt-in, and still masks the API key', async () => {
    interceptor().configure({ logRequestBody: true, logResponseBody: true });
    await app.getUserService().createUser(NEW_USER);
    expect(text()).toContain('REQUEST BODY');
    expect(text()).toContain('RESPONSE BODY');
    expect(text()).toContain(NEW_USER.email);
    expect(text()).not.toContain(API_KEY);
  });

  it('masks credentials in any letter case, also when the list of extra headers is replaced', () => {
    interceptor().configure({ sensitiveHeaders: ['X-Tenant'] });
    interceptor().logRequest({
      method: 'GET', url: 'https://api.example/users',
      headers: { 'X-API-Key': 'k-1', Authorization: 'k-2', 'x-tenant': 'k-3', Accept: 'json' },
    });
    expect(text()).not.toMatch(/k-[123]/);
    expect(text()).toContain('Accept: json');
  });

  it('logs the names of URL parameters but not their values, for requests and errors', () => {
    const request = { method: 'GET', url: 'https://api.example/users?email=grace%40navy.example&page=2' };
    interceptor().logRequest(request);
    interceptor().logError(request, new Error('reset'), 5);
    expect(device().logLines.filter((l: string) => l.includes('/users?email=***&page=***'))).toHaveLength(2);
    expect(leaks()).toEqual([]);
  });
});
