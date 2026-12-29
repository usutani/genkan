ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "mocha/minitest"
Dir[File.join(__dir__, "test_helpers/*.rb")].each { require it }

module ActiveSupport
  class TestCase
    include RepositoryTestHelper, CommandTestHelper, HealthCheckTestHelper, UnitFileTestHelper

    parallelize(workers: :number_of_processors)

    fixtures :all
  end
end
