import {
  User,
  UserImpl,
  CreateUserRequest,
  UpdateUserRequest,
  PaginatedUsers,
  LocalUser,
  SyncStatus,
  LocalUserImpl
} from '../../domain/models/User';
import { PendingChange, PendingOperation, RefusedChange, SendResult } from '../../domain/models/PendingChange';
import { Result, Success, Failure } from '../../domain/models/Result';
import { AppError, AppErrorFactory, AppErrorOptions, ErrorCode } from '../../domain/models/AppError';
import { IUserRepository } from '../../domain/repository/UserRepository';
import { IUserRepositoryService, IUserLocalDataSource } from '../../core/di/interfaces';
import { UserApiService } from '../api/UserApiService';
import { LruCache } from '../cache/LruCache';
import { ObservableCache, ValueUnsubscribe } from '../cache/ObservableCache';
import { ApiConfig } from '../api/ApiConfig';
import { Logger } from '../../core/logging/Logger';
import { NetworkMonitor } from '../../core/network/NetworkMonitor';
import { CacheEventBus } from '../../core/cache/CacheEventBus';

const TAG = 'UserRepositoryImpl';

/** Errors after which trying the other changes makes no sense either */
const NO_ANSWER: ErrorCode[] = [
  ErrorCode.NETWORK_ERROR, ErrorCode.NETWORK_TIMEOUT, ErrorCode.NETWORK_NO_CONNECTION
];
const REFUSED_MESSAGE = 'The server did not accept this change. It is kept in the user list, ' +
  'where you can send it again or discard it.';

/**
 * Repository implementation following the offline-first pattern.
 * The local database is the single source of truth.
 * Network data is used to sync and update the local cache.
 *
 * Every write is stored with the user as an unsent change first and then sent from there, online or
 * offline. A user with an unsent change keeps the version of this device until the server has it.
 */
export class UserRepositoryImpl implements IUserRepository, IUserRepositoryService {
  private apiService: UserApiService;
  private localDataSource: IUserLocalDataSource;
  private pageCache: LruCache<number, PaginatedUsers>;
  private userCache: ObservableCache<number, User>;
  private pageCacheTimestamps: Map<number, number>;
  /** End of the queue of local changes, see exclusive() */
  private lastLocalWork: Promise<void> = Promise.resolve();
  private runningPass: Promise<SendResult> | null = null;
  private userBeingSent: number | undefined = undefined;
  /** Server ids of users created on this device; screens may still hold the first id */
  private serverIds: Map<number, number> = new Map();
  /** Refusals for the caller that made the change */
  private refusalErrors: Map<number, AppError> = new Map();

  constructor(localDataSource: IUserLocalDataSource) {
    this.apiService = new UserApiService();
    this.localDataSource = localDataSource;
    this.pageCache = new LruCache(20, ApiConfig.CACHE_TTL, 'pageCache');
    this.userCache = new ObservableCache(100, ApiConfig.CACHE_TTL, 'userCache');
    this.pageCacheTimestamps = new Map();

    Logger.d(TAG, 'UserRepository initialized');
  }

  /**
   * Subscribes to changes for a specific user (like Android's getUserFlow)
   * @param userId The user ID to observe
   * @param callback Called when the user changes
   * @returns Unsubscribe function
   */
  subscribeToUser(userId: number, callback: (user: User | undefined) => void): ValueUnsubscribe<User> {
    return this.userCache.subscribeToKey(userId, callback);
  }

  /**
   * Initialize the repository
   */
  async initialize(): Promise<void> {
    await this.localDataSource.initialize();
    Logger.d(TAG, 'Repository data sources initialized');
  }

  // ===== Remote Operations =====

  async fetchUsersFromNetwork(page: number): Promise<Result<PaginatedUsers, AppError>> {
    Logger.d(TAG, `Fetching users from network, page=${page}`);

    const result = await this.apiService.getUsers(page);

    if (result.isFailure) {
      return result;
    }

    const answer = (result as Success<PaginatedUsers>).value;
    const users = await this.storeServerUsers(answer.users, answer.page >= answer.totalPages);
    const shownPage: PaginatedUsers = {
      users: users,
      page: answer.page,
      perPage: answer.perPage,
      total: answer.total,
      totalPages: answer.totalPages
    };

    // Update memory cache
    this.pageCache.put(page, shownPage);
    this.pageCacheTimestamps.set(page, Date.now());
    for (const u of users) {
      this.userCache.put(u.id, u);
    }

    Logger.d(TAG, `Cached ${users.length} users for page ${page}`);
    return new Success<PaginatedUsers>(shownPage);
  }

