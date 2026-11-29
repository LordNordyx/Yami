require_relative "es_stubs"
require "tmpdir"
w = Dir.mktmpdir
File.write(File.join(w, "y.cfg"), "mode=play\nrgss=1\nwidescreen=off\nsave_dir=#{w}\n")
ENV["YAMI_CFG"] = File.join(w, "y.cfg")
%w[yami_runtime.rb yami_ruby18.rb yami_win32.rb].each { |f| load File.join(File.expand_path("../../app/src/main/assets/yami/scripts", __dir__), f) }
HANDLERS = []
class Ctx; def initialize; @hp = 7; end; def mk; proc { |s, e| return :left_early if s == :ranch; @hp }; end; end
def load_scripts_from_folder
  eval(<<~SCRIPT)
    HANDLERS << proc { |sender, e| return if sender == :ranch; STDERR.puts "handled \#{sender}" }
    HANDLERS << proc { |a, b| STDERR.puts "two args from one array: \#{a.inspect} \#{b.inspect}" if a == 1 }
    3.times { |i| HANDLERS.each { |h| h.call(i == 1 ? :ranch : :house, nil) }; STDERR.puts "frame \#{i}" }
    HANDLERS[1].call([1, 2])
  SCRIPT
  $ran_to_end = true
end
load_scripts_from_folder
c = Ctx.new.mk
def check(n, c) = (puts "#{c ? "PASS" : "FAIL"} #{n}"; $fail = true unless c)
check "return in a script's proc leaves only the proc (Xenoverse map-change handler)", $ran_to_end
check "self and instance variables kept, early return value", c.call(:x, 1) == 7 && c.call(:ranch) == :left_early
check "arity kept (Essentials events dispatch on it)", c.arity == 2
check "procs without return untouched", proc { |x| x }.call(5) == 5
exit(1) if $fail
