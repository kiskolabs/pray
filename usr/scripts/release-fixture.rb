# frozen_string_literal: true

module ReleaseFixture
  def self.add_terms(spec_path)
    File.write(File.join(File.dirname(spec_path), "LICENSE"), "Fixture terms\n")
    spec = File.read(spec_path).sub("spec.files = [", <<~TERMS.strip)
      spec.license = "MIT"
      spec.authors = ["Fixture team"]
      spec.files = ["LICENSE",
    TERMS
    File.write(spec_path, spec)
    spec
  end
end
