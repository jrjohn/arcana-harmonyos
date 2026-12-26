import { IUserRepositoryService, ISyncManager } from '../di/interfaces';
import { LocalUser } from '../../domain/models/User';
import { PendingChange } from '../../domain/models/PendingChange';
import { Success } from '../../domain/models/Result';
import { NetworkMonitor, NetworkStatus, UnsubscribeCallback } from '../network/NetworkMonitor';
import { Logger } from '../logging/Logger';
import { BackgroundScheduler, WorkType, DEFAULT_WORK_CONFIGS } from '../scheduling/BackgroundScheduler';
import { CacheEvent, CacheEventBus, CacheEventType, EventUnsubscribe } from '../cache/CacheEventBus';
import { injectable } from '../di/decorators';

const TAG = 'SyncManager';

/**
 * Sync state for tracking sync progress
 */
export interface SyncState {
  isSyncing: boolean;
  /** Changes that will be sent; refused ones are not counted */
  pendingCount: number;
  lastSyncTime: number | undefined;
  lastSyncError: string | undefined;
}

/**
 * Sync state change callback
 */
export type SyncStateCallback = (state: SyncState) => void;

/**
 * Unsubscribe callback class for sync state
 */
export class SyncUnsubscribeCallback {
  private callback: SyncStateCallback;
  private callbacks: Set<SyncStateCallback>;

  constructor(callback: SyncStateCallback, callbacks: Set<SyncStateCallback>) {
    this.callback = callback;
    this.callbacks = callbacks;
  }

  unsubscribe(): void {
    this.callbacks.delete(this.callback);
  }
}

/**
 * Manages offline-first synchronization of user data.
 * Decides when unsent changes are sent: when the app starts or comes to the foreground, when the
 * connection returns, and again after a failure. The repository sends them. This works while the
 * app runs; the background work of the system (SyncWorker) does not send anything yet.
 *
 * Uses IUserRepositoryService interface for dependency inversion.
 */
@injectable()
export class SyncManager implements ISyncManager {
  private repository: IUserRepositoryService;
  private callbacks: Set<SyncStateCallback> = new Set();
  private syncInProgress: boolean = false;
  private isDestroyed: boolean = false;
  private syncState: SyncState;
  private networkUnsubscribe: UnsubscribeCallback | null = null;
  private syncTimeoutId: number | null = null;
  private changesUnsubscribe: EventUnsubscribe | null = null;
  private retryTimeoutId: number | null = null;
  private backgroundScheduler: BackgroundScheduler;
  private isBackgroundSchedulerInitialized: boolean = false;

  private initSyncState(): void {
    this.syncState = {
      isSyncing: false,
      pendingCount: 0,
      lastSyncTime: undefined,
      lastSyncError: undefined
    };
  }

  // Retry configuration: the delay doubles from the first to the longest
  private readonly firstRetryDelayMs = 30000;
  private readonly longestRetryDelayMs = 300000;
  private retryDelayMs = 30000;
  private readonly syncIntervalMs = 30000; // 30 seconds (for foreground fallback)

  constructor(repository: IUserRepositoryService) {
    this.repository = repository;
    this.backgroundScheduler = new BackgroundScheduler();
    this.syncState = {
      isSyncing: false,
      pendingCount: 0,
      lastSyncTime: undefined,
      lastSyncError: undefined
    };
    this.setupNetworkListener(); // NOSONAR javascript:S7059
    this.setupChangeListener(); // NOSONAR javascript:S7059
    this.updatePendingCount(); // NOSONAR javascript:S7059
    this.initializeBackgroundScheduler(); // NOSONAR javascript:S7059
  }

  /**
   * Initialize background scheduler for persistent sync
   */
  private async initializeBackgroundScheduler(): Promise<void> {
    try {
      // Register sync callback
      this.backgroundScheduler.registerCallback(WorkType.SYNC, async () => {
        await this.triggerSync();
      });

      // Start the scheduler
      await this.backgroundScheduler.start();
      this.isBackgroundSchedulerInitialized = true;
      Logger.i(TAG, 'Background scheduler initialized for persistent sync');
    } catch (error) {
      Logger.e(TAG, `Failed to initialize background scheduler: ${error}`);
      // Fall back to timeout-based scheduling
      this.isBackgroundSchedulerInitialized = false;
    }
  }