  /**
   * Stores users of the server, except those with an unsent change.
   * @param isLastPage users created on this device are listed after the last user of the server
   * @returns the users to show: with the unsent changes, without the deleted ones
   */
  private async storeServerUsers(serverUsers: User[], isLastPage: boolean): Promise<User[]> {
    return this.exclusive<User[]>(async (): Promise<User[]> => {
      const pendingResult = await this.localDataSource.getPendingSyncUsers();
      if (pendingResult.isFailure) {
        // Unknown what is unsent: storing could overwrite it
        return serverUsers;
      }
      const unsent = new Map<number, LocalUser>();
      for (const change of (pendingResult as Success<LocalUser[]>).value) {
        unsent.set(change.id, change);
      }

      const shown: User[] = [];
      const toStore: LocalUser[] = [];
      for (const u of serverUsers) {
        const change = unsent.get(u.id);
        if (!change) {
          toStore.push(LocalUserImpl.fromUser(u));
          shown.push(u);
        } else if (PendingChange.operationOf(change) !== PendingOperation.DELETE) {
          shown.push(this.toUser(change));
        }
      }
      if (isLastPage) {
        unsent.forEach((change: LocalUser) => {
          if (PendingChange.operationOf(change) === PendingOperation.CREATE) {
            shown.push(this.toUser(change));
          }
        });
      }
      await this.localDataSource.saveUsers(toStore);
      return shown;
    });
  }

  async fetchUserFromNetwork(userId: number): Promise<Result<User, AppError>> {
    Logger.d(TAG, `Fetching user ${userId} from network`);

    const result = await this.apiService.getUserById(userId);

    if (result.isSuccess) {
      // Update local cache
      const shown = await this.storeServerUsers([(result as Success<User>).value], false);
      if (shown.length === 0) {
        return new Failure<AppError>(AppErrorFactory.apiNotFound(`User ${userId}`));
      }

      // Update memory cache
      this.userCache.put(userId, shown[0]);

      Logger.d(TAG, `Cached user ${userId}`);
      return new Success<User>(shown[0]);
    }

    return result;
  }

  async createUserOnNetwork(request: CreateUserRequest): Promise<Result<User, AppError>> {
    Logger.d(TAG, `Creating user on network`);
    return this.apiService.createUser(request);
  }

  async updateUserOnNetwork(request: UpdateUserRequest): Promise<Result<User, AppError>> {
    Logger.d(TAG, `Updating user ${request.id} on network`);
    return this.apiService.updateUser(request);
  }

  async deleteUserFromNetwork(userId: number): Promise<Result<void, AppError>> {
    Logger.d(TAG, `Deleting user ${userId} from network`);
    return this.apiService.deleteUser(userId);
  }

  // ===== Local Operations =====

  async getAllUsersFromLocal(): Promise<Result<LocalUser[], AppError>> {
    return this.localDataSource.getAllUsers();
  }

  async getUsersFromLocal(page: number, perPage: number): Promise<Result<LocalUser[], AppError>> {
    return this.localDataSource.getUsersForPage(page, perPage);
  }

  async getUserFromLocal(userId: number): Promise<Result<LocalUser | undefined, AppError>> {
    return this.localDataSource.getUserById(userId);
  }

  async saveUserToLocal(user: LocalUser): Promise<Result<LocalUser, AppError>> {
    const result = await this.localDataSource.saveUser(user);

    if (result.isSuccess) {
      // Invalidate page caches since data changed
      this.invalidateAllCache();
    }

    return result;
  }

  async saveUsersToLocal(users: LocalUser[]): Promise<Result<void, AppError>> {
    return this.localDataSource.saveUsers(users);
  }

  async deleteUserFromLocal(userId: number): Promise<Result<void, AppError>> {
    const result = await this.localDataSource.deleteUser(userId);

    if (result.isSuccess) {
      // Remove from caches
      this.userCache.remove(userId);
      this.invalidateAllCache();
    }

    return result;
  }

  async getPendingSyncUsers(): Promise<Result<LocalUser[], AppError>> {
    return this.localDataSource.getPendingSyncUsers();
  }

