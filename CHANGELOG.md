## [Unreleased]

## [0.3.0] - 2026-12-26

### Breaking

- Rails credentials values are now `Sicrez::Node`, not `Hashie::Mash`/Hash: `is_a?(Hash)` is false and `merge`, `deep_merge`, `except`, `slice`, `stringify_keys` and `with_indifferent_access` are gone. Use `to_h`/`to_hash`/`as_json`.
- `Sicrez::Node#==`/`eql?` compare against another `Sicrez::Node` only: `node == {"a" => 1}` is always false, in both directions. Compare plain data with `node.to_h == {"a" => 1}`.
- `YAML.dump(node)` dumps the Node object instead of a Hash; there is no YAML round-trip support.
- Bare `JSON.generate(node)` outside Rails does not serialize the credentials tree; use `node.as_json`/`node.to_h`. Under Rails `node.to_json` works via `Object#to_json` calling `as_json(options)`.
- Writes through the credentials cache raise `NoMethodError` instead of `FrozenError` (`node.key =`, `node.key!`, `node[:k] =`: `Sicrez::Node` defines no writers). `Sicrez.configs[:env]` and `configs[:settings]` remain plain frozen Hashes and still raise `FrozenError`.
- `hashie` runtime dependency removed.

### Added

- Public `Sicrez::Node`, a frozen read-only wrapper for credentials with `[]`, `fetch`, `key?`/`has_key?`/`include?`/`member?`, `dig`, `each` + `Enumerable`, `to_h`/`to_hash`, `as_json(options = nil)`, `==`/`eql?`/`hash` and `inspect`.
- `node.name`, `node.keys`, `node.values`, `node.size` and `node.empty?` now read credential keys; `Hashie::Mash` shadowed them with inherited methods, so `Sicrez.redis.name` could not see a `name` credential before.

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
