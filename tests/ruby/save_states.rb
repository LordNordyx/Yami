require_relative "es_stubs"
require "tmpdir"
def check(n, c); puts "#{c ? "PASS" : "FAIL"} #{n}"; $fail = true unless c; end
w = Dir.mktmpdir
File.write(File.join(w, "y.cfg"), "mode=play\nrgss=1\nwidescreen=off\nsave_dir=#{w}\n")
ENV["YAMI_CFG"] = File.join(w, "y.cfg"); Dir.chdir(w)
%w[yami_runtime.rb yami_ruby18.rb yami_win32.rb].each { |f| load File.join(File.expand_path("../../app/src/main/assets/yami/scripts", __dir__), f) }
class Scene_Map; end
class Game_Temp; end
class Game_Player; attr_accessor :x, :y; def center(*); end; end
class Game_Map; attr_accessor :need_refresh; def map_id; 5; end; end
module Graphics; def self.frame_count; @fc || 100; end; def self.frame_count=(v); @fc = v; end; end
$scene = Scene_Map.new; $game_map = Game_Map.new; $game_player = Game_Player.new; $game_player.x = 3
$game_variables = [0, 42]; $Trainer = { name: "Eman", money: 500 }; $game_temp = Game_Temp.new
$game_switches = [false, proc {}]   # unmarshalable: skipped
Yami::SaveStates.request("save:2:1"); Yami::SaveStates.tick
$game_player.x = 9; $game_variables[1] = 0; $Trainer[:money] = 0; $scene = :battle
Yami::SaveStates.request("load:2:2"); Yami::SaveStates.tick   # refused: not on map
$scene = Scene_Map.new; old = $scene
Yami::SaveStates.request("load:2:3"); Yami::SaveStates.tick
check "save state restores position, variables, party money", $game_player.x == 3 && $game_variables[1] == 42 && $Trainer[:money] == 500
check "load swaps in a fresh map scene", $scene.is_a?(Scene_Map) && !$scene.equal?(old)
check "slot info written for the menu", File.read("#{w}/.states/slot2.txt").lines[1].strip == "Map 5"
Yami::SaveStates.request("load:3:4"); Yami::SaveStates.tick
exit(1) if $fail
