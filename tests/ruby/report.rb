require_relative "es_stubs"
require "tmpdir"
def check(n, c); puts "#{c ? "PASS" : "FAIL"} #{n}"; $fail = true unless c; end
w = Dir.mktmpdir
File.write(File.join(w, "y.cfg"), "mode=play\nrgss=1\nwidescreen=off\nsave_dir=#{w}\n")
ENV["YAMI_CFG"] = File.join(w, "y.cfg"); Dir.chdir(w)
%w[yami_runtime.rb yami_ruby18.rb yami_win32.rb].each { |f| load File.join(File.expand_path("../../app/src/main/assets/yami/scripts", __dir__), f) }
Cmd = Struct.new(:code, :parameters)
Route = Struct.new(:list)
class Ev
  attr_reader :x, :y, :real_x, :real_y, :character_name, :move_speed, :move_frequency, :move_type
  def initialize(x, y, g); @x, @y, @real_x, @real_y, @character_name = x, y, x * 128, y * 128, g
    @move_route = Route.new([Cmd.new(1, []), Cmd.new(0, [])]); @move_route_index = 0; @move_speed = 3; @move_frequency = 6; @move_type = 0; end
  def transparent; false; end; def through; false; end; def moving?; true; end; def move_route_forcing; true; end
end
class Game_Map; def map_id; 36; end; def display_x; 0; end; def display_y; 0; end; def width; 50; end; def height; 50; end
  def events; @e ||= { 1 => Ev.new(3, 3, "versil"), 2 => Ev.new(40, 40, "mom"), 3 => Ev.new(1, 1, "") }; end; end
class Interp; def initialize; @list = [Cmd.new(355, ["fbDispose"]), Cmd.new(655, ["SceltaStarter.new(1021,1022,1023)"])]; @index = 0; end
  def running?; true; end; end
class Game_System; def map_interpreter; @i ||= Interp.new; end; end
class Game_Player; def x; 3; end; def y; 3; end; def screen_x; 0; end; def screen_y; 0; end; def screen_z(*); 0; end; end
class Scene_Map; end
$game_map = Game_Map.new; $game_system = Game_System.new; $game_player = Game_Player.new; $scene = Scene_Map.new
r = eval("def starter_loop = Yami::Inspector.report\nstarter_loop", TOPLEVEL_BINDING, "077_SceltaStarter.rb", 1)
check "report lists where each character is (on/off screen, moving, forced route)",
      r =~ /ev 1 .*ON screen.*MOVING forced-route/ && r =~ /ev 2 .*off screen/
check "report shows the running event's script", r.include?("| SceltaStarter.new(1021,1022,1023)")
check "report shows where the game's code is right now", r =~ /077_SceltaStarter\.rb:1 /
exit(1) if $fail