  async updateSyncStatus(userId: number, status: SyncStatus, error?: string): Promise<Result<void, AppError>> {
    return this.localDataSource.updateSyncStatus(userId, status, error);
  }

  async clearLocalData(): Promise<Result<void, AppError>> {
    const result = await this.localDataSource.clearAllData();

    if (result.isSuccess) {
      this.pageCache.clear();
      this.userCache.clear();
      this.pageCacheTimestamps.clear();
    }

    return result;
  }

  async getLocalUserCount(): Promise<Result<number, AppError>> {
    return this.localDataSource.getUserCount();
  }

  // ===== Cache Operations =====

  isPageCacheValid(page: number): boolean {
    const timestamp = this.pageCacheTimestamps.get(page);
    if (!timestamp) return false;

    const age = Date.now() - timestamp;
    const isValid = age < ApiConfig.CACHE_TTL;

    Logger.d(TAG, `Page ${page} cache valid: ${isValid} (age: ${age}ms)`);
    return isValid;
  }

  invalidatePageCache(page: number): void {
    this.pageCache.remove(page);
    this.pageCacheTimestamps.delete(page);
    Logger.d(TAG, `Invalidated cache for page ${page}`);
  }

  invalidateAllCache(): void {
    this.pageCache.clear();
    this.pageCacheTimestamps.clear();
    CacheEventBus.emitInvalidateAll();
    Logger.d(TAG, 'Invalidated all page caches');
  }

  async getLastSyncTime(): Promise<number | undefined> {
    return this.localDataSource.getLastSyncTime();
  }

  async setLastSyncTime(timestamp: number): Promise<void> {
    await this.localDataSource.setLastSyncTime(timestamp);
  }

  // ===== High-Level Operations (Offline-First) =====

  /**
   * Gets users with offline-first strategy (unsent changes go first, see sendPendingChanges):
   * 1. Return cached data immediately if available
   * 2. Fetch from network in background
   * 3. If offline, return local data
   */
  async getUsers(page: number, forceRefresh: boolean = false): Promise<Result<PaginatedUsers, AppError>> {
    Logger.d(TAG, `getUsers page=${page}, forceRefresh=${forceRefresh}`);

    // Check memory cache first (fastest)
    if (!forceRefresh && this.isPageCacheValid(page)) {
      const cached = this.pageCache.get(page);
      if (cached) {
        Logger.d(TAG, 'Returning from memory cache');
        return new Success<PaginatedUsers>(cached);
      }
    }

    // Check if online
    const isOnline = await NetworkMonitor.isNetworkAvailable();

    if (isOnline) {
      if (page === 1) {
        await this.sendPendingChanges();
      }

      // Try network first when online
      const networkResult = await this.fetchUsersFromNetwork(page);

      if (networkResult.isSuccess) {
        await this.setLastSyncTime(Date.now());
        return networkResult;
      }

      // Network failed, try local
      Logger.w(TAG, 'Network failed, falling back to local data');
    }

    // Return local data (offline mode or network failure)
    const localResult = await this.getUsersFromLocal(page, ApiConfig.PAGE_SIZE);

    if (localResult.isSuccess) {
      const successLocalResult = localResult as Success<LocalUser[]>;
      const countResult = await this.getLocalUserCount();
      const total = countResult.isSuccess ? (countResult as Success<number>).value : successLocalResult.value.length;

      const users: User[] = [];
      for (const lu of successLocalResult.value) {
        users.push(this.toUser(lu));
      }

      const paginatedUsers: PaginatedUsers = {
        users: users,
        page: page,
        perPage: ApiConfig.PAGE_SIZE,
        total: total,
        totalPages: Math.ceil(total / ApiConfig.PAGE_SIZE)
      };

      Logger.d(TAG, 'Returning local data');
      return new Success<PaginatedUsers>(paginatedUsers);
    }

    return new Failure<AppError>(AppErrorFactory.noConnection());
  }

