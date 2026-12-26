# frozen_string_literal: true

require_relative "clients"

# Exercise the actual release payload and the existing discovery index without
# touching the checkout's distribution or any remote destination.
name = "kiskolabs/prayer-publisher"
skill = "skills/prayer-publisher/SKILL.md"
source = "prayers/prayer-publisher"
expected = File.binread("#{source}/#{skill}")

def checked(tool, root, *args)
  home = File.join(root, "home")
  FileUtils.mkdir_p(home)
  code, out, error = invoke(tool, root, *args, home: home)
  raise "#{tool} #{args.first}: #{code} #{error}" unless code.zero?

  out
end

TOOLS.each_key do |writer|
  Dir.mktmpdir do |root|
    FileUtils.cp_r(source, "#{root}/package")
    File.write("#{root}/Prayfile", "prayfile \"1\"\npray #{name.dump}, path: \"package\"\n")
    catalog = "#{root}/distribution"
    FileUtils.mkdir_p("#{catalog}/v1")
    FileUtils.cp("prayers/v1/index.json", "#{catalog}/v1")
    checked(writer, root, "publish", "--strict", "--root", catalog)
    TOOLS.each_key do |reader|
      project = Dir.mktmpdir("consumer", root)
      File.write("#{project}/Prayfile", <<~MANIFEST)
        prayfile "1"
        source "dist", #{catalog.dump}
        tree ".agents/skills" do
          pray #{name.dump}, source: "dist"
        end
      MANIFEST
      raise "missing package" unless checked(reader, project, "search", "prayer-publisher", "--root", catalog).include?(name)

      checked(reader, project, "install", "--strict")
      raise "unexpected installed bytes" unless File.binread("#{project}/.agents/#{skill}") == expected
      raise "missing license" unless checked(reader, project, "license").include?("MIT")

      checked(reader, project, "verify", "--strict")
      puts "#{writer} -> #{reader} #{name} verified"
    end
  end
end
