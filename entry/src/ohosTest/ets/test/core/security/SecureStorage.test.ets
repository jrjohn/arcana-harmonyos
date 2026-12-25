/**
 * Tests for SecureStorageImpl (AES-256-GCM on HUKS).
 *
 * The same suite runs on a device (List.test.ets, real HUKS) and in CI, where
 * jest-tests/SecureStorage.test.ts replaces HUKS with a fake. Only the device run proves that the
 * real keystore accepts the parameters.
 */

import { describe, it, expect, beforeEach } from '@ohos/hypium';
import { SecureStorageImpl } from '../../../../../main/ets/core/security/impl/SecureStorageImpl';

async function rejects(action: () => Promise<string>): Promise<boolean> {
  try {
    await action();
    return false;
  } catch {
    return true;
  }
}

export default function SecureStorageTest() {
  describe('SecureStorageImpl', () => {
    let storage: SecureStorageImpl;

    beforeEach(async () => {
      storage = new SecureStorageImpl();
      await storage.initialize();
    });

    it('should open what it sealed', async () => {
      for (const value of ['', 'plain', '王小明 ñ 🙂 "quoted"', 'x'.repeat(10000)]) {
        expect(await storage.open(await storage.seal(value, 'user:1'), 'user:1')).assertEqual(value);
      }
    });

    it('should not show the value in the sealed text', async () => {
      const sealed = await storage.seal('ada@example.com', 'user:1');
      expect(sealed.includes('ada')).assertFalse();
    });

    it('should seal the same value differently each time', async () => {
      const first = await storage.seal('same', 'user:1');
      const second = await storage.seal('same', 'user:1');
      expect(first === second).assertFalse();
    });

    it('should open values sealed by an earlier instance', async () => {
      const sealed = await storage.seal('kept', 'user:1');
      const next = new SecureStorageImpl();
      await next.initialize();
      expect(await next.open(sealed, 'user:1')).assertEqual('kept');
    });

    it('should reject a value that belongs to another record', async () => {
      const sealed = await storage.seal('mine', 'user:1');
      expect(await rejects(() => storage.open(sealed, 'user:2'))).assertTrue();
    });

    it('should reject altered, truncated and unknown values', async () => {
      const sealed = await storage.seal('value', 'user:1');
      const altered = sealed.substring(0, 25) + (sealed.charAt(25) === 'A' ? 'B' : 'A') + sealed.substring(26);
      expect(await rejects(() => storage.open(altered, 'user:1'))).assertTrue();
      expect(await rejects(() => storage.open('v1:AAAA', 'user:1'))).assertTrue();
      expect(await rejects(() => storage.open('value', 'user:1'))).assertTrue();
    });

    it('should reject use before initialize', async () => {
      const unready = new SecureStorageImpl();
      expect(await rejects(() => unready.seal('v', 'user:1'))).assertTrue();
      expect(await rejects(() => unready.open('v1:', 'user:1'))).assertTrue();
    });
  });
}
