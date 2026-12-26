/**
 * User store on RelationalStore (SQLite). Email, names and avatar are sealed with ISecureStorage
 * before they reach the database; the columns needed for paging and sync stay readable to SQL.
 *
 * Every write that has to be all-or-nothing is a single SQL statement, which SQLite applies
 * atomically. RdbStore.beginTransaction() is avoided on purpose: it belongs to the shared
 * connection, so another caller's write awaiting in between would join the transaction.
 */

import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { IUserLocalDataSource } from '../../../core/di/interfaces';
import { ISecureStorage } from '../../../core/security/SecureStorage';
import { parseJson } from '../../../core/utils/Json';
import { Logger } from '../../../core/logging/Logger';
import { LocalUser, SyncStatus, LocalUserImpl } from '../../../domain/models/User';
import { Result, ResultFactory } from '../../../domain/models/Result';
import { FAILED_DELETE } from '../../../domain/models/PendingChange';
import { AppError, AppErrorFactory } from '../../../domain/models/AppError';
import { RdbStoreManager, Tables, UserColumns, SyncMetadataColumns } from '../RdbStoreManager';

const TAG = 'UserLocalDataSourceRdb';
const LAST_SYNC_KEY = 'last_sync_time';

/** SQLite accepts 32766 bound values per statement; one user binds 9 */
const MAX_USERS_PER_STATEMENT = 3000;

const USER_COLUMNS: string = [
  UserColumns.ID,
  UserColumns.PERSONAL_DATA,
  UserColumns.SYNC_STATUS,
  UserColumns.LOCAL_ID,
  UserColumns.CREATED_AT,
  UserColumns.UPDATED_AT,
  UserColumns.SYNC_ATTEMPTS,
  UserColumns.SYNC_ERROR,
  UserColumns.VERSION
].join(', ');

const USER_PLACEHOLDERS = '(?, ?, ?, ?, ?, ?, ?, ?, ?)';

/** Server users in server order, then users created offline (negative ids) by creation time */
const USER_ORDER = `ORDER BY ${UserColumns.ID} < 0, ` +
  `CASE WHEN ${UserColumns.ID} < 0 THEN ${UserColumns.CREATED_AT} ELSE ${UserColumns.ID} END, ${UserColumns.ID}`;

/** Not waiting to be deleted; earlier versions stored a failed delete as SYNC_FAILED */
const NOT_DELETED = `NOT (${UserColumns.SYNC_STATUS} = '${SyncStatus.PENDING_DELETE}' OR ` +
  `(${UserColumns.SYNC_STATUS} = '${SyncStatus.SYNC_FAILED}' AND ${UserColumns.SYNC_ERROR} IS '${FAILED_DELETE}'))`;

/**
 * The sealed part of a user
 */
interface PersonalData {
  email: string;
  firstName: string;
  lastName: string;
  avatar: string;
}

/**
 * A row as stored, personal data still sealed
 */
interface StoredUser {
  id: number;
  personalData: string;
  syncStatus: string;
  localId: string;
  createdAt: number;
  updatedAt: number;
  syncAttempts: number;
  syncError: string | undefined;
  version: number;
}

export class UserLocalDataSourceRdbImpl implements IUserLocalDataSource {
  private context: common.UIAbilityContext;
  private secureStorage: ISecureStorage;
  private dbManager: RdbStoreManager;

  constructor(context: common.UIAbilityContext, secureStorage: ISecureStorage) {
    this.context = context;
    this.secureStorage = secureStorage;
    this.dbManager = RdbStoreManager.getInstance();
  }

  async initialize(): Promise<void> {
    await this.secureStorage.initialize();
    await this.dbManager.initialize(this.context);
  }

  // ===== Read Operations =====

  async getAllUsers(): Promise<Result<LocalUser[], AppError>> {
    try {
      return ResultFactory.success(await this.queryUsers(USER_ORDER, []));
    } catch (error) {
      return this.failure<LocalUser[]>('get users', error as Error);
    }
  }

  async getUsersForPage(page: number, perPage: number): Promise<Result<LocalUser[], AppError>> {
    try {
      const users = await this.queryUsers(
        `WHERE ${NOT_DELETED} ${USER_ORDER} LIMIT ? OFFSET ?`,
        [perPage, (page - 1) * perPage]
      );
      return ResultFactory.success(users);
    } catch (error) {
      return this.failure<LocalUser[]>('get page users', error as Error);
    }
  }

