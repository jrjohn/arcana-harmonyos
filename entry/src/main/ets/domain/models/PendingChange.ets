import { LocalUser, SyncStatus } from './User';

/**
 * What the server still has to be told about a user
 */
export enum PendingOperation {
  CREATE = 'create',
  UPDATE = 'update',
  DELETE = 'delete'
}

/**
 * A change the server refused for good. It stays on this device until the user resends or discards it.
 */
export interface RefusedChange {
  readonly user: LocalUser;
  readonly operation: PendingOperation;
  /** What the server answered, e.g. "HTTP 422" */
  readonly reason: string;
}

/**
 * Outcome of one pass over the unsent changes
 */
export interface SendResult {
  readonly sentCount: number;
  /** Not delivered yet; sent again later */
  readonly failedCount: number;
  /** Refused by the server during this pass; not sent again by itself */
  readonly refusedCount: number;
}

/** Marks a sync error as a refusal; other errors in that column are only informative */
const REFUSED = 'refused: ';

/** Written by app versions up to 1.0.0 together with SyncStatus.SYNC_FAILED */
export const FAILED_DELETE = 'Delete failed';

/**
 * Reads and writes the unsent change that is stored with a user (sync status and sync error).
 */
export class PendingChange {
  /**
   * The operation to send, or undefined when the server has everything.
   * Earlier versions replaced the operation by SYNC_FAILED after a failure and could give a user
   * created offline (negative id) the status of an update.
   */
  static operationOf(user: LocalUser): PendingOperation | undefined {
    if (user.syncStatus === SyncStatus.SYNCED) {
      return undefined;
    }
    if (user.syncStatus === SyncStatus.PENDING_DELETE ||
      (user.syncStatus === SyncStatus.SYNC_FAILED && user.syncError === FAILED_DELETE)) {
      return PendingOperation.DELETE;
    }
    if (user.id < 0 || user.syncStatus === SyncStatus.PENDING_CREATE) {
      return PendingOperation.CREATE;
    }
    return PendingOperation.UPDATE;
  }

  static statusOf(operation: PendingOperation): SyncStatus {
    switch (operation) {
      case PendingOperation.CREATE:
        return SyncStatus.PENDING_CREATE;
      case PendingOperation.DELETE:
        return SyncStatus.PENDING_DELETE;
      default:
        return SyncStatus.PENDING_UPDATE;
    }
  }

  /** What the server answered when it refused the change, undefined when it did not */
  static refusalOf(user: LocalUser): string | undefined {
    if (user.syncStatus !== SyncStatus.SYNCED && user.syncError !== undefined && user.syncError.startsWith(REFUSED)) {
      return user.syncError.substring(REFUSED.length);
    }
    return undefined;
  }

  static refusedError(reason: string): string {
    return `${REFUSED}${reason}`;
  }
}
