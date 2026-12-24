/**
 * Encryption at rest for sensitive values.
 *
 * The caller stores the sealed text next to the record it belongs to (see
 * UserLocalDataSourceRdbImpl), so a record and its encrypted fields are always written together.
 */
export interface ISecureStorage {
  /**
   * Prepares the master key and proves it works by sealing and opening a test value.
   * Rejects when encryption is unavailable; callers must not treat that as "store it in plain".
   */
  initialize(): Promise<void>;

  /**
   * Encrypts a value.
   * @param plaintext value to protect
   * @param owner identifies the record the value belongs to; `open` needs the same owner, so a
   *              sealed value copied to another record cannot be read there
   */
  seal(plaintext: string, owner: string): Promise<string>;

  /**
   * Decrypts a value produced by `seal`. Rejects when the value was altered, belongs to another
   * owner or was sealed with another key. Never returns a partial or empty result instead.
   */
  open(sealed: string, owner: string): Promise<string>;
}
