require_relative "es_stubs"
require "tmpdir"
def check(n, c); puts "#{c ? "PASS" : "FAIL"} #{n}"; $fail = true unless c; end
w = Dir.mktmpdir
File.write(File.join(w, "y.cfg"), "mode=play\nrgss=1\nwidescreen=off\nforce_60=true\nsave_dir=#{w}\n")
ENV["YAMI_CFG"] = File.join(w, "y.cfg"); Dir.chdir(w)
%w[yami_runtime.rb yami_ruby18.rb yami_win32.rb].each { |f| load File.join(File.expand_path("../../app/src/main/assets/yami/scripts", __dir__), f) }
Cmd = Struct.new(:code, :parameters)
class Interpreter; attr_reader :wait_count; def command_106; @wait_count = @parameters[0] * 2; true; end; def set(p); @parameters = p; end; end
class Game_Character; attr_reader :wait_count
  def initialize; @move_route = Struct.new(:list).new([Cmd.new(15, [10]), Cmd.new(1, [])]); @move_route_index = 0; end
  def move_type_custom; c = @move_route.list[@move_route_index]; @wait_count = c.parameters[0] * 2 - 1 if c.code == 15; @move_route_index += 1; end
end
$waited = nil
def pbWait(numframes); $waited = numframes; end
$scene = Object.new
Graphics.frame_rate = 40   # the game's own rate (forced to 60)
Yami::Pace.install
i = Interpreter.new; i.set([20]); i.command_106
c = Game_Character.new; c.move_type_custom
pbWait(30)
check "60 FPS: event waits take as long as at 40 FPS", i.wait_count == 60
check "60 FPS: move route waits stretched (camera stays with walking characters)", c.wait_count == 29
check "60 FPS: pbWait stretched", $waited == 45
exit(1) if $fail