  /**
   * Gets a single user with offline-first strategy
   */
  async getUser(requestedId: number): Promise<Result<User, AppError>> {
    const userId = this.currentId(requestedId);
    Logger.d(TAG, `getUser userId=${userId}`);

    // Check memory cache
    const cached = this.userCache.get(userId);
    if (cached) {
      Logger.d(TAG, 'Returning from memory cache');
      return new Success<User>(cached);
    }

    const local = await this.findLocalUser(userId);
    if (local && PendingChange.operationOf(local) === PendingOperation.DELETE) {
      return new Failure<AppError>(AppErrorFactory.apiNotFound(`User ${userId}`));
    }

    // Check if online
    const isOnline = await NetworkMonitor.isNetworkAvailable();

    if (isOnline) {
      const networkResult = await this.fetchUserFromNetwork(userId);
      if (networkResult.isSuccess) {
        return networkResult;
      }
    }

    // Try local
    if (local) {
      return new Success<User>(this.toUser(local));
    }

    return new Failure<AppError>(AppErrorFactory.apiNotFound(`User ${userId}`));
  }

  /**
   * Searches users locally by query
   */
  async searchUsers(query: string): Promise<Result<User[], AppError>> {
    Logger.d(TAG, `searchUsers queryLength=${query.length}`);

    const localResult = await this.getAllUsersFromLocal();
    if (localResult.isFailure) {
      return new Failure<AppError>((localResult as Failure<AppError>).error);
    }

    const successResult = localResult as Success<LocalUser[]>;
    const lowerQuery = query.toLowerCase();
    const filteredUsers: User[] = [];

    for (const lu of successResult.value) {
      if (PendingChange.operationOf(lu) !== PendingOperation.DELETE &&
          (lu.firstName.toLowerCase().includes(lowerQuery) ||
          lu.lastName.toLowerCase().includes(lowerQuery) ||
          lu.email.toLowerCase().includes(lowerQuery))) {
        filteredUsers.push(this.toUser(lu));
      }
    }

    Logger.d(TAG, `Found ${filteredUsers.length} users matching query`);
    return new Success<User[]>(filteredUsers);
  }

  /**
   * Creates a user on this device and sends it.
   * Fails when it could not be stored, or when the server refuses it; then it is kept as refused.
   */
  async createUser(request: CreateUserRequest): Promise<Result<User, AppError>> {
    Logger.d(TAG, 'Creating user');
    const pendingUser = LocalUserImpl.createPending(
      request.email, request.firstName, request.lastName, request.avatar);

    const stored = await this.exclusive<Result<LocalUser, AppError>>(
      async (): Promise<Result<LocalUser, AppError>> => this.saveUserToLocal(pendingUser));
    if (stored.isFailure) {
      return new Failure<AppError>((stored as Failure<AppError>).error);
    }

    const result = await this.sendAndRead(pendingUser);
    CacheEventBus.emitUserCreated(this.currentId(pendingUser.id));
    return result;
  }

  /**
   * Updates a user on this device and sends the change.
   * Fails when it could not be stored, or when the server refuses it; then it is kept as refused.
   */
  async updateUser(request: UpdateUserRequest): Promise<Result<User, AppError>> {
    Logger.d(TAG, `Updating user ${request.id}`);

    const stored = await this.exclusive<Result<LocalUser, AppError>>(
      async (): Promise<Result<LocalUser, AppError>> => this.storeUpdate(request));
    if (stored.isFailure) {
      return new Failure<AppError>((stored as Failure<AppError>).error);
    }

    const updated = (stored as Success<LocalUser>).value;
    const result = await this.sendAndRead(updated);
    CacheEventBus.emitUserUpdated(this.currentId(updated.id));
    return result;
  }

  private async storeUpdate(request: UpdateUserRequest): Promise<Result<LocalUser, AppError>> {
    const userId = this.currentId(request.id);
    const localResult = await this.getUserFromLocal(userId);
    if (localResult.isFailure) {
      return new Failure<AppError>((localResult as Failure<AppError>).error);
    }
    const current = (localResult as Success<LocalUser | undefined>).value;
    const operation = current ? PendingChange.operationOf(current) : undefined;
    if (!current || operation === PendingOperation.DELETE) {
      return new Failure<AppError>(AppErrorFactory.apiNotFound(`User ${userId}`));
    }

    // A user the server does not know yet stays a new user, now with the new values
    const newStatus = PendingChange.statusOf(operation ?? PendingOperation.UPDATE);
    const content = UserImpl.create(userId, request.email, request.firstName, request.lastName, request.avatar);
    this.userCache.remove(userId);
    this.refusalErrors.delete(userId);
    return this.saveUserToLocal(
      LocalUserImpl.withSync(current, content, newStatus, 0, undefined, current.version + 1));
  }

