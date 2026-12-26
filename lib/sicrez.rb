# frozen_string_literal: true

require_relative "sicrez/version"

require "hashie"

# Single entry point for Rails credentials, Config settings and ENV variables.
module Sicrez
  # Helpers to publish read-only views of configuration data: every container
  # is copied or frozen, leaf values are shared (they belong to Rails, ENV or
  # the Config gem and must not be frozen in place).
  module Immutable
    module_function

    def deep_dup(value)
      case value
      when Hash then value.each_with_object({}) { |(key, child), copy| copy[key] = deep_dup(child) }
      when Array then value.map { |child| deep_dup(child) }
      else value
      end
    end

    def deep_freeze(value)
      case value
      when Hash
        value.each_value { |child| deep_freeze(child) }
        value.freeze
      when Array
        value.each { |child| deep_freeze(child) }
        value.freeze
      else
        value
      end
    end
  end
  private_constant :Immutable

  # Owns the memoized Rails credentials. Kept out of Sicrez itself so that
  # freezing the Sicrez module cannot break cache assignment, and guarded by a
  # mutex so concurrent first reads decrypt once and share one object.
  module Store
    class << self
      def credentials(app)
        @credentials || @mutex.synchronize { @credentials ||= build(app) }
      end

      def reset!
        @mutex.synchronize { @credentials = nil }
      end

      private

      def build(app)
        Immutable.deep_freeze(Hashie::Mash.new(Immutable.deep_dup(app.credentials.config)))
      end
    end

    @mutex = Mutex.new
    @credentials = nil
  end
  private_constant :Store

  # Sentinel so that a present `false`/`nil` value is not confused with a
  # missing key.
  NOT_FOUND = Object.new.freeze
  private_constant :NOT_FOUND

  class << self
    # Reads a value by name from ENV, Rails credentials or Settings.
    # Returns nil when no source has the key.
    def [](key)
      value = lookup(key)
      value.equal?(NOT_FOUND) ? nil : value
    end

    # Reads a value by name. Returns `fallback` only when no source has the
    # key; errors from the sources (e.g. an undecryptable credentials file)
    # propagate instead of silently becoming the fallback.
    def fetch(name, fallback = nil)
      value = lookup(name)
      value.equal?(NOT_FOUND) ? fallback : value
    end

    # Frozen snapshot of every source: ENV and Settings are copied (mutating
    # the result changes nothing), credentials are the frozen cache. A source
    # that is not loaded is reported as nil.
    def configs
      {
        env: Immutable.deep_freeze(ENV.to_h),
        rails_credentials: rails_credentials,
        settings: settings_snapshot
      }.freeze
    end

    # Memoized and frozen: credentials are decrypted once and can never be
    # mutated through Sicrez. Returns nil when Rails is not available.
    def rails_credentials
      return nil unless defined?(Rails) && Rails.respond_to?(:application)

      app = Rails.application
      app && Store.credentials(app)
    end

    # Drops the memoized credentials so the next read re-reads them.
    def reset!
      Store.reset!
      self
    end

    private

    def method_missing(name, *args, **kwargs, &block)
      return super unless args.empty? && kwargs.empty? && block.nil?
      return super if write_like?(name)

      value = lookup(name)
      value.equal?(NOT_FOUND) ? super : value
    end

    def respond_to_missing?(name, include_private = false)
      return false if write_like?(name)

      lookup_available?(name) || super
    rescue StandardError
      false
    end

    def write_like?(name)
      name.end_with?("=", "!")
    end

    def lookup(key)
      name = name_of(key)

      value = env_lookup(name)
      return value unless value.equal?(NOT_FOUND)

      value = credentials_lookup(name)
      return value unless value.equal?(NOT_FOUND)

      settings_lookup(name)
    end

    def lookup_available?(key)
      name = name_of(key)
      env_found?(name) || credentials_found?(name) || settings_found?(name)
    end

    def name_of(key)
      key.is_a?(Symbol) ? key.name : key.to_s
    end

    def env_found?(name)
      !env_lookup(name).equal?(NOT_FOUND)
    rescue StandardError
      false
    end

    def credentials_found?(name)
      !credentials_lookup(name).equal?(NOT_FOUND)
    rescue StandardError
      false
    end

    def settings_found?(name)
      !settings_lookup(name).equal?(NOT_FOUND)
    rescue StandardError
      false
    end

    def env_lookup(name)
      value = ENV.fetch(name, NOT_FOUND)
      return value unless value.equal?(NOT_FOUND)

      upcased = name.upcase
      return NOT_FOUND if upcased == name

      ENV.fetch(upcased, NOT_FOUND)
    rescue ArgumentError
      # Invalid ENV key (e.g. contains a NUL byte): no source can have it.
      NOT_FOUND
    end

    def credentials_lookup(name)
      credentials = rails_credentials
      return NOT_FOUND unless credentials&.key?(name)

      credentials[name]
    end

    # Reads the OpenStruct table directly: Config::Options#[] dispatches through
    # public_send, so a settings key named class/freeze/each/[] would call a real
    # method instead of returning the stored value.
    def settings_lookup(name)
      return NOT_FOUND unless defined?(Settings) && Settings.respond_to?(:marshal_dump)

      Settings.marshal_dump.fetch(name.to_sym, NOT_FOUND)
    end

    def settings_snapshot
      return nil unless defined?(Settings) && Settings.respond_to?(:to_h)

      Immutable.deep_freeze(Immutable.deep_dup(Settings.to_h))
    end
  end
end
