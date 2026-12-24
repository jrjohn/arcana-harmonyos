/**
 * ISecureStorage on HUKS (HarmonyOS Universal Keystore): AES-256-GCM, the key never leaves HUKS.
 *
 * Sealed format: `v1:` + base64(nonce[12] | ciphertext | tag[16]).
 */

import { huks } from '@kit.UniversalKeystoreKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { ISecureStorage } from '../SecureStorage';

const KEY_ALIAS = 'arcana_master_key';
const AAD_PREFIX = 'arcana_aad';
const FORMAT_PREFIX = 'v1:';
const NONCE_LENGTH = 12;
const TAG_LENGTH = 16;
const SELF_TEST_VALUE = 'self-test';

export class SecureStorageImpl implements ISecureStorage {
  private initialized: boolean = false;

  async initialize(): Promise<void> {
    if (this.initialized) {
      return;
    }

    const keyOptions: huks.HuksOptions = {
      properties: this.baseProperties(
        huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT)
    };
    const keyExists = await huks.hasKeyItem(KEY_ALIAS, keyOptions);
    if (!keyExists) {
      await huks.generateKeyItem(KEY_ALIAS, keyOptions);
    }

    const opened = await this.decrypt(await this.encrypt(SELF_TEST_VALUE, SELF_TEST_VALUE), SELF_TEST_VALUE);
    if (opened !== SELF_TEST_VALUE) {
      throw new Error('Secure storage self-test failed');
    }
    this.initialized = true;
  }

  async seal(plaintext: string, owner: string): Promise<string> {
    this.ensureInitialized();
    return this.encrypt(plaintext, owner);
  }

  async open(sealed: string, owner: string): Promise<string> {
    this.ensureInitialized();
    return this.decrypt(sealed, owner);
  }

  // ===== HUKS =====

  private async encrypt(plaintext: string, owner: string): Promise<string> {
    // The nonce must come from a secure generator: repeating one under the same key breaks GCM.
    const nonce = cryptoFramework.createRandom().generateRandomSync(NONCE_LENGTH).data;
    const properties = this.cipherProperties(huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT, nonce, owner);
    // HUKS returns the ciphertext followed by the 16-byte tag.
    const output = await this.runSession(properties, toBytes(plaintext));

    const packed = new Uint8Array(nonce.length + output.length);
    packed.set(nonce, 0);
    packed.set(output, nonce.length);
    return FORMAT_PREFIX + new util.Base64Helper().encodeToStringSync(packed);
  }

  private async decrypt(sealed: string, owner: string): Promise<string> {
    if (!sealed.startsWith(FORMAT_PREFIX)) {
      throw new Error('Unknown sealed value format');
    }
    const packed = new util.Base64Helper().decodeSync(sealed.substring(FORMAT_PREFIX.length));
    if (packed.length < NONCE_LENGTH + TAG_LENGTH) {
      throw new Error('Sealed value is too short');
    }
    const nonce = packed.slice(0, NONCE_LENGTH);
    const ciphertext = packed.slice(NONCE_LENGTH, packed.length - TAG_LENGTH);
    const tag = packed.slice(packed.length - TAG_LENGTH);

    const properties = this.cipherProperties(huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT, nonce, owner);
    // For decryption HUKS takes the tag as a parameter, not appended to the input.
    properties.push({ tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: tag });
    const plaintext = await this.runSession(properties, ciphertext);
    return util.TextDecoder.create('utf-8').decodeToString(plaintext);
  }

  private async runSession(properties: huks.HuksParam[], input: Uint8Array): Promise<Uint8Array> {
    const options: huks.HuksOptions = { properties: properties, inData: input };
    const session = await huks.initSession(KEY_ALIAS, options);
    try {
      const result = await huks.finishSession(session.handle, options);
      if (result.outData === undefined) {
        throw new Error('HUKS returned no data');
      }
      return result.outData;
    } catch (error) {
      try {
        await huks.abortSession(session.handle, options);
      } catch {
        // HUKS already closed the session; the original error below is the one that matters
      }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  private cipherProperties(purpose: huks.HuksKeyPurpose, nonce: Uint8Array, owner: string): huks.HuksParam[] {
    const properties = this.baseProperties(purpose);
    properties.push({ tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce });
    properties.push({ tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: toBytes(`${AAD_PREFIX}:${owner}`) });
    return properties;
  }

  private baseProperties(purpose: number): huks.HuksParam[] {
    return [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: purpose },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE }
    ];
  }

  private ensureInitialized(): void {
    if (!this.initialized) {
      throw new Error('SecureStorage not initialized. Call initialize() first.');
    }
  }
}

function toBytes(text: string): Uint8Array {
  return new util.TextEncoder().encodeInto(text);
}