  /**
   * Deletes a user on this device and sends the deletion.
   * Fails when it could not be stored, or when the server refuses it; then it is kept as refused.
   */
  async deleteUser(requestedId: number): Promise<Result<void, AppError>> {
    Logger.d(TAG, `Deleting user ${requestedId}`);

    const stored = await this.exclusive<Result<LocalUser | undefined, AppError>>(
      async (): Promise<Result<LocalUser | undefined, AppError>> => this.storeDeletion(requestedId));
    if (stored.isFailure) {
      return new Failure<AppError>((stored as Failure<AppError>).error);
    }

    const marked = (stored as Success<LocalUser | undefined>).value;
    let refusal: AppError | undefined = undefined;
    if (marked) {
      await this.sendWhenOnline();
      refusal = this.takeRefusal(this.currentId(marked.id));
    }
    CacheEventBus.emitUserDeleted(this.currentId(requestedId));
    if (refusal) {
      return new Failure<AppError>(refusal);
    }
    return new Success<void>(undefined);
  }

  /** @returns the user marked for deletion, undefined when there is nothing to send */
  private async storeDeletion(requestedId: number): Promise<Result<LocalUser | undefined, AppError>> {
    const userId = this.currentId(requestedId);
    const localResult = await this.getUserFromLocal(userId);
    if (localResult.isFailure) {
      return localResult;
    }
    const current = (localResult as Success<LocalUser | undefined>).value;
    if (!current) {
      return new Failure<AppError>(AppErrorFactory.apiNotFound(`User ${userId}`));
    }

    this.userCache.remove(userId);
    this.refusalErrors.delete(userId);
    if (PendingChange.operationOf(current) === PendingOperation.CREATE && this.userBeingSent !== userId) {
      // The server never heard of this user
      const removed = await this.deleteUserFromLocal(userId);
      if (removed.isFailure) {
        return new Failure<AppError>((removed as Failure<AppError>).error);
      }
      return new Success<LocalUser | undefined>(undefined);
    }
    return this.saveUserToLocal(LocalUserImpl.markForDeletion(current));
  }

  // ===== Unsent Changes =====

  /**
   * Sends all unsent changes that were not refused. A call during a running pass waits for that
   * pass, which also sends what was stored meanwhile.
   */
  async sendPendingChanges(): Promise<SendResult> {
    if (!this.runningPass) {
      this.runningPass = this.runPass();
    }
    return this.runningPass;
  }

  private async runPass(): Promise<SendResult> {
    const failedUsers = new Set<number>();
    let sentCount = 0;
    let refusedCount = 0;
    let isAnswering = true;

    while (true) {
      if (!isAnswering) {
        this.runningPass = null;
        break;
      }
      const change = await this.exclusive<LocalUser | undefined>(
        async (): Promise<LocalUser | undefined> => this.takeNextChange(failedUsers));
      if (!change) {
        break;
      }
      const error = await this.sendChange(change);
      this.userBeingSent = undefined;
      if (!error) {
        sentCount++;
      } else if (error.recoverable) {
        failedUsers.add(change.id);
        isAnswering = !NO_ANSWER.includes(error.code);
      } else {
        refusedCount++;
      }
    }

    if (sentCount + refusedCount > 0) {
      this.invalidateAllCache();
    }
    const result: SendResult = {
      sentCount: sentCount,
      failedCount: failedUsers.size,
      refusedCount: refusedCount
    };
    return result;
  }

  private async takeNextChange(failedUsers: Set<number>): Promise<LocalUser | undefined> {
    const pendingResult = await this.localDataSource.getPendingSyncUsers();
    if (pendingResult.isFailure) {
      this.runningPass = null;
      return undefined;
    }
    for (const change of (pendingResult as Success<LocalUser[]>).value) {
      if (failedUsers.has(change.id) || PendingChange.refusalOf(change) !== undefined) {
        continue;
      }
      if (change.id < 0 && PendingChange.operationOf(change) === PendingOperation.DELETE) {
        // Created and deleted here; the server never confirmed the creation
        await this.localDataSource.deleteUser(change.id);
        continue;
      }
      this.userBeingSent = change.id;
      return change;
    }
    // A change stored after this look needs a new pass
    this.runningPass = null;
    return undefined;
  }

