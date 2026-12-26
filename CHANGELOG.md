## [Unreleased]

## [0.2.0] - 2026-12-26

### Breaking

- Requires Ruby >= 4.0 and hashie ~> 6.1.
- `Sicrez.some_key` raises `NoMethodError` when no source has the key (previously returned nil via OpenStruct).
- `Sicrez.fetch` propagates errors raised by the sources (missing master key, undecryptable credentials file) instead of rescuing `StandardError` and returning the fallback.
- Rails credentials returned by Sicrez are frozen; mutating them raises `FrozenError`.
- Writer and bang names (`Sicrez.key =`, `Sicrez.key!`) raise `NoMethodError` instead of writing into the credentials cache.
- `Sicrez.configs` returns frozen snapshots: `env` is a copy of ENV (not the live ENV object), `settings` is a copy, sources that are not loaded are `nil`. Leaf strings inside the snapshots stay shared and unfrozen.

### Added

- `Sicrez.[]` reads a key without raising; `Sicrez.fetch(key, fallback)` returns the fallback only when the key is absent.
- `Sicrez.reset!` drops the memoized credentials so the next read re-reads them.
- `respond_to_missing?`, so `Sicrez.respond_to?(:some_key)` works for keys from every source.

### Fixed

- Literal `false`/`nil` values no longer fall through to the next source.
- Credentials cache is built under a mutex (concurrent first reads decrypt once and share one object) and is no longer reachable as a mutable `@@rails_credentials`.
- Settings are read from the Config table instead of `public_send`, so settings named `class`, `freeze`, `each` or `[]` return their value instead of calling a method.
- No `send` on user-supplied names (`Sicrez.fetch("freeze")` no longer freezes the module).
- Settings are still resolved when Rails is undefined or not booted (`nil.send` no longer blocks the fallback).
- Fewer allocations per lookup (no per-call stringification of the method name).
- Unusable keys (nil, objects, strings with a NUL byte) are reported as missing instead of raising from ENV.

## [0.1.0] - 2023-10-24

- Initial release