  /**
   * Keeps the pending count up to date with the changes the user makes
   */
  private setupChangeListener(): void {
    this.changesUnsubscribe = CacheEventBus.subscribe((event: CacheEvent) => {
      if (event.type !== CacheEventType.SYNC_COMPLETED && event.type !== CacheEventType.INVALIDATE_PAGE) {
        this.updatePendingCount();
      }
    });
  }

  /**
   * Sets up network connectivity listener
   */
  private setupNetworkListener(): void {
    this.networkUnsubscribe = NetworkMonitor.subscribe((state) => {
      Logger.d(TAG, `Network state changed: ${state.status}`);

      if (state.status === NetworkStatus.AVAILABLE) {
        // Network restored, trigger sync
        this.triggerSync();
      }
    });
  }

  /**
   * Subscribes to sync state changes
   */
  subscribe(callback: SyncStateCallback): SyncUnsubscribeCallback {
    this.callbacks.add(callback);
    callback(this.copySyncState(this.syncState));

    return new SyncUnsubscribeCallback(callback, this.callbacks);
  }

  /**
   * Gets current sync state
   */
  getState(): SyncState {
    return this.copySyncState(this.syncState);
  }

  /**
   * Creates a copy of the sync state
   */
  private copySyncState(state: SyncState): SyncState {
    const copy: SyncState = {
      isSyncing: state.isSyncing,
      pendingCount: state.pendingCount,
      lastSyncTime: state.lastSyncTime,
      lastSyncError: state.lastSyncError
    };
    return copy;
  }

  /**
   * Triggers a sync operation
   */
  async triggerSync(): Promise<void> {
    if (this.syncInProgress) {
      Logger.d(TAG, 'Sync already in progress');
      return;
    }

    const isOnline = await NetworkMonitor.isNetworkAvailable();
    if (!isOnline) {
      Logger.d(TAG, 'Network not available, skipping sync');
      return;
    }

    await this.performSync();
  }

  /**
   * Performs the actual sync operation
   */
  private async performSync(): Promise<void> {
    this.syncInProgress = true;
    this.syncState.isSyncing = true;
    this.notifySyncStateChanged();
    Logger.i(TAG, 'Starting sync...');

    const endTimer = Logger.time(TAG, 'Sync operation');

    try {
      const result = await this.repository.sendPendingChanges();
      const successCount = result.sentCount;
      const failureCount = result.failedCount + result.refusedCount;

      // Update last sync time
      await this.repository.setLastSyncTime(Date.now());

      Logger.i(TAG, `Sync completed: ${successCount} success, ${failureCount} failed`);

      this.syncState.isSyncing = false;
      this.syncState.lastSyncTime = Date.now();
      this.syncState.lastSyncError = failureCount > 0 ? `${failureCount} items failed to sync` : undefined;
      this.notifySyncStateChanged();

      // Emit sync completed event for cache invalidation
      CacheEventBus.emitSyncCompleted(successCount, failureCount);
    } catch (error) {
      Logger.e(TAG, `Sync failed: ${error}`);
      this.syncState.isSyncing = false;
      this.syncState.lastSyncError = String(error);
      this.notifySyncStateChanged();
    } finally {
      this.syncInProgress = false;
      await this.updatePendingCount();
      endTimer.end();
    }
  }

  /**
   * Updates pending count and plans the next attempt
   */
  private async updatePendingCount(): Promise<void> {
    const result = await this.repository.getPendingSyncUsers();
    if (result.isSuccess) {
      const successResult = result as Success<LocalUser[]>;
      this.syncState.pendingCount = successResult.value
        .filter((user: LocalUser): boolean => PendingChange.refusalOf(user) === undefined).length;
      this.notifySyncStateChanged();
      this.scheduleRetry();
    }
  }

  /**
   * Sends what is still unsent again later, even when the connection never went away
   */
  private scheduleRetry(): void {
    if (this.syncState.pendingCount === 0) {
      this.cancelRetry();
      this.retryDelayMs = this.firstRetryDelayMs;
      return;
    }
    if (this.retryTimeoutId !== null || this.isDestroyed) {
      return;
    }
    const timeoutId: number = setTimeout(async () => {
      this.retryTimeoutId = null;
      this.retryDelayMs = Math.min(this.retryDelayMs * 2, this.longestRetryDelayMs);
      await this.triggerSync();
      await this.updatePendingCount();
    }, this.retryDelayMs);
    this.retryTimeoutId = timeoutId;
  }

