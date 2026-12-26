# 🤫 Sicrez

Sicrez is the single entry point of access for your Rails Credentials, Settings (from the Config gem) and ENV variables.
It's just a small wrapper class so that you can store app secrets and settings wherever you prefer without the headache to figure out where they come from.

## Usage

```ruby
  # Rails.application.credentials.config.redis[:password] becomes
  Sicrez.redis.password

  # Rails.application.credentials.config.redis[:UPCASE_URL] becomes
  Sicrez.redis.upcase_url

  # Settings.app.name becomes
  Sicrez.app.name

  # ENV['SETUP_DB'] becomes
  Sicrez.setup_db
```

Lookup order is ENV (exact name, then upcased), then Rails credentials, then Settings.
A key that no source has raises `NoMethodError`; `Sicrez[:key]` returns `nil` and
`Sicrez.fetch(:key, fallback)` returns the fallback. Errors from the sources (for
example an undecryptable credentials file) propagate instead of being swallowed.

Names that are real methods on the module (`name`, `freeze`, `dup`, `tap`, `then`,
`configs`, `fetch`, `reset!`, `rails_credentials`, ...) stay Ruby methods; reach the
configuration value with `Sicrez[:name]` or `Sicrez.fetch(:name)`.

Rails credentials are decrypted once and frozen (every container), so mutating
them raises `FrozenError`. `Sicrez.configs` returns a frozen snapshot: copies of ENV and Settings
plus the frozen credentials cache. Direct ENV and Settings reads return live values, and leaf
strings inside snapshots are shared with the source, not frozen.

```ruby
  Sicrez[:app_name]        # nil when no source has the key
  Sicrez.fetch(:app_name, "default")
  Sicrez.reset!            # forget cached credentials (re-read on next access)
  Sicrez.configs           # { env: {...}, rails_credentials: ..., settings: {...} }
```

`Sicrez.configs` rebuilds a full copy of ENV and Settings on every call, so call it
once and reuse the result instead of calling it in a loop.

## Just why?

In my projects I have the habit to store the secrets/variables in different place:
- Rails Credentials for secrets/password/api keys that is better to keep encrypted
- Settings files for everything else: urls, name, configurations, texts, feature flags
- ENV variables for stuff that should take the precedence or that are set up by the Operating System

This happened because I feel like the Rails Credentials are a bit hard to mantain and they could be overkill if you just put everything there: you get a big blob of encrypted text that you have to decrypt to change just a small string, for each one of your environments!

But storing all this stuff in different places comes with its cons:
you have to remember where they are stored and the code gets uglier because some places are calling `Rails.application.credentials.config` (a name so long should be illegal), some others `Settings` and `ENV`/

Here it comes **Sicrez**.

## Requirements

Ruby >= 4.0. Development and CI run on Ruby 4.1.0 (see `.ruby-version`); 4.0.x is
covered by the gemspec floor but not by the test matrix.

## Installation

Install this gem from github, I'm not distributing a release yet because it's a work in progress and it may receive several updates and fixes.
Give it a chance, I'm already running it for two of my projects in production.

Add to your Gemfile:

```
  gem "sicrez", github: "a-chris/sicrez", branch: "main"
```

No settings, configurations or initializers at the moment. Just install it and start using `Sicrez` to access your credentials.

## Features I'd like to add

I plan to had some neat feature in the future, like:
- raising an error during the startup of the server if a required variable is missing
- configurable secret sources and adding new ones
- configurable priority of the sources

## Known issues

Rails credentials are only available once `Rails.application` is initialized. When Rails is not defined or `Rails.application` is still nil (for example during a Capistrano deploy task), Sicrez skips credentials and keeps resolving ENV and Settings. `Sicrez.fetch` does not hide failures: an undecryptable credentials file raises instead of returning the fallback, so make sure the master key is available wherever credentials are read.

Nested collisions are inherited from Hashie::Mash: inside a returned credentials Mash, keys named `keys`, `name`, `freeze` and other Hash/Object methods stay Ruby methods (`Sicrez.redis.name` cannot read a `name` key under `redis`; use `Sicrez.rails_credentials["redis"]["name"]`).

`Sicrez.respond_to?(:some_key)` performs a real lookup, so the first call decrypts credentials, and it returns false for keys that only exist in a credentials file that cannot be decrypted.

## Development

After checking out the repo, run `bin/setup` to install dependencies. Then, run `rake spec` to run the tests. You can also run `bin/console` for an interactive prompt that will allow you to experiment.

To install this gem onto your local machine, run `bundle exec rake install`. To release a new version, update the version number in `version.rb`, and then run `bundle exec rake release`, which will create a git tag for the version, push git commits and the created tag, and push the `.gem` file to [rubygems.org](https://rubygems.org).

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/a-chris/sicrez. This project is intended to be a safe, welcoming space for collaboration, and contributors are expected to adhere to the [code of conduct](https://github.com/a-chris/sicrez/blob/master/CODE_OF_CONDUCT.md).

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).

## Code of Conduct

Everyone interacting in the Sicrez project's codebases, issue trackers, chat rooms and mailing lists is expected to follow the [code of conduct](https://github.com/a-chris/sicrez/blob/master/CODE_OF_CONDUCT.md).
