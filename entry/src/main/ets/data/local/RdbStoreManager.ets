/**
 * RdbStoreManager - owns the RelationalStore (SQLite) database: opening it and creating its schema.
 */

import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { Logger } from '../../core/logging/Logger';

const TAG = 'RdbStoreManager';

/**
 * Database configuration
 */
export class DB_CONFIG { // NOSONAR javascript:S101
  static readonly NAME: string = 'arcana.db';
  static readonly VERSION: number = 1;
  static readonly SECURITY_LEVEL: relationalStore.SecurityLevel = relationalStore.SecurityLevel.S1;
}

/**
 * Table names
 */
export class Tables {
  static readonly USERS: string = 'users';
  static readonly SYNC_METADATA: string = 'sync_metadata';
}

/**
 * User table columns
 */
export class UserColumns {
  static readonly ID: string = 'id';
  /** Email, names and avatar, sealed by ISecureStorage: there is no plain column for them */
  static readonly PERSONAL_DATA: string = 'personal_data';
  static readonly SYNC_STATUS: string = 'sync_status';
  static readonly LOCAL_ID: string = 'local_id';
  static readonly CREATED_AT: string = 'created_at';
  static readonly UPDATED_AT: string = 'updated_at';
  static readonly SYNC_ATTEMPTS: string = 'sync_attempts';
  static readonly SYNC_ERROR: string = 'sync_error';
  static readonly VERSION: string = 'version';
}

/**
 * Sync metadata columns
 */
export class SyncMetadataColumns {
  static readonly KEY: string = 'key';
  static readonly VALUE: string = 'value';
}

/** Every statement is IF NOT EXISTS, so creation interrupted half-way is completed on the next start */
const CREATE_STATEMENTS: string[] = [
  `CREATE TABLE IF NOT EXISTS ${Tables.USERS} (
    ${UserColumns.ID} INTEGER PRIMARY KEY,
    ${UserColumns.PERSONAL_DATA} TEXT NOT NULL,
    ${UserColumns.SYNC_STATUS} TEXT NOT NULL,
    ${UserColumns.LOCAL_ID} TEXT NOT NULL,
    ${UserColumns.CREATED_AT} INTEGER NOT NULL,
    ${UserColumns.UPDATED_AT} INTEGER NOT NULL,
    ${UserColumns.SYNC_ATTEMPTS} INTEGER NOT NULL,
    ${UserColumns.SYNC_ERROR} TEXT,
    ${UserColumns.VERSION} INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS ${Tables.SYNC_METADATA} (
    ${SyncMetadataColumns.KEY} TEXT PRIMARY KEY,
    ${SyncMetadataColumns.VALUE} TEXT
  )`,
  `CREATE INDEX IF NOT EXISTS idx_users_sync_status ON ${Tables.USERS} (${UserColumns.SYNC_STATUS})`,
  `CREATE INDEX IF NOT EXISTS idx_users_local_id ON ${Tables.USERS} (${UserColumns.LOCAL_ID})`
];

/**
 * RdbStoreManager - Manages database lifecycle
 */
export class RdbStoreManager {
  private static instance: RdbStoreManager | null = null;
  private store: relationalStore.RdbStore | null = null;

  private constructor() {}

  /**
   * Gets the singleton instance
   */
  static getInstance(): RdbStoreManager {
    if (!RdbStoreManager.instance) {
      RdbStoreManager.instance = new RdbStoreManager();
    }
    return RdbStoreManager.instance;
  }

  /**
   * Opens the database and creates the schema when needed.
   * Must be called before any database operation; does nothing when already open.
   */
  async initialize(context: common.UIAbilityContext): Promise<void> {
    if (this.store) {
      return;
    }

    const config: relationalStore.StoreConfig = {
      name: DB_CONFIG.NAME,
      securityLevel: DB_CONFIG.SECURITY_LEVEL
    };
    const store = await relationalStore.getRdbStore(context, config);
    // Schema changes: raise DB_CONFIG.VERSION and add the ALTER statements for older versions here.
    if (store.version < DB_CONFIG.VERSION) {
      for (const sql of CREATE_STATEMENTS) {
        await store.executeSql(sql);
      }
      store.version = DB_CONFIG.VERSION;
    }
    this.store = store;
    Logger.i(TAG, `Database ready, version ${DB_CONFIG.VERSION}`);
  }

  /**
   * Gets the RdbStore instance
   * Throws if not initialized
   */
  getStore(): relationalStore.RdbStore {
    if (!this.store) {
      throw new Error('RdbStoreManager not initialized. Call initialize() first.');
    }
    return this.store;
  }

  /**
   * Checks if the database is open
   */
  isReady(): boolean {
    return this.store !== null;
  }
}
