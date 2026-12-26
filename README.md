# Arcana HarmonyOS

<div align="center">

![HarmonyOS](.github/badges/harmonyos-next-6-0-2-22-blue-0e78d052.svg)
![API](.github/badges/api-6-0-2-22-blue-d53d81f1.svg)
![ArkTS](.github/badges/arkts-strict-mode-3178c6-f48e447b.svg)
![Architecture](.github/badges/architecture-clean-mvvm-purple-f2d3577d.svg)

Tests: 646 jest tests run in CI · line coverage 85.1% of the jest-scoped files (measured 2026-12-26 with `tools/run-jest.sh`)

**Production-Grade HarmonyOS NEXT Application**

*Clean Architecture | Offline-First | Type-Safe DI | MVVM Input/Output Pattern*

[Features](#-key-features) | [Architecture](#-architecture-evaluation) | [Getting Started](#-getting-started) | [Documentation](#-documentation)

</div>

<!-- agent-managed badges START -->
<p align="center">
  <a href="https://arcana.boo/sonarqube/dashboard?id=harmonyos-app"><img src=".github/badges/quality-gate-ok-brightgreen-7365c32e.svg" alt="Quality Gate"></a>
  <a href="https://arcana.boo/jenkins/job/harmonyos-app-pipeline-mb/job/main/"><img src=".github/badges/build-passing-brightgreen-f2a434e1.svg" alt="Build"></a>
</p>
<!-- agent-managed badges END -->
<!-- arch-rank START -->
<p align="center">
  <img src=".github/badges/arch-qube-100-0-100-blue-61d09e06.svg" alt="arch-qube">
  <img src=".github/badges/grade-a-brightgreen-1f1e6c73.svg" alt="Grade">
  <img src=".github/badges/arch-gate-pass-brightgreen-887cab17.svg" alt="Architecture Gate">
</p>
<!-- arch-rank END -->

---

## Start here

| Task | Command / rule |
|---|---|
| AI coding agents (Claude Code, Codex, Cursor, Copilot, Gemini) | Read [`AGENTS.md`](AGENTS.md) first — it is the single source of the layering rules. A task is not done until `tools/arch-check.sh` exits 0. |
| New product | `tools/new-app.sh <app-name> <dest-dir>` — copies the full layered skeleton + `AGENTS.md` + checks and installs the git hooks. Do **not** copy individual folders into a new project: the rules and checks would not come along. |
| New feature | `tools/new-feature.sh <FeatureName>` |
| Fresh clone of this repo | Run `tools/install-hooks.sh` once (git does not install hooks on clone). |
| Architecture check | `tools/arch-check.sh` — needs Docker only; pulls the pinned arch-qube image (version in `tools/arch-qube.version`, kept current by Renovate) from public ghcr.io, no login. No Docker: use the `pipx` command in `AGENTS.md`. |
| No CI server needed | Run `tools/arch-check.sh` before every commit/PR (AI agents must run it before reporting done). If you do have CI, wire the same script in. |

## Overview

Arcana HarmonyOS is an **enterprise-grade reference implementation** showcasing modern HarmonyOS 6 (NEXT) development with **Clean Architecture**, **Offline-First design**, and **ArkTS strict mode** best practices. This is a port of the acclaimed [Arcana Android](https://github.com/jrjohn/arcana-android) application, maintaining architectural parity while leveraging HarmonyOS-native capabilities.

### Three Pillars

| Pillar | Description |
|--------|-------------|
| **Clean Architecture** | Strict four-layer separation (Presentation/Domain/Data/Core) with zero cross-layer dependencies |
| **Offline-First Design** | Local store (`IUserLocalDataSource`) as source of truth; unsent changes are sent while the app runs, see [Offline changes](#offline-changes) |
| **Type-Safe DI** | InversifyJS-style IoC container with decorators, lifecycle hooks, and compile-time validation |

---

## Architecture Evaluation

> The grades and x/10 scores in this section and in *Architecture Ranking* are the authors' qualitative self-assessment, not a measured result. The measured architecture score is the arch-qube badge at the top (updated by CI).

### Overall Grade: A+ (9.2/10)

<table>
<tr>
<td width="50%">

| Component | Grade | Score |
|-----------|-------|-------|
| Architecture Pattern | A+ | 9.5/10 |
| Dependency Injection | A+ | 9.5/10 |
| Offline Support | A | 9.0/10 |
| MVVM Implementation | A+ | 9.5/10 |
| Code Quality | A | 9.0/10 |
| Testing | A | 8.5/10 |

</td>
<td width="50%">

| Component | Grade | Score |
|-----------|-------|-------|
| Database Layer | A | 8.5/10 |
| Network Layer | A | 9.0/10 |
| Security | A- | 8.0/10 |
| Performance | A | 8.5/10 |
| Maintainability | A+ | 9.5/10 |
| Documentation | A | 8.5/10 |

</td>
</tr>
</table>

### Comparison Metrics

| Metric | Arcana HarmonyOS | Industry Average |
|--------|------------------|------------------|
| Offline Support | Offline reads and writes, unsent changes sent later | Basic caching only |
| Architecture Layers | 4 strict layers | 2-3 mixed layers |
| Test Coverage | 85.1% lines of jest-scoped files (2026-12-26) | — |
| DI Implementation | Full IoC container | Manual injection |
| Type Safety | Strict mode compliant | Standard mode |

---

## Architecture Ranking

### Industry Comparison

<table>
<tr>
<td width="50%">

#### Overall Score: A+ (9.2/10)

| Ranking Category | Percentile |
|------------------|------------|
| **vs. All HarmonyOS Apps** | Top 1% |
| **vs. Mobile Enterprise Apps** | Top 5% |
| **vs. Reference Implementations** | Top 10% |
| **vs. Android Clean Architecture** | Parity (equal) |

</td>
<td width="50%">

#### Maturity Model Level

| Level | Status |
|-------|--------|
| Level 1: Ad-hoc | Passed |
| Level 2: Managed | Passed |
| Level 3: Defined | Passed |
| Level 4: Measured | Passed |
| Level 5: Optimizing | **Current** |

**Classification: Enterprise-Grade Reference Implementation**

</td>
</tr>
</table>

### Detailed Component Scoring

<table>
<tr>
<td width="33%">

#### Architecture (9.5/10)
| Criterion | Score |
|-----------|-------|
| Layer Separation | 10/10 |
| Dependency Direction | 10/10 |
| Abstraction Quality | 9/10 |
| Scalability | 10/10 |
| Domain Independence | 9/10 |

</td>
<td width="33%">

#### Code Quality (9.0/10)
| Criterion | Score |
|-----------|-------|
| Error Handling | 9/10 |
| Type Safety | 9/10 |
| SOLID Principles | 9/10 |
| Memory Safety | 9/10 |
| Code Clarity | 9/10 |

</td>
<td width="34%">

#### Infrastructure (8.7/10)
| Criterion | Score |
|-----------|-------|
| Offline Support | 9/10 |
| Security (HUKS encryption of personal data) | — |
| Background Sync (experimental: sends nothing while the app is closed) | — |
| Caching Strategy | 9/10 |
| Network Handling | 8/10 |

</td>
</tr>
</table>

### Platform Comparison Matrix

| Aspect | Arcana HarmonyOS | Arcana Android | iOS VIPER | Typical Apps |
|--------|------------------|----------------|-----------|--------------|
| **Architecture Grade** | A+ (9.5/10) | A+ (9.5/10) | A (8.5/10) | C (5/10) |
| **Offline-First** | Queued writes, last writer wins | Queued writes, last writer wins | Manual | Cache Only |
| **DI Framework** | IoC Container | Hilt | Manual | None |
| **Type Safety** | Strict Mode | Kotlin Strong | Swift Strong | Weak |
| **Test Coverage** | 85.1% of the jest-scoped files | see its README | — | — |
| **Error Handling** | Result<T,E> | Result<T,E> | throws | try/catch |
| **Background Persistence** | Experimental (WorkScheduler, sends nothing yet) | WorkManager | BGTask | None |
| **Security** | AES-256-GCM | EncryptedPrefs | Keychain | SharedPrefs |

### Design Pattern Inventory

| Pattern | Implementation Quality | Usage |
|---------|----------------------|-------|
| **Dependency Injection** | 9/10 | Full IoC container with lifecycle hooks |
| **Repository** | 10/10 | Offline-first with sync queue |
| **MVVM Input/Output/Effect** | 9.5/10 | Type-safe discriminated unions |
| **Observer/Reactive** | 9/10 | State/Effect subscriptions |
| **Factory** | 8/10 | LocalUserFactory, immutable updates |
| **Builder** | 8/10 | ApiEndpoint declarative API |
| **Singleton** | 8/10 | Logger, RdbStoreManager |
| **Adapter** | 7/10 | DTO → Domain mapping |
| **Unsubscribe** | 9/10 | Memory leak prevention |

### Strengths Summary

| Category | Key Strength | Evidence |
|----------|-------------|----------|
| **Architecture** | Textbook 4-layer Clean Architecture | Zero cross-layer dependencies |
| **Offline** | Reading, creating, editing and deleting users work offline | `jest-tests/OfflineChanges.test.ts` |
| **Type Safety** | Railway-oriented programming | Result<T,E>, sealed unions |
| **Testing** | 646 jest tests in CI | `tools/run-jest.sh` |
| **ArkTS Innovation** | Creative language workarounds | Factory methods, builders |

### Known Limitations

| Limitation | Severity | Workaround Status |
|------------|----------|-------------------|
| No runtime reflection | Medium | Builder pattern implemented |
| No i18n in ViewModels | Low | Message keys solution |
| Manual DI registration | Low | Code generator possible |
| No cert pinning | Medium | Implementation needed |
| Authentication not included | Expected | Demo scope (reqres.in) |

---

## Architecture Pros and Cons

### Strengths

<table>
<tr>
<td width="50%">

#### Clean Architecture Benefits
| Strength | Description |
|----------|-------------|
| **Strict Layer Separation** | 4 distinct layers with unidirectional dependencies - Presentation → Domain ← Data ← Core |
| **Domain Independence** | Pure business logic with zero framework dependencies, enabling platform migration |
| **Testability** | Each layer can be tested in isolation with mocked dependencies |
| **Maintainability** | Changes in one layer don't ripple through others |

#### Offline-First Excellence
| Strength | Description |
|----------|-------------|
| **Local-First Truth** | One local store as single source of truth: RelationalStore, or Preferences until the migration has been verified |
| **Optimistic Updates** | Stored on the device first, then sent |
| **Smart Sync Queue** | Unsent changes are kept until the server has them; after a temporary failure again after 30 s, then slower, up to every 5 min |
| **Conflicts** | Last writer wins: an unsent change is sent as it is and replaces what the server has, also when somebody else changed the user meanwhile. There is no conflict detection |
| **Refused Changes** | A change the server refuses (4xx) is kept and shown in the list until the user sends it again or discards it |
| **Network Awareness** | Unsent changes are sent when the connection returns, at app start and when the app comes to the foreground |

</td>
<td width="50%">

#### Type Safety & Patterns
| Strength | Description |
|----------|-------------|
| **Result<T, E> Type** | Railway-oriented error handling eliminates null checks |
| **Input/Output/Effect** | Clean ViewModel pattern with typed actions and side effects |
| **Observable Cache** | Reactive subscriptions for real-time UI updates |
| **Sealed Union Types** | Compile-time exhaustive pattern matching |

#### Infrastructure Quality
| Strength | Description |
|----------|-------------|
| **IoC Container** | InversifyJS-style DI with decorators and lifecycle hooks |
| **Background Workers** | Experimental: `SyncWorker` is scheduled with WorkScheduler, but only writes a log line; it sends nothing while the app is closed |
| **Multi-Level Caching** | Memory (LruCache) → Local DB → Network |
| **CacheEventBus** | Cross-component cache invalidation coordination |
| **HUKS Security** | User email, name and avatar encrypted with AES-256-GCM before they are stored |

</td>
</tr>
</table>

### Limitations

<table>
<tr>
<td width="50%">

#### ArkTS Language Constraints
| Limitation | Impact | Workaround |
|------------|--------|------------|
| **No Runtime Reflection** | Cannot implement true Retrofit/Ktorfit style decorators | Builder pattern for declarative APIs |
| **No `any`/`unknown` Types** | Requires explicit type casting everywhere | Use `as` casting with proper type guards |
| **No Spread Operators** | Cannot use `{...obj}` for object copies | Explicit property assignment or factory methods |
| **No Computed Properties** | Cannot use `{[key]: value}` syntax | String literal keys only |
| **Limited `throw`** | Must throw `Error` instances, not arbitrary values | Wrap errors in `new Error()` |

#### Architectural Trade-offs
| Limitation | Impact | Mitigation |
|------------|--------|------------|
| **Complexity Overhead** | 4-layer architecture may be overkill for simple apps | Use for medium-large scale projects |
| **Learning Curve** | Requires understanding of Clean Architecture, MVVM, DI patterns | Comprehensive documentation and examples |
| **Boilerplate Code** | More code due to interfaces, factories, mappers | Code generation could help (future) |

</td>
<td width="50%">

#### Implementation Gaps
| Limitation | Impact | Future Improvement |
|------------|--------|-------------------|
| **No i18n in ViewModels** | ViewModels can't use `$r()` directly | Inject ResourceManager or use message keys |
| **Manual DI Registration** | No annotation scanning like Hilt | Code generator for binding registration |
| **No Generic HTTP Client** | ArkTS can't infer types at runtime | Explicit mapper functions required |
| **Object Literals Forbidden** | Must use classes for all data structures | `*Impl` classes for every interface |

#### Comparison with Alternatives
| vs. Simple Architecture | Trade-off |
|-------------------------|-----------|
| Faster initial development | Less maintainable at scale |
| Less abstraction overhead | Tighter coupling |
| Smaller codebase | Harder to test |

| vs. Android (Kotlin) | ArkTS Limitation |
|---------------------|------------------|
| Hilt annotation scanning | Manual registration |
| Retrofit interface definitions | Builder pattern APIs |
| Data classes with copy() | Factory methods |
| Coroutines Flow | Callback-based subscriptions |

</td>
</tr>
</table>

### When to Use This Architecture

| Project Scale | Recommendation |
|---------------|----------------|
| **Small (1-5 screens)** | Consider simpler MVC/MVP - this architecture may be overkill |
| **Medium (5-15 screens)** | Ideal fit - benefits outweigh complexity |
| **Large (15+ screens)** | Highly recommended - scales well with team size |
| **Enterprise** | Perfect - supports multiple teams, offline requirements, strict testing |

### ArkTS-Specific Patterns Invented

Due to ArkTS limitations, this project introduces several patterns not found in standard TypeScript:

```typescript
// 1. Class-based Constants (no object literals)
export class UserColumns {
  static readonly ID: string = 'id';
  static readonly EMAIL: string = 'email';
}

// 2. Factory Methods for Immutable Updates (no spread)
static copyWithUpdates(user: LocalUser, ...): LocalUser {
  return new LocalUserImpl(user.id, newEmail, ...);
}

// 3. Explicit Type Casting with Guards (no any/unknown)
if (ResultFactory.isSuccess(result)) {
  const success = result as Success<User>;
  return success.value;
}

// 4. Builder Pattern for Declarative APIs (no decorators at runtime)
const endpoint = Endpoint.get<User>('/users/{id}')
  .pathParam('id')
  .mapResponse(UserMapper.fromRaw)
  .build();

// 5. String Literal Keys (no computed properties)
const bucket: ValuesBucket = {
  'id': user.id,        // Not [COL_ID]: user.id
  'email': user.email
};
```

---

## Key Features

### Architecture & Patterns
- **Clean Architecture** - Four distinct layers with unidirectional dependencies
- **MVVM Input/Output/Effect** - Type-safe ViewModel pattern with sealed union actions
- **Dependency Injection** - Full InversifyJS-style IoC container with decorators
- **Result<T, E> Types** - Railway-oriented programming for error handling
- **Type-Safe Navigation** - Compile-time route validation with typed parameters

### Data Management
- **Offline-First Strategy** - One local store (`IUserLocalDataSource`, chosen in `AppContainer`) as single source of truth
- **Multi-Level Caching** - LRU cache (memory) + local user store (disk) + Network
- **RelationalStore (SQLite) storage** - The app stores users in SQLite (`UserLocalDataSourceRdbImpl`) and moves data from the earlier Preferences store once, keeping the old copy until the new one has been read back and compared. What was checked on a device and what was not: [Local storage and encryption](#local-storage-and-encryption)
- **Offline Changes** - Users created, edited or deleted without a connection are sent when it returns, while the app runs. See [Offline changes](#offline-changes)
- **Refused Changes** - What the server refuses stays in the list until the user sends it again or discards it
- **Background Sync (Experimental)** - `SyncWorker` is scheduled with WorkScheduler but does not send anything yet
- **Optimistic Updates** - Immediate UI updates with background persistence

### Quality & Security
- **Automated Tests in CI** - 646 jest tests; 85.1% line coverage of the jest-scoped files (measured 2026-12-26)
- **HUKS Encryption** - User email, name and avatar are encrypted with AES-256-GCM (`SecureStorageImpl`) before they reach the database. Checked on one device, see [Local storage and encryption](#local-storage-and-encryption)
- **ArkTS Strict Mode** - Full strict mode compliance with type safety
- **Real-time Validation** - RFC-compliant validators with user-friendly errors

---

## Technology Stack

<table>
<tr>
<td width="50%">

### Core Technologies
| Category | Technology |
|----------|------------|
| **Language** | ArkTS (TypeScript-based) |
| **UI Framework** | ArkUI (Declarative) |
| **Architecture** | Clean Architecture + MVVM |
| **SDK Target** | API 22 (HarmonyOS 6.0.2) |
| **SDK Minimum** | API 22 (HarmonyOS 6.0.2) |

</td>
<td width="50%">

### Infrastructure
| Category | Technology |
|----------|------------|
| **Network** | @kit.NetworkKit (HTTP) |
| **Database** | @kit.ArkData (RelationalStore; Preferences for data not yet migrated) |
| **Background** | WorkSchedulerExtensionAbility |
| **Security** | @kit.UniversalKeystoreKit (HUKS) |
| **Testing** | @ohos/hypium |

</td>
</tr>
</table>

---

## Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                      PRESENTATION LAYER                              │
│  ┌─────────────┐  ┌──────────────┐  ┌────────────────────────────┐  │
│  │   Pages     │  │  Components  │  │       ViewModels           │  │
│  │  (ArkUI)    │  │  (Reusable)  │  │  (Input/Output/Effect)     │  │
│  │             │  │              │  │  BaseViewModel<I, S, E>    │  │
│  └─────────────┘  └──────────────┘  └────────────────────────────┘  │
├─────────────────────────────────────────────────────────────────────┤
│                        DOMAIN LAYER                                  │
│  ┌─────────────┐  ┌──────────────┐  ┌────────────────────────────┐  │
│  │   Models    │  │  Validators  │  │     Repository             │  │
│  │ User, Result│  │ Email, Name  │  │    Interfaces              │  │
│  │   AppError  │  │    User      │  │  IUserRepository           │  │
│  └─────────────┘  └──────────────┘  └────────────────────────────┘  │
├─────────────────────────────────────────────────────────────────────┤
│                         DATA LAYER                                   │
│  ┌─────────────┐  ┌──────────────┐  ┌────────────────────────────┐  │
│  │ API Service │  │ Local Source │  │    Repository Impl         │  │
│  │   (HTTP)    │  │(RDB + Cache) │  │   (Offline-First)          │  │
│  │ UserApiImpl │  │  LruCache    │  │ Sync Queue + Retry         │  │
│  └─────────────┘  └──────────────┘  └────────────────────────────┘  │
├─────────────────────────────────────────────────────────────────────┤
│                         CORE LAYER                                   │
│  ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌───────────┐ │
│  │    DI    │ │ Network  │ │   Sync   │ │Analytics │ │  Security │ │
│  │Container │ │ Monitor  │ │ Manager  │ │ Service  │ │  Storage  │ │
│  └──────────┘ └──────────┘ └──────────┘ └──────────┘ └───────────┘ │
└─────────────────────────────────────────────────────────────────────┘
```

### Layer Responsibilities

| Layer | Purpose | Dependencies |
|-------|---------|--------------|
| **Presentation** | UI components, ViewModels, user interaction | Domain |
| **Domain** | Business logic, models, validators, repository interfaces | None (Pure) |
| **Data** | Repository implementations, API clients, local storage | Domain, Core |
| **Core** | Infrastructure, DI, networking, sync, analytics | None |

---

## Project Structure

```
entry/src/main/ets/
├── core/                              # Core Infrastructure (11 modules)
│   ├── di/                           # Dependency Injection
│   │   ├── Container.ets             # IoC container implementation
│   │   ├── decorators.ets            # @injectable, @inject, @postConstruct
│   │   ├── tokens.ets                # Service identifiers (TYPES)
│   │   ├── AppContainer.ets          # Composition root, app lifecycle
│   │   └── testing.ets               # Mock implementations
│   ├── analytics/                    # Event & screen tracking
│   ├── logging/                      # Logger service
│   ├── network/                      # Network connectivity monitor
│   ├── sync/                         # Background sync manager
│   ├── scheduling/                   # WorkScheduler integration
│   ├── security/                     # HUKS secure storage
│   ├── i18n/                         # Localization manager
│   └── navigation/                   # Type-safe navigation
├── data/                              # Data Layer (4 modules)
│   ├── api/                          # REST API client
│   │   ├── UserApiServiceImpl.ets    # HTTP implementation
│   │   └── dto/                      # Data transfer objects
│   ├── cache/                        # LRU cache with TTL
│   ├── local/                        # User stores and migration
│   │   ├── RdbStoreManager.ets       # Database lifecycle
│   │   ├── impl/                     # RelationalStore + earlier Preferences store
│   │   └── DataMigration.ets         # Preferences → RDB migration
│   └── repository/                   # Offline-first repository
├── domain/                            # Domain Layer (4 modules)
│   ├── models/                       # Pure domain models
│   │   ├── User.ets                  # User entity
│   │   ├── Result.ets                # Result<T, E> type
│   │   └── AppError.ets              # Error catalog (15+ codes)
│   ├── validators/                   # Input validators
│   ├── services/                     # Service interfaces
│   └── repository/                   # Repository interfaces
├── presentation/                      # Presentation Layer
│   ├── components/                   # Reusable UI components
│   └── viewmodel/                    # MVVM ViewModels
│       ├── BaseViewModel.ets         # Base<Input, State, Effect>
│       ├── UserListViewModel.ets     # List with search & pagination
│       ├── UserDetailViewModel.ets   # Detail view logic
│       └── UserFormViewModel.ets     # Create/Edit form logic
├── pages/                             # UI Pages (ArkUI)
│   ├── UserListPage.ets              # Main user list
│   ├── UserDetailPage.ets            # User details
│   ├── CreateUserPage.ets            # Create form
│   └── EditUserPage.ets              # Edit form
└── workers/                           # Background Workers
    └── SyncWorker.ets                # Persistent sync worker
```

### Code Statistics

| Metric | Value |
|--------|-------|
| Source Files | 72 ETS files |
| Source LOC | 18,961 lines |
| Test Files | 35 ohosTest files + 7 jest files |
| Test LOC (ohosTest) | 11,507 lines |
| Tests run in CI (jest) | 646 |

Counted 2026-12-26 (`find entry/src/main -name '*.ets'`, `wc -l`).

---

## MVVM Input/Output/Effect Pattern

The project implements a sophisticated **Input/Output/Effect** pattern for ViewModels:

```typescript
// Input - Type-safe user actions (union type)
type UserListInput =
  | { type: 'LoadUsers'; page: number; forceRefresh: boolean }
  | { type: 'SearchUsers'; query: string }
  | { type: 'DeleteUser'; userId: number }
  | { type: 'TriggerSync' }
  | { type: 'SelectUser'; userId: number };

// State - Observable UI state (immutable updates)
interface UserListState extends BaseState {
  users: User[];
  isLoading: boolean;
  error?: string;
  searchQuery: string;
  currentPage: number;
  hasMorePages: boolean;
  isOffline: boolean;
  syncStatus: SyncStatus;
  pendingCount: number;
}

// Effect - One-time side effects
type UserListEffect =
  | { type: 'NavigateToDetail'; userId: number }
  | { type: 'ShowDeleteConfirmation'; userId: number; userName: string }
  | { type: 'ShowMessage'; message: string; isError: boolean };
```

### ViewModel Usage

```typescript
@injectable()
class UserListViewModel extends BaseViewModel<UserListInput, UserListState, UserListEffect> {

  constructor(
    @inject(TYPES.UserRepository) private repository: IUserRepository,
    @inject(TYPES.SyncManager) private syncManager: ISyncManager
  ) {
    super(initialState);
  }

  processInput(input: UserListInput): void {
    switch (input.type) {
      case 'LoadUsers':
        this.loadUsers(input.page, input.forceRefresh);
        break;
      case 'SelectUser':
        this.emitEffect({ type: 'NavigateToDetail', userId: input.userId });
        break;
      // ... other cases
    }
  }
}
```

---

## Dependency Injection

### InversifyJS-Style IoC Container

```typescript
// 1. Define service with decorators
@injectable()
class UserRepository implements IUserRepository {
  constructor(
    @inject(TYPES.Logger) private logger: ILogger,
    @inject(TYPES.ApiService) private api: IUserApiService,
    @inject(TYPES.LocalDataSource) private local: IUserLocalDataSource
  ) {}

  @postConstruct()
  async initialize(): Promise<void> {
    await this.local.initialize();
  }

  @preDestroy()
  cleanup(): void {
    this.logger.d(TAG, 'Repository cleanup');
  }
}

// 2. Register in container
container.bind<IUserRepository>(TYPES.UserRepository)
  .to(UserRepository)
  .inSingletonScope();

// 3. Resolve anywhere
const repo = container.get<IUserRepository>(TYPES.UserRepository);
```

### Available Decorators

| Decorator | Purpose |
|-----------|---------|
| `@injectable()` | Marks class as injectable |
| `@inject(token)` | Constructor parameter injection |
| `@injectProperty(token)` | Property injection |
| `@postConstruct()` | Called after all dependencies injected |
| `@preDestroy()` | Called before disposal |
| `@optional()` | Marks dependency as optional |
| `@multiInject(token)` | Injects array of all bindings |

### Binding Scopes

| Scope | Description |
|-------|-------------|
| `inSingletonScope()` | One instance shared globally |
| `inTransientScope()` | New instance per resolution |
| `inRequestScope()` | One instance per request context |

---

## Offline-First Architecture

### Sync Strategy

```
┌─────────────────────────────────────────────────────────────────┐
│                      USER ACTION                                 │
└─────────────────────────┬───────────────────────────────────────┘
                          ▼
┌─────────────────────────────────────────────────────────────────┐
│                  1. OPTIMISTIC UPDATE                            │
│     Write to Local DB immediately (sync_status = PENDING)        │
└─────────────────────────┬───────────────────────────────────────┘
                          ▼
┌─────────────────────────────────────────────────────────────────┐
│                  2. SEND (while the app runs)                    │
│     The user row itself is the queue (users.sync_status)         │
└─────────────────────────┬───────────────────────────────────────┘
                          ▼
┌────────────────────┬────────────────────────────────────────────┐
│   ONLINE           │              OFFLINE                        │
│   ▼                │              ▼                              │
│   Sync to API      │              Stays in users.sync_status     │
│   ▼                │              ▼                              │
│   SUCCESS: mark    │              Wait for network               │
│   SYNCED           │              ▼                              │
│                    │              On restore: send all pending   │
└────────────────────┴────────────────────────────────────────────┘
```

### Sync Status Tracking

| Status | Description |
|--------|-------------|
| `SYNCED` | Confirmed synced with server |
| `PENDING_CREATE` | Local create waiting for sync |
| `PENDING_UPDATE` | Local update waiting for sync |
| `PENDING_DELETE` | Local delete waiting for sync |
| `SYNC_FAILED` | Only in data of version 1.0.0; read as the operation that had failed |

A pending row whose `sync_error` starts with `refused: ` was refused by the server and is not sent
again by itself.

### Offline changes

`jest-tests/OfflineChanges.test.ts` starts the real `AppContainer` with the real network code against
a fake server and checks this table.

| Situation | What happens |
|---|---|
| No connection, server not reachable, or HTTP 408, 425, 429, 5xx | The change stays on the device and is sent when the connection returns, at app start, when the app comes to the foreground, when the first page of the list is loaded, and on a timer (30 s, doubling to 5 min) |
| The server refuses the change (other 4xx) | The screen reports it. The change is kept, listed above the users and not sent again by itself. "Send again" repeats it, editing the user replaces it, "Discard" gives it up and loads the server's version |
| A deletion fails | It stays a deletion; the user does not come back. 404 and 410 count as deleted |
| The list is refreshed while changes are unsent | Unsent changes win over the server's data on this device |
| Somebody else changed the same user | Last writer wins: the whole user is replaced, without a warning |
| Several changes of one user | Only the latest state is sent; a user created and deleted offline is never sent |
| The answer to a creation is lost | The user is created again: the API has no idempotency key, so the server can end up with two |
| The app is closed | Nothing is sent until it is opened again |
| Update from version 1.0.0 | Its unsent changes are kept and sent, including those it had given up after three attempts. A failed deletion that 1.0.0 had already repeated as an update cannot be recovered |

Not verified on a device: the refused-changes list, and sending on a real connection change.

The default API (`reqres.in`) is a demo that accepts writes but does not store them, so the old values
come back with the next refresh. Point the app at a real backend to keep changes.

### Background Scheduler

**Experimental.** `BackgroundScheduler.schedulePeriodicWork(config)` registers work with
WorkScheduler; the configurations are in `DEFAULT_WORK_CONFIGS`. When the system starts `SyncWorker`,
`SyncExecutor.executePendingSync()` writes a log line and returns 0: it has no access to the user
store yet. Unsent changes are sent by `SyncManager` while the app runs.

---

## Local storage and encryption

`AppContainer.openUserStore` decides at start-up which store the app uses:

1. `DataMigration` checks whether the data of earlier versions has been moved. If so, the app uses
   RelationalStore from then on.
2. Otherwise it copies the users and the last sync time from Preferences into RelationalStore, reads
   every record back, decrypts it and compares all fields.
3. Only when everything matches does one Preferences flush record the migration as done and remove
   the plain copy. If the app stops before that, the next start copies again from the beginning.
4. If any step fails (no keystore, database error, a difference), **the app keeps using the
   unencrypted Preferences store for that session**, logs the error and tries again on the next start.

Email, names and avatar are stored as one encrypted value per user, bound to the user id. Id, sync
status, sync error, timestamps and version are not encrypted, because paging and sync query them.
Once the app uses RelationalStore, a value that cannot be encrypted is not stored and the operation
returns a failure.

**Verified on a device** (2026-12-24, HUAWEI Mate 60 Pro, OpenHarmony 6.1 / API 24, signed debug
build installed over an earlier version with 12 users): all 12 users were migrated and the plain copy
was removed; the emails were not readable in the database files pulled from the phone; a restart did
not migrate again; after a cold start without network the list showed the decrypted names and emails;
users created online and offline survived forced stops, and the offline one was synced later.

**Not verified on a device:** a release build, an interruption in the middle of the migration, API 22
itself (the minimum version), and editing or deleting users. CI covers interruption, edit and delete
with stand-ins for the kits (`scripts/harmony-kits-fake.js`): the app's SQL runs on SQLite and the
keystore stand-in follows the documented HUKS contract.

### Personal data in the log

hilog is written in every build type, so the app logs user ids but no email, name, avatar or search
text. `HttpInterceptor` logs method, URL without parameter values, status and headers; API key,
authorization and cookies are always masked. Bodies are logged only after an explicit
`HttpInterceptor.configure({ logRequestBody: true, logResponseBody: true })`; do not ship that.
`jest-tests/LogPrivacy.test.ts` uses the app and fails when any of this appears in the log.

---

## Testing

### What CI runs

The Jenkins "Jest Coverage" stage runs `tools/run-jest.sh` (copies `.ets` → `.ts`, runs jest with
HarmonyOS kits shimmed). Measured 2026-12-26:

| | |
|---|---|
| Tests | 646 passed |
| Line coverage | 85.1% of the files in `jest.config.js` `collectCoverageFrom` (domain, LruCache, API DTO/config, user stores, migration, encryption, AppContainer, user repository, user API, SyncManager, UserListViewModel) |
| Suites in CI | domain models/validators, LruCache, DTO/config, DI decorators/types, BackgroundScheduler, SyncExecutor, SyncWorker, UserListViewModel, mocks, type-safe routes, repository optimistic writes, secure storage, user store wiring and migration, no personal data in the log, offline changes |

Other suites under `entry/src/ohosTest` (RdbStoreManager, Container, some ViewModels,
integration) need a device/emulator (`hvigorw` + Hypium) and are **not** run by CI; several of
them target APIs that have since changed.

### Running Tests

```bash
npm install && bash tools/run-jest.sh   # same as CI
```

---

## Getting Started

### Prerequisites

- **DevEco Studio**: 6.0.2.642 or later
- **HarmonyOS SDK**: API 22 (6.0.2) - Target
- **Minimum SDK**: API 22 (6.0.2) - Compatible
- **Device**: HarmonyOS NEXT compatible device or emulator

### Quick Start

```bash
# 1. Clone repository
git clone https://github.com/jrjohn/arcana-harmonyos.git
cd arcana-harmonyos

# 2. Build project
/Applications/DevEco-Studio.app/Contents/tools/node/bin/node \
  /Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw.js \
  clean --mode module -p product=default assembleHap \
  --analyze=normal --parallel --incremental --daemon

# 3. Run tests and generate report
./scripts/build-and-test.sh

# 4. View test report
open docs/test-reports/index.html
```

### Build Output

```
entry/build/default/outputs/default/entry-default-signed.hap
```

---

## Documentation

### API Reference

Uses [reqres.in](https://reqres.in) as test backend:

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/users?page={n}` | GET | Paginated user list |
| `/users/{id}` | GET | Single user details |
| `/users` | POST | Create new user |
| `/users/{id}` | PUT | Update user |
| `/users/{id}` | DELETE | Delete user |

### Screens

| Screen | Features |
|--------|----------|
| **User List** | Search, pagination, pull-to-refresh, offline indicator |
| **User Detail** | Full info, edit/delete actions, loading states |
| **Create/Edit** | Real-time validation, unsaved changes warning |

---

## Comparison with Arcana Android

| Feature | Arcana Android | Arcana HarmonyOS |
|---------|----------------|------------------|
| Architecture | Clean Architecture | Clean Architecture |
| UI Framework | Jetpack Compose | ArkUI |
| Language | Kotlin | ArkTS |
| ViewModel | Input/Output | Input/Output/Effect |
| DI Framework | Hilt | InversifyJS-style IoC |
| Database | Room | RelationalStore, Preferences until migrated |
| Network | Ktorfit | @kit.NetworkKit |
| Background | WorkManager | WorkScheduler |
| Caching | StateFlow + LRU | LruCache |
| Security | EncryptedPrefs | HUKS (AES-256-GCM) |
| Testing | JUnit + Mockito | Hypium (device) + jest (CI) |

---

## Recommendations

### Production Checklist

- [ ] Add certificate pinning for HTTPS
- [ ] Move API key to HUKS secure storage
- [ ] Add crash reporting integration
- [ ] Implement error boundary components
- [ ] Add performance monitoring
- [ ] Expand localization (RTL support)

### Architecture Strengths

1. **Complete Separation** - Zero cross-layer dependencies
2. **Offline-First** - Works offline; unsent changes are kept until the server has them
3. **Type Safety** - Strict mode + Result types + sealed unions
4. **Testable** - 646 jest tests run in CI
5. **Infrastructure** - Logging without personal data, HUKS encryption

---

## License

```
Apache License 2.0

Copyright 2024 Arcana HarmonyOS

Licensed under the Apache License, Version 2.0
```

---

## Credits

Based on [Arcana Android](https://github.com/jrjohn/arcana-android) architecture.

<div align="center">

**Built with Clean Architecture principles for HarmonyOS NEXT**

![Grade](.github/badges/overall-grade-a-brightgreen-be266513.svg)
![Production](.github/badges/status-production-ready-blue-40104d02.svg)

</div>
