# frozen_string_literal: true

require "active_support"
require "active_support/encrypted_configuration"
require "config"

Config.load_and_set_settings("spec/fixtures/settings.yml")

ENV["master_key"] = "5187043871509283e5e288dff641e355"

class Rails
  class << self
    attr_accessor :config_reads

    def application
      Hashie::Mash.new(credentials: Credentials.new)
    end

    def credentials_config
      @credentials_config ||= ActiveSupport::EncryptedConfiguration.new(
        config_path: "spec/fixtures/credentials.yml.enc",
        key_path: "spec/fixtures/credentials.key",
        env_key: "master_key",
        raise_if_missing_key: true
      )
    end

    def config_provider
      @config_provider || -> { credentials_config.config }
    end

    attr_writer :config_provider

    def reset!
      self.config_reads = 0
      @config_provider = nil
    end
  end

  class Credentials
    def config
      Rails.config_reads += 1
      Rails.config_provider.call
    end
  end
end

RSpec.describe Sicrez do
  before do
    Rails.reset!
    Sicrez.reset!
  end

  it "has a version number" do
    expect(Sicrez::VERSION).not_to be nil
  end

  it "returns Rails credentials" do
    expect(Sicrez.secret_text).to eq "Sicrez is awesome"
    expect(Sicrez.nested.very_nested.secret_text).to eq "Sicrez is awesome"
  end

  it "returns Settings" do
    expect(Sicrez.settings_secret_text).to eq "Sicrez is awesome"
    expect(Sicrez.settings.very_nested.secret_text).to eq "Sicrez is awesome"
  end

  it "returns Settings" do
    ENV["env_secret_text"] = "Sicrez is awesome"
    expect(Sicrez.env_secret_text).to eq "Sicrez is awesome"
  end

  it "decrypts credentials only once" do
    5.times { Sicrez.secret_text }
    expect(Rails.config_reads).to eq 1
  end

  describe "credentials cache" do
    it "is frozen, including nested containers" do
      expect(Sicrez.rails_credentials).to be_frozen
      expect(Sicrez.rails_credentials.nested).to be_frozen
      expect(Sicrez.rails_credentials.nested.very_nested).to be_frozen
    end

    it "freezes arrays and hashes nested in arrays" do
      Rails.config_provider = -> { { "list" => [{ "a" => 1 }], "plain" => [1, 2] } }

      expect(Sicrez.rails_credentials.list).to be_frozen
      expect(Sicrez.rails_credentials.list.first).to be_frozen
      expect(Sicrez.rails_credentials.plain).to be_frozen
    end

    it "does not freeze containers owned by Rails" do
      source = Hashie::Mash.new("list" => [{ "a" => 1 }])
      source_list = source.list
      source_item = source_list.first
      Rails.config_provider = -> { source }

      Sicrez.rails_credentials
      expect(source).not_to be_frozen
      expect(source_list).not_to be_frozen
      expect(source_item).not_to be_frozen
    end

    it "leaves shared leaf values unfrozen" do
      expect(Sicrez.rails_credentials.secret_text).not_to be_frozen
    end

    it "refuses mutation through the cache" do
      expect { Sicrez.rails_credentials[:injected] = "boom" }.to raise_error(FrozenError)
      expect { Sicrez.rails_credentials.nested[:injected] = "boom" }.to raise_error(FrozenError)
      expect { Sicrez.rails_credentials.injected = "boom" }.to raise_error(FrozenError)
      expect { Sicrez.rails_credentials.injected! }.to raise_error(FrozenError)
      expect(Sicrez.rails_credentials.key?("injected")).to be false
    end

    it "refuses writes through Sicrez" do
      expect { Sicrez.injected = "boom" }.to raise_error(NoMethodError)
      expect { Sicrez.injected! }.to raise_error(NoMethodError)
      expect { Sicrez.secret_text! }.to raise_error(NoMethodError)
      expect(Sicrez.rails_credentials.key?("injected")).to be false
    end

    it "exposes the frozen cache through configs" do
      expect(Sicrez.configs[:rails_credentials]).to be_frozen
      expect { Sicrez.configs[:rails_credentials][:injected] = "boom" }.to raise_error(FrozenError)
    end

    it "returns the same object to concurrent readers and decrypts once" do
      Rails.config_provider = lambda do
        sleep 0.05
        Rails.credentials_config.config
      end

      results = Array.new(8) { Thread.new { Sicrez.rails_credentials } }.map(&:value)

      expect(Rails.config_reads).to eq 1
      expect(results.map(&:object_id).uniq.size).to eq 1
    end

    it "retries after a failed read instead of caching the failure" do
      attempts = 0
      Rails.config_provider = lambda do
        attempts += 1
        raise "missing master key" if attempts == 1

        Rails.credentials_config.config
      end

      expect { Sicrez.rails_credentials }.to raise_error(RuntimeError, "missing master key")
      expect(Sicrez.rails_credentials.secret_text).to eq "Sicrez is awesome"
      expect(Rails.config_reads).to eq 2
    end

    it "is cleared by reset!" do
      before = Sicrez.rails_credentials
      Sicrez.reset!
      expect(Sicrez.rails_credentials).not_to equal(before)
      expect(Rails.config_reads).to eq 2
    end
  end

  describe "lookup" do
    it "reads ENV before credentials and settings" do
      ENV["secret_text"] = "from env"
      expect(Sicrez.secret_text).to eq "from env"
    ensure
      ENV.delete("secret_text")
    end

    it "finds ENV keys written in which either case" do
      ENV["lower_case_secret"] = "from env"
      ENV["UPPER_CASE_SECRET"] = "from env"

      expect(Sicrez.lower_case_secret).to eq "from env"
      expect(Sicrez.upper_case_secret).to eq "from env"
      expect(Sicrez[:upper_case_secret]).to eq "from env"
    ensure
      ENV.delete("lower_case_secret")
      ENV.delete("UPPER_CASE_SECRET")
    end

    it "reads credentials before settings" do
      Rails.config_provider = -> { { "settings_flag" => false } }

      expect(Sicrez.settings_flag).to be false
    end

    it "preserves literal false and nil values instead of falling through" do
      Rails.config_provider = -> { { "settings_flag" => false, "settings" => nil } }

      expect(Sicrez.fetch(:settings_flag, "fallback")).to be false
      expect(Sicrez[:settings_flag]).to be false
      expect(Sicrez.fetch(:settings, "fallback")).to be_nil
    end

    it "reads Settings when Rails is not loaded" do
      hide_const("Rails")

      expect(Sicrez.settings_secret_text).to eq "Sicrez is awesome"
      expect(Sicrez.settings.very_nested.secret_text).to eq "Sicrez is awesome"
    end

    it "reads Settings when Rails is loaded but not booted" do
      allow(Rails).to receive(:application).and_return(nil)

      expect(Sicrez.settings_secret_text).to eq "Sicrez is awesome"
    end

    it "returns nil from [] and the fallback from fetch for missing keys" do
      expect(Sicrez[:nope]).to be_nil
      expect(Sicrez[123]).to be_nil
      expect(Sicrez.fetch(:nope)).to be_nil
      expect(Sicrez.fetch(:nope, "fallback")).to eq "fallback"
      expect(Sicrez.fetch("nope", "fallback")).to eq "fallback"
      expect(Sicrez.fetch(:secret_text, "fallback")).to eq "Sicrez is awesome"
    end

    it "reports missing keys for unusable key objects" do
      expect(Sicrez[nil]).to be_nil
      expect(Sicrez.fetch(Object.new, "fallback")).to eq "fallback"
      expect(Sicrez[String.new("frozen")]).to be_nil
      expect(Sicrez["bad\u0000key"]).to be_nil
    end

    it "preserves empty string ENV values" do
      ENV["empty_secret"] = ""
      expect(Sicrez.empty_secret).to eq ""
    ensure
      ENV.delete("empty_secret")
    end

    it "reads Settings keys that collide with OpenStruct methods" do
      expect(Sicrez[:class]).to eq "a settings class"
      expect(Sicrez[:each]).to eq "a settings each"
      expect(Sicrez[:freeze]).to eq "a settings freeze"
      expect(Sicrez.class).to eq Module
      expect(Sicrez[:class]).not_to eq Module
      expect(Settings).not_to be_frozen
    end

    it "refuses bracket writes" do
      expect { Sicrez[:injected] = "boom" }.to raise_error(NoMethodError)
      expect(Sicrez.rails_credentials.key?("injected")).to be false
    end

    it "raises NoMethodError for missing keys instead of returning nil" do
      expect { Sicrez.nope }.to raise_error(NoMethodError, /nope/)
      expect { Sicrez.secret_text(1) }.to raise_error(NoMethodError)
      expect { Sicrez.secret_text(name: 1) }.to raise_error(NoMethodError)
      expect { Sicrez.secret_text { :block } }.to raise_error(NoMethodError)
    end

    it "reaches colliding Module method names through [] and fetch" do
      Rails.config_provider = -> { { "name" => "the app", "format" => "the format" } }

      expect(Sicrez.name).to eq "Sicrez"
      expect(Sicrez[:name]).to eq "the app"
      expect(Sicrez.fetch("name")).to eq "the app"
      expect(Sicrez.format).to eq "the format"
      expect { Sicrez.format("x") }.to raise_error(NoMethodError)
      expect(Sicrez[:format]).to eq "the format"
    end

    it "never freezes or mutates the module through fetch" do
      expect(Sicrez.fetch(:freeze)).to eq "a settings freeze"
      expect(Sicrez.frozen?).to be false

      Rails.config_provider = -> { { "freeze" => "the freeze value" } }
      Sicrez.reset!
      expect(Sicrez.fetch(:freeze)).to eq "the freeze value"
      expect(Sicrez.frozen?).to be false
    end

    it "propagates failures from the sources in fetch" do
      Rails.config_provider = -> { raise "missing master key" }

      expect { Sicrez.fetch(:secret_text, "fallback") }.to raise_error(RuntimeError, "missing master key")
      expect { Sicrez[:secret_text] }.to raise_error(RuntimeError, "missing master key")
    end

    it "works without the Config gem" do
      hide_const("Settings")

      expect { Sicrez.settings_secret_text }.to raise_error(NoMethodError)
      expect(Sicrez.fetch(:settings_secret_text, "fallback")).to eq "fallback"
    end
  end

  describe ".respond_to?" do
    it "reports keys from every source" do
      ENV["env_secret_text"] = "Sicrez is awesome"

      expect(Sicrez).to respond_to(:secret_text)
      expect(Sicrez.respond_to?(:secret_text, true)).to be true
      expect(Sicrez).to respond_to(:settings_secret_text)
      expect(Sicrez).to respond_to(:env_secret_text)
      expect(Sicrez).not_to respond_to(:nope)
    ensure
      ENV.delete("env_secret_text")
    end

    it "keeps Ruby's own respond_to? contract for non-name arguments" do
      expect(Sicrez.respond_to?(:[])).to be true
      expect(Sicrez.respond_to?(:fetch)).to be true
      expect { Sicrez.respond_to?(123) }.to raise_error(TypeError)
    end

    it "does not report writers and does not create keys" do
      expect(Sicrez).not_to respond_to(:injected=)
      expect(Sicrez).not_to respond_to(:injected!)
      expect(Sicrez.rails_credentials.key?("injected")).to be false
    end

    it "does not raise when credentials cannot be read" do
      Rails.config_provider = -> { raise "missing master key" }

      expect(Sicrez).not_to respond_to(:nope)
      expect(Sicrez).to respond_to(:settings_secret_text)
    end
  end

  describe ".configs" do
    it "returns a frozen snapshot of every source" do
      configs = Sicrez.configs

      expect(configs).to be_frozen
      expect(configs[:env]).to be_frozen
      expect(configs[:settings]).to be_frozen
      expect(configs[:settings][:settings]).to be_frozen
      expect(configs[:rails_credentials]).to be_frozen
    end

    it "copies ENV so mutating the snapshot does not change the environment" do
      ENV["snapshot_secret"] = "original"
      configs = Sicrez.configs

      expect(configs[:env]["snapshot_secret"]).to eq "original"
      expect { configs[:env]["snapshot_secret"] = "changed" }.to raise_error(FrozenError)
      expect(ENV.fetch("snapshot_secret", nil)).to eq "original"
    ensure
      ENV.delete("snapshot_secret")
    end

    it "copies Settings so mutating the snapshot does not change Settings" do
      configs = Sicrez.configs

      expect(configs[:settings][:settings_secret_text]).to eq "Sicrez is awesome"
      expect { configs[:settings][:settings_secret_text] = "changed" }.to raise_error(FrozenError)
      expect(Settings.settings_secret_text).to eq "Sicrez is awesome"
    end

    it "freezes copied Settings containers without freezing Settings' own" do
      configs = Sicrez.configs

      expect(configs[:settings][:list_setting]).to eq %w[one two]
      expect(configs[:settings][:list_setting]).to be_frozen
      expect(Settings.to_h[:list_setting]).not_to be_frozen
      expect(Settings[:list_setting]).not_to be_frozen
    end

    it "reports missing sources as nil" do
      hide_const("Rails")
      expect(Sicrez.configs[:rails_credentials]).to be_nil
      expect(Sicrez.configs[:settings]).to be_frozen

      hide_const("Settings")
      expect(Sicrez.configs[:settings]).to be_nil
    end
  end
end
