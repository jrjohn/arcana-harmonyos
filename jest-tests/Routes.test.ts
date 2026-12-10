/**
 * README claim "Type-Safe Navigation": typed route params round-trip through the URL and invalid
 * params are rejected. Exercises core/navigation/Routes (used by Navigator and every page).
 */
import { describe, it, expect } from '@jest/globals';
import { Routes, UserDetailParams, isUserDetailRoute } from '../entry/src/main/ets/core/navigation/Routes';

describe('Type-safe routes', () => {
  it('builds typed user detail url', () => {
    const r = Routes.userDetail(42);
    expect(r.type).toBe('UserDetail');
    expect(r.url).toBe('pages/UserDetailPage?userId=42');
    expect(isUserDetailRoute(r)).toBe(true);
  });
  it('parses a path + params back into the typed route', () => {
    const r = Routes.fromPath('pages/EditUserPage', { userId: '5' });
    expect(r?.type).toBe('EditUser');
    expect((r?.params as UserDetailParams).userId).toBe(5);
  });
  it('rejects an invalid userId', () => {
    expect(() => UserDetailParams.fromRecord({ userId: 'abc' })).toThrow();
    expect(() => UserDetailParams.fromRecord({})).toThrow();
  });
  it('returns undefined for unknown paths', () => {
    expect(Routes.fromPath('pages/Nope')).toBeUndefined();
  });
});