  private cancelRetry(): void {
    if (this.retryTimeoutId !== null) {
      clearTimeout(this.retryTimeoutId);
      this.retryTimeoutId = null;
    }
  }

  /**
   * Schedules background sync using WorkScheduler (persistent) with fallback to setTimeout
   *
   * WorkScheduler benefits:
   * - Survives app kills and device reboots (isPersisted: true)
   * - System manages optimal execution time based on battery/network
   * - Minimum interval: 2 hours for periodic, immediate for one-time
   */
  async scheduleBackgroundSync(): Promise<void> {
    // Try to use WorkScheduler for persistent background sync
    if (this.isBackgroundSchedulerInitialized) {
      try {
        // Schedule one-time immediate sync
        const scheduled = await this.backgroundScheduler.scheduleOneTimeWork(WorkType.SYNC, 0);
        if (scheduled) {
          Logger.d(TAG, 'Background sync scheduled via WorkScheduler');
          return;
        }
      } catch (error) {
        Logger.w(TAG, `WorkScheduler scheduling failed, falling back to timeout: ${error}`);
      }
    }

    // Fallback to setTimeout for immediate foreground sync
    if (this.syncTimeoutId !== null) {
      clearTimeout(this.syncTimeoutId);
    }

    const timeoutId: number = setTimeout(async () => {
      Logger.d(TAG, 'Background sync triggered (timeout fallback)');
      await this.triggerSync();
    }, this.syncIntervalMs);
    this.syncTimeoutId = timeoutId;

    Logger.d(TAG, `Background sync scheduled in ${this.syncIntervalMs}ms (timeout fallback)`);
  }

  /**
   * Schedule periodic background sync that survives app restarts
   * This should be called once during app initialization
   */
  async schedulePeriodicSync(): Promise<boolean> {
    if (!this.isBackgroundSchedulerInitialized) {
      Logger.w(TAG, 'Background scheduler not initialized, cannot schedule periodic sync');
      return false;
    }

    try {
      const config = DEFAULT_WORK_CONFIGS[WorkType.SYNC];
      const scheduled = await this.backgroundScheduler.schedulePeriodicWork(config);
      if (scheduled) {
        Logger.i(TAG, `Periodic sync scheduled every ${config.intervalMinutes} minutes`);
      }
      return scheduled;
    } catch (error) {
      Logger.e(TAG, `Failed to schedule periodic sync: ${error}`);
      return false;
    }
  }

  /**
   * Check if periodic sync is already scheduled
   */
  async isPeriodicSyncScheduled(): Promise<boolean> {
    if (!this.isBackgroundSchedulerInitialized) {
      return false;
    }
    return await this.backgroundScheduler.isWorkScheduled(WorkType.SYNC);
  }

  /**
   * Cancel all scheduled background sync tasks
   */
  async cancelScheduledSync(): Promise<void> {
    if (this.isBackgroundSchedulerInitialized) {
      await this.backgroundScheduler.cancelWork(WorkType.SYNC);
      Logger.d(TAG, 'Scheduled sync cancelled');
    }

    if (this.syncTimeoutId !== null) {
      clearTimeout(this.syncTimeoutId);
      this.syncTimeoutId = null;
    }
  }

  /**
   * Notifies subscribers of state changes
   */
  private notifySyncStateChanged(): void {
    const stateCopy = this.copySyncState(this.syncState);
    this.callbacks.forEach(callback => {
      try {
        callback(stateCopy);
      } catch (error) {
        Logger.e(TAG, `Error in sync callback: ${error}`);
      }
    });
  }

  /**
   * Cleanup resources
   */
  destroy(): void {
    this.isDestroyed = true;
    this.cancelRetry();
    if (this.changesUnsubscribe) {
      this.changesUnsubscribe.unsubscribe();
      this.changesUnsubscribe = null;
    }

    if (this.networkUnsubscribe) {
      this.networkUnsubscribe.unsubscribe();
      this.networkUnsubscribe = null;
    }

    if (this.syncTimeoutId !== null) {
      clearTimeout(this.syncTimeoutId);
      this.syncTimeoutId = null;
    }

    // Stop background scheduler
    if (this.isBackgroundSchedulerInitialized) {
      this.backgroundScheduler.stop();
      this.isBackgroundSchedulerInitialized = false;
    }

    this.callbacks.clear();
    Logger.d(TAG, 'SyncManager destroyed');
  }
}
