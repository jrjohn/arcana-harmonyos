/**
 * DataMigration - one-time move of the user data from Preferences (plain text) to the encrypted
 * RelationalStore.
 *
 * Preferences stays the only valid copy until every migrated record has been read back from the new
 * store and compared. Then a single Preferences flush records the migration as done and removes the
 * plain copy. An interruption before that flush means the next start copies again from scratch;
 * after it, the new store is the only one used and the migration never runs again.
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { IUserLocalDataSource } from '../../core/di/interfaces';
import { LocalUser, LocalUserImpl } from '../../domain/models/User';
import { Result, Success, Failure } from '../../domain/models/Result';
import { AppError } from '../../domain/models/AppError';
import { parseJson } from '../../core/utils/Json';
import { Logger } from '../../core/logging/Logger';

const TAG = 'DataMigration';
const PREFERENCES_NAME = 'arcana_users';
const USERS_KEY = 'users_data';
const LAST_SYNC_KEY = 'last_sync_time';
const MIGRATION_VERSION_KEY = 'migration_version';
const CURRENT_MIGRATION_VERSION = 1;

export class DataMigration {
  private context: common.UIAbilityContext;
  private target: IUserLocalDataSource;

  constructor(context: common.UIAbilityContext, target: IUserLocalDataSource) {
    this.context = context;
    this.target = target;
  }

  /**
   * Migrates when it has not been done yet.
   * @returns true when the target store holds the data and must be used from now on; false when the
   *          migration could not be completed, so Preferences is still complete and must be used
   *          until the next start tries again.
   */
  async run(): Promise<boolean> {
    const prefs = await preferences.getPreferences(this.context, PREFERENCES_NAME);
    const doneVersion = await prefs.get(MIGRATION_VERSION_KEY, 0) as number;
    if (doneVersion >= CURRENT_MIGRATION_VERSION) {
      return true;
    }

    try {
      const usersJson = await prefs.get(USERS_KEY, '[]') as string;
      const lastSyncTime = await prefs.get(LAST_SYNC_KEY, 0) as number;
      const users = this.parseUsers(usersJson);

      await this.target.initialize();
      await this.copy(users, lastSyncTime);
      await this.verify(users, lastSyncTime);
      await this.finish(prefs, usersJson, lastSyncTime);

      Logger.i(TAG, `Migrated ${users.length} users to RelationalStore`);
      return true;
    } catch (error) {
      Logger.e(TAG, `Migration not completed, keeping the Preferences store for this session: ${error}`);
      return false;
    }
  }

  private parseUsers(usersJson: string): LocalUser[] {
    const stored = parseJson<LocalUser[]>(usersJson, 'stored user data');
    // syncAttempts and version may be missing in data written by early versions
    return stored.map((u: LocalUser): LocalUser => new LocalUserImpl(
      u.id,
      u.email,
      u.firstName,
      u.lastName,
      u.avatar,
      u.syncStatus,
      u.localId,
      u.createdAt,
      u.updatedAt,
      u.syncAttempts ?? 0,
      u.syncError,
      u.version ?? 1
    ));
  }

  /** Starts from an empty target: whatever an interrupted attempt left there was never in use */
  private async copy(users: LocalUser[], lastSyncTime: number): Promise<void> {
    this.unwrap<void>(await this.target.clearAllData());
    this.unwrap<void>(await this.target.saveUsers(users));
    if (lastSyncTime > 0) {
      await this.target.setLastSyncTime(lastSyncTime);
    }
  }

  private async verify(users: LocalUser[], lastSyncTime: number): Promise<void> {
    const migrated = this.unwrap<LocalUser[]>(await this.target.getAllUsers());
    if (migrated.length !== users.length) {
      throw new Error(`verification failed: ${migrated.length} of ${users.length} users readable`);
    }
    const migratedById = new Map<number, LocalUser>();
    for (const user of migrated) {
      migratedById.set(user.id, user);
    }
    for (const user of users) {
      const copy = migratedById.get(user.id);
      if (copy === undefined || !this.isSame(user, copy)) {
        throw new Error(`verification failed: user ${user.id} differs`);
      }
    }
    if ((await this.target.getLastSyncTime() ?? 0) !== lastSyncTime) {
      throw new Error('verification failed: last sync time differs');
    }
  }

  private isSame(a: LocalUser, b: LocalUser): boolean {
    return a.email === b.email &&
      a.firstName === b.firstName &&
      a.lastName === b.lastName &&
      a.avatar === b.avatar &&
      a.syncStatus === b.syncStatus &&
      a.localId === b.localId &&
      a.createdAt === b.createdAt &&
      a.updatedAt === b.updatedAt &&
      a.syncAttempts === b.syncAttempts &&
      a.syncError === b.syncError &&
      a.version === b.version;
  }

  /**
   * Marks the migration done and removes the plain copy in one flush. When the flush fails the
   * in-memory Preferences are put back, because the Preferences store keeps serving this session.
   */
  private async finish(prefs: preferences.Preferences, usersJson: string, lastSyncTime: number): Promise<void> {
    try {
      await prefs.put(MIGRATION_VERSION_KEY, CURRENT_MIGRATION_VERSION);
      await prefs.delete(USERS_KEY);
      await prefs.delete(LAST_SYNC_KEY);
      await prefs.flush();
    } catch (error) {
      await prefs.put(USERS_KEY, usersJson);
      await prefs.put(LAST_SYNC_KEY, lastSyncTime);
      await prefs.delete(MIGRATION_VERSION_KEY);
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  private unwrap<T>(result: Result<T, AppError>): T {
    if (result.isFailure) {
      throw (result as Failure<AppError>).error;
    }
    return (result as Success<T>).value;
  }
}