  async getUserById(userId: number): Promise<Result<LocalUser | undefined, AppError>> {
    try {
      const users = await this.queryUsers(`WHERE ${UserColumns.ID} = ?`, [userId]);
      const user: LocalUser | undefined = users.length > 0 ? users[0] : undefined;
      return ResultFactory.success(user);
    } catch (error) {
      return this.failure<LocalUser | undefined>('get user', error as Error);
    }
  }

  async getPendingSyncUsers(): Promise<Result<LocalUser[], AppError>> {
    try {
      const users = await this.queryUsers(
        `WHERE ${UserColumns.SYNC_STATUS} <> ? ${USER_ORDER}`, [SyncStatus.SYNCED]);
      return ResultFactory.success(users);
    } catch (error) {
      return this.failure<LocalUser[]>('get pending users', error as Error);
    }
  }

  async getUserCount(): Promise<Result<number, AppError>> {
    try {
      const resultSet = await this.dbManager.getStore().querySql(
        `SELECT COUNT(*) AS total FROM ${Tables.USERS} WHERE ${NOT_DELETED}`
      );
      try {
        resultSet.goToFirstRow();
        return ResultFactory.success(resultSet.getLong(0));
      } finally {
        resultSet.close();
      }
    } catch (error) {
      return this.failure<number>('get count', error as Error);
    }
  }

  // ===== Write Operations =====

  /**
   * Inserts or replaces a user. A row with the same localId but another id is the same user before
   * the server assigned its id, so it is removed, after the new row is safely stored.
   */
  async saveUser(user: LocalUser): Promise<Result<LocalUser, AppError>> {
    try {
      await this.upsertUsers([user]);
      await this.dbManager.getStore().executeSql(
        `DELETE FROM ${Tables.USERS} WHERE ${UserColumns.LOCAL_ID} = ? AND ${UserColumns.ID} <> ?`,
        [user.localId, user.id]
      );
      return ResultFactory.success(user);
    } catch (error) {
      return this.failure<LocalUser>('save user', error as Error);
    }
  }

  async saveUsers(users: LocalUser[]): Promise<Result<void, AppError>> {
    try {
      await this.upsertUsers(users);
      return ResultFactory.success<void>(undefined);
    } catch (error) {
      return this.failure<void>('save users', error as Error);
    }
  }

  async deleteUser(userId: number): Promise<Result<void, AppError>> {
    try {
      await this.dbManager.getStore().executeSql(
        `DELETE FROM ${Tables.USERS} WHERE ${UserColumns.ID} = ?`, [userId]);
      return ResultFactory.success<void>(undefined);
    } catch (error) {
      return this.failure<void>('delete user', error as Error);
    }
  }

  async updateSyncStatus(userId: number, status: SyncStatus, errorMessage?: string): Promise<Result<void, AppError>> {
    try {
      let changes = `${UserColumns.SYNC_STATUS} = ?, ${UserColumns.UPDATED_AT} = ?`;
      const args: relationalStore.ValueType[] = [status, Date.now()];
      if (status === SyncStatus.SYNCED) {
        changes += `, ${UserColumns.SYNC_ATTEMPTS} = 0, ${UserColumns.SYNC_ERROR} = NULL`;
      } else if (status === SyncStatus.SYNC_FAILED && errorMessage) {
        changes += `, ${UserColumns.SYNC_ATTEMPTS} = ${UserColumns.SYNC_ATTEMPTS} + 1, ${UserColumns.SYNC_ERROR} = ?`;
        args.push(errorMessage);
      }
      args.push(userId);
      await this.dbManager.getStore().executeSql(
        `UPDATE ${Tables.USERS} SET ${changes} WHERE ${UserColumns.ID} = ?`, args);
      return ResultFactory.success<void>(undefined);
    } catch (error) {
      return this.failure<void>('update sync status', error as Error);
    }
  }

  async clearAllData(): Promise<Result<void, AppError>> {
    try {
      const store = this.dbManager.getStore();
      await store.executeSql(`DELETE FROM ${Tables.USERS}`);
      await store.executeSql(`DELETE FROM ${Tables.SYNC_METADATA}`);
      return ResultFactory.success<void>(undefined);
    } catch (error) {
      return this.failure<void>('clear data', error as Error);
    }
  }

  // ===== Sync Metadata =====

