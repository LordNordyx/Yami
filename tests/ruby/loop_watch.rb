# A game whose main loop quietly breaks out: the watcher must name the line, with its code.
require_relative "es_stubs"
require "tmpdir"
w = Dir.mktmpdir
File.write(File.join(w, "y.cfg"), "mode=play\nrgss=1\nwidescreen=off\nsave_dir=#{w}\n")
ENV["YAMI_CFG"] = File.join(w, "y.cfg")
%w[yami_runtime.rb yami_ruby18.rb yami_win32.rb].each { |f| load File.join(File.expand_path("../../app/src/main/assets/yami/scripts", __dir__), f) }
load File.join(__dir__, "fixtures/999_Main.rb")
$scene = :boot; Graphics.update
mainFunctionDebug
d = Yami::LoopWatch.dump("x")
ok = d.include?("999_Main.rb:7") && d.include?("<- the culprit")
puts "#{ok ? "PASS" : "FAIL"} loop watch names the line that left the main loop, with its source"
$scene = nil   # end cleanly
exit!(ok ? 0 : 1)
