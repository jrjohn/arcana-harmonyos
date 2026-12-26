/** @type {import('jest').Config} */
module.exports = {
  testEnvironment: 'node',

  // Standard extensions (.ets files are pre-copied to .ts before test run)
  moduleFileExtensions: ['ts', 'tsx', 'js', 'jsx', 'json'],

  // @swc/jest handles .ts files (which are .ets copies made before test run).
  // Transpile-only (matches the prior ts-jest diagnostics:false setup — no
  // type-checking happened during tests either way) and untied to the
  // `typescript` package version, so it isn't blocked by ts-jest's lack of
  // TypeScript 7 compiler-API support.
  transform: {
    '\\.ts$': ['@swc/jest', {
      jsc: {
        parser: { syntax: 'typescript', decorators: true },
        transform: { legacyDecorator: true, decoratorMetadata: true },
        target: 'es2020',
      },
      module: { type: 'commonjs' },
    }],
  },

  // Map HarmonyOS-specific modules to shims/mocks
  moduleNameMapper: {
    '^@ohos/hypium$': '<rootDir>/scripts/hypium-jest-shim.js',
    // @kit.AbilityKit, @kit.ArkData, etc.
    '^@kit\\.\\w+$': '<rootDir>/scripts/kit-mock.js',
  },

  // Test files: our single aggregator
  testMatch: ['<rootDir>/jest-tests/**/*.test.ts'],

  // Coverage: V8 (no Babel instrumentation needed)
  // Scope to domain + pure-TS layers (no @kit dependencies → always compiles cleanly)
  coverageProvider: 'v8',
  collectCoverage: true,
  collectCoverageFrom: [
    // Domain layer — pure TypeScript, 100% @kit-free
    'entry/src/main/ets/domain/**/*.ts',
    '!entry/src/main/ets/domain/repository/impl/UserRepositoryImpl.ts',  // has @kit.AbilityKit
    // Data cache — LruCache only (ObservableCache is untested, excluded)
    'entry/src/main/ets/data/cache/LruCache.ts',
    'entry/src/main/ets/data/api/ApiConfig.ts',
    'entry/src/main/ets/data/api/dto/UserDto.ts',
    'entry/src/main/ets/data/api/UserApiDeclarative.ts',
    // User store, migration and encryption, run on the kit fakes in scripts/harmony-kits-fake.js
    'entry/src/main/ets/data/local/**/*.ts',
    'entry/src/main/ets/core/security/**/*.ts',
    'entry/src/main/ets/core/di/AppContainer.ts',
    // Offline changes, run by jest-tests/OfflineChanges.test.ts through AppContainer
    'entry/src/main/ets/data/repository/UserRepositoryImpl.ts',
    'entry/src/main/ets/data/api/UserApiService.ts',
    'entry/src/main/ets/core/sync/SyncManager.ts',
    'entry/src/main/ets/presentation/viewmodel/UserListViewModel.ts',
  ],
  coverageReporters: ['lcov', 'text-summary'],
  coverageDirectory: 'coverage/jest',
};