  /** @returns undefined when the server has the change and this device knows it */
  private async sendChange(change: LocalUser): Promise<AppError | undefined> {
    Logger.d(TAG, `Sending ${PendingChange.operationOf(change)} of user ${change.id}`);
    let answer: User | undefined = undefined;
    let error: AppError | undefined = undefined;

    if (PendingChange.operationOf(change) === PendingOperation.DELETE) {
      const deleted = await this.deleteUserFromNetwork(change.id);
      if (deleted.isFailure) {
        error = (deleted as Failure<AppError>).error;
        if (error.code === ErrorCode.API_NOT_FOUND) {
          // Already gone: that is what the user wanted
          error = undefined;
        }
      }
    } else {
      const sent = await this.sendContent(change);
      if (sent.isFailure) {
        error = (sent as Failure<AppError>).error;
      } else {
        answer = (sent as Success<User>).value;
      }
    }

    return this.exclusive<AppError | undefined>(async (): Promise<AppError | undefined> => {
      if (error) {
        return this.keepChange(change, error);
      }
      return this.finishChange(change, answer);
    });
  }

  private async sendContent(change: LocalUser): Promise<Result<User, AppError>> {
    const userId = change.id;
    if (PendingChange.operationOf(change) === PendingOperation.CREATE) {
      return this.createUserOnNetwork({
        email: change.email,
        firstName: change.firstName,
        lastName: change.lastName,
        avatar: change.avatar
      });
    }
    return this.updateUserOnNetwork({
      id: userId,
      email: change.email,
      firstName: change.firstName,
      lastName: change.lastName,
      avatar: change.avatar
    });
  }

  /**
   * Stores that the server has a change, unless the user changed the same user again meanwhile:
   * then the newer change stays unsent, under the id of the server.
   */
  private async finishChange(change: LocalUser, answer: User | undefined): Promise<AppError | undefined> {
    const stored = await this.findLocalUser(change.id);
    let saved: Result<LocalUser, AppError> | Result<void, AppError> = new Success<void>(undefined);

    if (answer) {
      if (answer.id !== change.id) {
        this.serverIds.set(change.id, answer.id);
        this.userCache.remove(change.id);
      }
      if (stored && stored.version === change.version) {
        saved = await this.localDataSource.saveUser(
          LocalUserImpl.withSync(stored, answer, SyncStatus.SYNCED, 0, undefined, stored.version));
        this.userCache.put(answer.id, answer);
      } else if (stored && answer.id !== change.id) {
        const isDeleted = PendingChange.operationOf(stored) === PendingOperation.DELETE;
        const content = UserImpl.create(
          answer.id, stored.email, stored.firstName, stored.lastName, stored.avatar);
        saved = await this.localDataSource.saveUser(LocalUserImpl.withSync(stored, content,
          isDeleted ? SyncStatus.PENDING_DELETE : SyncStatus.PENDING_UPDATE, 0, undefined, stored.version));
      }
    } else {
      saved = await this.localDataSource.deleteUser(change.id);
    }

    if (saved.isFailure) {
      // Do not send it again in this pass
      return AppErrorFactory.syncError('Change was sent but not marked as sent');
    }
    return undefined;
  }

  /** Keeps a change that was not delivered: for the next pass, or as refused for the user */
  private async keepChange(change: LocalUser, error: AppError): Promise<AppError> {
    const stored = await this.findLocalUser(change.id);
    const operation = PendingChange.operationOf(change);
    if (stored && operation !== undefined && stored.version === change.version) {
      const reason = error.debugInfo ?? error.code;
      const syncError = error.recoverable ? error.code : PendingChange.refusedError(reason);
      const saved = await this.localDataSource.saveUser(LocalUserImpl.withSync(stored, stored,
        PendingChange.statusOf(operation), stored.syncAttempts + 1, syncError, stored.version));
      if (saved.isFailure) {
        return AppErrorFactory.syncError('Refusal could not be stored');
      }
      if (!error.recoverable) {
        const options: AppErrorOptions = { debugInfo: error.debugInfo, recoverable: false };
        this.refusalErrors.set(change.id, new AppError(error.code, error.message, REFUSED_MESSAGE, options));
      }
    }
    Logger.w(TAG, `Change of user ${change.id} not delivered: ${error.code}`);
    return error;
  }

