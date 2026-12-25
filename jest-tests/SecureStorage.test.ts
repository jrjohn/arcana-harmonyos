/**
 * Runs the SecureStorage device suite in CI against the HUKS fake, plus the failures that cannot
 * be provoked on a real keystore.
 */
import { describe, it, expect, beforeEach, jest } from '@jest/globals';
import { device, resetDevice } from '../scripts/harmony-kits-fake';

jest.mock('@kit.UniversalKeystoreKit', () =>
  (jest.requireActual('../scripts/harmony-kits-fake') as { harmonyKits: () => object }).harmonyKits());

// Loaded after jest.mock: imports would run before it
const { default: SecureStorageTest } = require('../entry/src/ohosTest/ets/test/core/security/SecureStorage.test');
const { SecureStorageImpl } = require('../entry/src/main/ets/core/security/impl/SecureStorageImpl');

SecureStorageTest();

describe('SecureStorageImpl failures', () => {
  beforeEach(() => { resetDevice(); });

  it('initialize rejects when the keystore cannot create a key', async () => {
    device().onOperation = (name) => { if (name === 'huks:generateKey') throw new Error('no keystore'); };
    await expect(new SecureStorageImpl().initialize()).rejects.toThrow('no keystore');
  });

  it('initialize rejects when the keystore encrypts but cannot decrypt', async () => {
    device().onOperation = (name) => { if (name === 'huks:decrypt') throw new Error('decrypt broken'); };
    await expect(new SecureStorageImpl().initialize()).rejects.toThrow('decrypt broken');
  });

  it('a failed operation leaves no open keystore session', async () => {
    const storage = new SecureStorageImpl();
    await storage.initialize();
    device().onOperation = () => { throw new Error('busy'); };
    await expect(storage.seal('v', 'user:1')).rejects.toThrow('busy');
    expect(device().sessions.size).toBe(0);
  });

  it('keeps the existing key on the next start', async () => {
    await new SecureStorageImpl().initialize();
    await new SecureStorageImpl().initialize();
    expect(device().log.filter((op) => op === 'huks:generateKey')).toHaveLength(1);
  });
});
