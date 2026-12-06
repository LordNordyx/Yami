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
check "1.8 character code comparison (Xenoverse starter: comparison of String with 6)",
      ("Ab"[0] < 100) && ("z"[0] >= 6) && ("a" < "b") && (begin; "ab" < 6; false; rescue ArgumentError; true; end)
require "tmpdir"
eval(<<~S, TOPLEVEL_BINDING, "050_Compiler.rb", 1)
  class StringInput
    def initialize(s); @string=s; @pos=0; end
    def getc; ch=@string[@pos]; @pos+=1; ch; end
  end
  $si = StringInput.new("\\x03").getc
  File.binwrite(File.join(Dir.tmpdir, "yami_getc.bin"), "\\x04")
  $fg = File.open(File.join(Dir.tmpdir, "yami_getc.bin"), "rb") { |f| f.getc }
S
check "1.8 getc gives bytes to game code (Essentials dex data: growth rate)", $si == 3 && $fg == 4 &&
      eval('File.open(File.join(Dir.tmpdir, "yami_getc.bin"), "rb") { |f| f.getc }', binding, "/usr/lib/ruby/lib.rb", 1) == "\x04"
check "1.8 text: Array#to_s joins in game code, modern elsewhere, String#to_a, Iconv",
      eval('"#{[1, 2]}" + [3, 4].to_s', TOPLEVEL_BINDING, "070_Messages.rb", 1) == "1234" &&
      eval('[1, 2].to_s', TOPLEVEL_BINDING, "/usr/lib/ruby/x.rb", 1) == "[1, 2]" &&
      "a\nb".to_a == ["a\n", "b"] && Iconv.conv("UTF-8", "ISO-8859-1", "caf\xE9".b) == "café"
logged = []
Yami.singleton_class.send(:define_method, :log) { |m| logged << m.to_s }
begin
  eval("def starter_pick(x) = x.fetch(:nope)\nstarter_pick({})", TOPLEVEL_BINDING, "077_SceltaStarter.rb", 1)
rescue KeyError, IndexError
end
begin
  eval("nil.upcase", TOPLEVEL_BINDING, "078_Other.rb", 1)
rescue NoMethodError
end
check "game programming errors go to the log at once, with the place", logged.any? { |m| m =~ /game error: NoMethodError.*078_Other\.rb:1/m }
exit(1) if $fail