  async getLastSyncTime(): Promise<number | undefined> {
    try {
      const resultSet = await this.dbManager.getStore().querySql(
        `SELECT ${SyncMetadataColumns.VALUE} FROM ${Tables.SYNC_METADATA} WHERE ${SyncMetadataColumns.KEY} = ?`,
        [LAST_SYNC_KEY]
      );
      try {
        return resultSet.goToFirstRow() ? Number(resultSet.getString(0)) : undefined;
      } finally {
        resultSet.close();
      }
    } catch (error) {
      Logger.e(TAG, `Failed to get last sync time: ${error}`);
      return undefined;
    }
  }

  async setLastSyncTime(timestamp: number): Promise<void> {
    try {
      await this.dbManager.getStore().executeSql(
        `INSERT OR REPLACE INTO ${Tables.SYNC_METADATA} ` +
          `(${SyncMetadataColumns.KEY}, ${SyncMetadataColumns.VALUE}) VALUES (?, ?)`,
        [LAST_SYNC_KEY, timestamp.toString()]
      );
    } catch (error) {
      Logger.e(TAG, `Failed to set last sync time: ${error}`);
    }
  }

  // ===== Private Helper Methods =====

  private async upsertUsers(users: LocalUser[]): Promise<void> {
    for (let start = 0; start < users.length; start += MAX_USERS_PER_STATEMENT) {
      const batch = users.slice(start, start + MAX_USERS_PER_STATEMENT);
      const args: relationalStore.ValueType[] = [];
      // Seal everything first: if encryption fails, the database has not been touched.
      for (const user of batch) {
        args.push(
          user.id,
          await this.sealPersonalData(user),
          user.syncStatus,
          user.localId,
          user.createdAt,
          user.updatedAt,
          user.syncAttempts,
          user.syncError ?? null,
          user.version
        );
      }
      const rows = batch.map((_user: LocalUser): string => USER_PLACEHOLDERS).join(', ');
      await this.dbManager.getStore().executeSql(
        `INSERT OR REPLACE INTO ${Tables.USERS} (${USER_COLUMNS}) VALUES ${rows}`, args);
    }
  }

  private async queryUsers(clause: string, args: relationalStore.ValueType[]): Promise<LocalUser[]> {
    const resultSet = await this.dbManager.getStore().querySql(
      `SELECT ${USER_COLUMNS} FROM ${Tables.USERS} ${clause}`, args);
    const rows: StoredUser[] = [];
    try {
      while (resultSet.goToNextRow()) {
        rows.push(this.readRow(resultSet));
      }
    } finally {
      resultSet.close();
    }

    const users: LocalUser[] = [];
    for (const row of rows) {
      users.push(await this.toLocalUser(row));
    }
    return users;
  }

  /** Column positions follow USER_COLUMNS */
  private readRow(resultSet: relationalStore.ResultSet): StoredUser {
    const row: StoredUser = {
      id: resultSet.getLong(0),
      personalData: resultSet.getString(1),
      syncStatus: resultSet.getString(2),
      localId: resultSet.getString(3),
      createdAt: resultSet.getLong(4),
      updatedAt: resultSet.getLong(5),
      syncAttempts: resultSet.getLong(6),
      syncError: resultSet.isColumnNull(7) ? undefined : resultSet.getString(7),
      version: resultSet.getLong(8)
    };
    return row;
  }

  private async toLocalUser(row: StoredUser): Promise<LocalUser> {
    const opened = await this.secureStorage.open(row.personalData, this.ownerOf(row.id));
    const personal = parseJson<PersonalData>(opened, 'decrypted user data');
    return new LocalUserImpl(
      row.id,
      personal.email,
      personal.firstName,
      personal.lastName,
      personal.avatar,
      row.syncStatus as SyncStatus,
      row.localId,
      row.createdAt,
      row.updatedAt,
      row.syncAttempts,
      row.syncError,
      row.version
    );
  }

  private async sealPersonalData(user: LocalUser): Promise<string> {
    const personal: PersonalData = {
      email: user.email,
      firstName: user.firstName,
      lastName: user.lastName,
      avatar: user.avatar
    };
    return this.secureStorage.seal(JSON.stringify(personal), this.ownerOf(user.id));
  }

  private ownerOf(userId: number): string {
    return `user:${userId}`;
  }

  private failure<T>(operation: string, error: Error): Result<T, AppError> {
    Logger.e(TAG, `Failed to ${operation}: ${error}`);
    return ResultFactory.failure(AppErrorFactory.databaseError(operation, error));
  }
}
