.PHONY: release release-build lint test properties mutate bench clean

release:
	bundle exec rake release

release-build:
	bundle exec rake build

lint:
	bundle exec rubocop
	bundle exec rbs -I sig validate

test: lint
	bundle exec polyrun parallel-rspec --workers 5 --merge-failures
	$(MAKE) properties

properties:
	bundle exec polyrun --suite properties validate
	bundle exec polyrun --suite invariants validate
	bundle exec polyrun --suite properties property run --seed 1 --shrink
	bundle exec polyrun --suite invariants property run --seed 1

mutate:
	@mkdir -p tmp
	@bundle exec polyrun --suite properties mutate --output tmp/properties-mutation.json > tmp/properties-mutation.stdout; \
	status=$$?; \
	if [ $$status -ne 0 ]; then cat tmp/properties-mutation.stdout; exit $$status; fi; \
	ruby -rjson -e 'report = JSON.parse(File.read(ARGV.fetch(0))); abort "properties mutate: incomplete report" unless report["ok"]; puts "properties mutate: #{report.fetch("killed")} killed, #{report.fetch("survived")} survived"' tmp/properties-mutation.json


bench:
	ruby benchmarks/compat_bench.rb
	ruby benchmarks/reconciliation_search_bench.rb

clean:
	rm -rf coverage .pray/cache tmp pkg
	rm -f spec/examples.txt *.gem .rspec_status
