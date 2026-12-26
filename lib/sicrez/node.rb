# frozen_string_literal: true

module Sicrez
  # Read-only, eagerly-built view of the Rails credentials hash. Every nested
  # Hash becomes its own Node and every container is frozen; leaf values are
  # shared, never copied, duped or frozen. Built once by Sicrez::Store and
  # exposed publicly so credentials stay Marshal-round-trippable.
  class Node
    include Enumerable

    # Distinguishes `fetch(key)` from `fetch(key, nil)` and a present value
    # from a missing key.
    NOT_FOUND = Object.new.freeze
    private_constant :NOT_FOUND

    def initialize(source)
      raise ArgumentError, "Node.new expects a Hash, got #{source.class}" unless source.is_a?(Hash)

      @hash = source.each_with_object({}) do |(key, value), copy|
        copy[normalize_key(key)] = wrap_value(value)
      end.freeze
      freeze
    end

    def [](key)
      @hash[normalize_key(key)]
    end

    def fetch(key, fallback = NOT_FOUND, &block)
      name = normalize_key(key)
      # Like Hash#fetch, a block supersedes an explicit fallback.
      return @hash.fetch(name, &block) if block
      return @hash.fetch(name) if fallback.equal?(NOT_FOUND)

      @hash.fetch(name, fallback)
    end

    # Defined after `include Enumerable` so the key check wins over
    # Enumerable#include?/member? pair membership.
    def key?(key)
      @hash.key?(normalize_key(key))
    end
    alias has_key? key?
    alias include? key?
    alias member? key?

    def dig(key, *rest)
      value = self[key]
      return value if rest.empty?
      return nil if value.nil?
      raise TypeError, "#{value.class} does not have #dig method" unless value.respond_to?(:dig)

      value.dig(*rest)
    end

    def each(&block)
      return enum_for(:each) unless block

      @hash.each(&block)
    end

    def to_h
      @hash.transform_values { |value| to_plain_value(value) }
    end
    alias to_hash to_h

    def as_json(_options = nil)
      to_h
    end

    def ==(other)
      other.is_a?(Node) && to_h == other.to_h
    end
    alias eql? ==

    def hash
      to_h.hash
    end

    def inspect
      to_h.inspect
    end

    private

    def method_missing(name, *args, **kwargs, &block)
      return super unless args.empty? && kwargs.empty? && block.nil?
      return super if write_like?(name)

      value = @hash.fetch(normalize_key(name), NOT_FOUND)
      value.equal?(NOT_FOUND) ? super : value
    end

    def respond_to_missing?(name, include_private = false)
      return false if write_like?(name)

      @hash.key?(normalize_key(name)) || super
    end

    def write_like?(name)
      name.end_with?("=", "!")
    end

    def normalize_key(key)
      key.is_a?(Symbol) ? key.name : key
    end

    def wrap_value(value)
      case value
      when Hash then Node.new(value)
      when Array then value.map { |child| wrap_value(child) }.freeze
      else value
      end
    end

    def to_plain_value(value)
      case value
      when Node then value.to_h
      when Array then value.map { |child| to_plain_value(child) }
      else value
      end
    end
  end
end
