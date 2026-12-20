# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "digest"
require "pray"
require "polyrun/property"

PROPERTY_RAISED = Object.new.freeze

def pray_value(check, label)
  yield
rescue
  check.assert(label, false)
  PROPERTY_RAISED
end

def pray_ok?(value)
  !value.equal?(PROPERTY_RAISED)
end

def pray_rejected_path?(path)
  Pray::PathSafety.validate_project_relative_path!(path)
  false
rescue Pray::Error
  true
rescue
  false
end
