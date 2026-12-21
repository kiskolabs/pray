# frozen_string_literal: true

module ReleaseMetricsPraySpec
  def run_build_only
    output, error, status = Open3.capture3("bundle", "exec", "rake", "build")
    gem_path = "pkg/pray-cli-#{Pray::VERSION}.gem"
    gems = File.exist?(gem_path) ? [gem_path] : []
    {output: output, error: error, status: status, gems: gems}
  end
end