  async getRefusedChanges(): Promise<Result<RefusedChange[], AppError>> {
    const pendingResult = await this.localDataSource.getPendingSyncUsers();
    if (pendingResult.isFailure) {
      return new Failure<AppError>((pendingResult as Failure<AppError>).error);
    }
    const refused: RefusedChange[] = [];
    for (const user of (pendingResult as Success<LocalUser[]>).value) {
      const reason = PendingChange.refusalOf(user);
      const operation = PendingChange.operationOf(user);
      if (reason !== undefined && operation !== undefined) {
        const change: RefusedChange = { user: user, operation: operation, reason: reason };
        refused.push(change);
      }
    }
    return new Success<RefusedChange[]>(refused);
  }

  /** Sends the refused changes once more */
  async resendRefusedChanges(): Promise<void> {
    await this.exclusive<void>(async (): Promise<void> => {
      for (const change of await this.readRefused()) {
        await this.localDataSource.saveUser(LocalUserImpl.withSync(change.user, change.user,
          PendingChange.statusOf(change.operation), 0, undefined, change.user.version + 1));
      }
    });
    this.invalidateAllCache();
    await this.sendWhenOnline();
  }

  /** Gives up the refused changes and shows what the server has instead */
  async discardRefusedChanges(): Promise<void> {
    for (const change of await this.readRefused()) {
      const userId = change.user.id;
      let isGone = change.operation === PendingOperation.CREATE;
      let serverUser: User | undefined = undefined;
      if (!isGone) {
        const result = await this.apiService.getUserById(userId);
        if (result.isSuccess) {
          serverUser = (result as Success<User>).value;
        } else {
          // When the server cannot be asked now, the next refresh of the list brings its version
          isGone = change.operation === PendingOperation.DELETE ||
            (result as Failure<AppError>).error.code === ErrorCode.API_NOT_FOUND;
        }
      }
      await this.exclusive<void>(async (): Promise<void> => {
        const stored = await this.findLocalUser(userId);
        if (stored?.version !== change.user.version) {
          return;
        }
        if (isGone) {
          await this.localDataSource.deleteUser(userId);
        } else {
          await this.localDataSource.saveUser(LocalUserImpl.withSync(
            change.user, serverUser ?? change.user, SyncStatus.SYNCED, 0, undefined, change.user.version));
        }
      });
      this.userCache.remove(userId);
    }
    this.invalidateAllCache();
  }

  private async readRefused(): Promise<RefusedChange[]> {
    const result = await this.getRefusedChanges();
    return result.isSuccess ? (result as Success<RefusedChange[]>).value : [];
  }

  private async sendWhenOnline(): Promise<void> {
    if (await NetworkMonitor.isNetworkAvailable()) {
      await this.sendPendingChanges();
    }
  }

  /** @returns the user as stored after sending, or the refusal of the server */
  private async sendAndRead(change: LocalUser): Promise<Result<User, AppError>> {
    await this.sendWhenOnline();
    const refusal = this.takeRefusal(this.currentId(change.id));
    if (refusal) {
      return new Failure<AppError>(refusal);
    }
    const stored = await this.findLocalUser(this.currentId(change.id));
    return new Success<User>(this.toUser(stored ?? change));
  }

  private takeRefusal(userId: number): AppError | undefined {
    const refusal = this.refusalErrors.get(userId);
    this.refusalErrors.delete(userId);
    return refusal;
  }

  private currentId(userId: number): number {
    return this.serverIds.get(userId) ?? userId;
  }

  private async findLocalUser(userId: number): Promise<LocalUser | undefined> {
    const result = await this.localDataSource.getUserById(userId);
    return result.isSuccess ? (result as Success<LocalUser | undefined>).value : undefined;
  }

  private toUser(user: LocalUser): User {
    return UserImpl.create(user.id, user.email, user.firstName, user.lastName, user.avatar);
  }

  /**
   * Runs work that reads users and then writes them, one after the other: otherwise a change made
   * between the read and the write would be lost. The work must not call exclusive() itself.
   */
  private async exclusive<T>(work: () => Promise<T>): Promise<T> {
    const previous = this.lastLocalWork;
    let finished: () => void = () => {};
    this.lastLocalWork = new Promise<void>((resolve: () => void) => {
      finished = resolve;
    });
    await previous;
    try {
      return await work();
    } finally {
      finished();
    }
  }

  /**
   * Cleanup resources
   */
  destroy(): void {
    this.apiService.destroy();
    this.pageCache.clear();
    this.userCache.clear();
    Logger.d(TAG, 'Repository destroyed');
  }
}
