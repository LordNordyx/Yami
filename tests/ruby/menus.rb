# Yami menus: the game's pause menu / PC / Scene_Menu answered by the app.
#   ruby menus.rb <v21|v17|rmxp>
# Essentials shapes as in v21 (GameData, $player, $bag, MenuHandlers) and
# v17 ($Trainer, $PokemonBag, PBItems...), and plain RPG Maker XP.
require_relative "es_stubs"
require "tmpdir"
require "json"
SCRIPTS = File.expand_path("../../app/src/main/assets/yami/scripts", __dir__)
$fails = 0
def check(name, cond); puts "#{cond ? 'PASS' : 'FAIL'} #{name}"; $fails += 1 unless cond; end
flavor = ARGV[0] || "v21"

class Bitmap
  def initialize(a, b = nil)
    if b then @width, @height = a.to_i, b.to_i
    elsif a.to_s.include?("Icons") then @width, @height = 128, 64
    elsif a.to_s.include?("Characters") then @width, @height = 640, 480
    else @width, @height = 96, 96 end
    @font = Font.new
  end
  def to_file(p); File.write(p, "PNG #{@width}x#{@height}"); end
end

work = Dir.mktmpdir("yami-menu"); save = File.join(work, "save"); Dir.mkdir(save)
cmdf = File.join(work, "menu_cmd.txt"); statusf = File.join(work, "status.txt")
File.write(File.join(work, "y.cfg"), "mode=play\nrgss=1\nwidescreen=off\nsave_dir=#{save}\nmenu_cmd_file=#{cmdf}\nstatus_file=#{statusf}\ncontrol_file=#{File.join(work, "c.txt")}\n")
ENV["YAMI_CFG"] = File.join(work, "y.cfg"); File.write(File.join(work, "c.txt"), "")
Dir.chdir(work)
%w[yami_runtime.rb yami_ruby18.rb yami_win32.rb yami_menus.rb].each { |f| load File.join(SCRIPTS, f) }
def section(name, src) = eval(src, TOPLEVEL_BINDING, name)

# the app: a queue of commands, one taken each frame; every published state kept
$queue = []
$reads = 0
$states = []
$busy_seen = 0
module Yami::Menus
  class << self
    alias_method :t_publish, :publish
    def publish
      t_publish
      $states << JSON.parse(File.read(File.join(Yami.cfg("save_dir"), ".menu", "state.json")))
    end
    def read_cmd
      $reads = ($reads || 0) + 1
      ($reads = 0; return "close") if $reads > 200   # nothing left to say: shut it
      c = $queue.shift
      return nil unless c
      $reads = 0
      c.split("|", 2)[1]
    end
  end
end
def status; File.read(Yami.cfg("status_file"))[/^menu=(.*)$/, 1]; end

case flavor
when "v21"
  section("100:Essentials", <<~RB)
    module GameData
      class Species
        def self.icon_filename_from_pokemon(p); "Graphics/Pokemon/Icons/\#{p.species}"; end
        def self.sprite_bitmap_from_pokemon(p); Bitmap.new(96, 96); end
      end
      class Item
        attr_reader :id, :name, :description
        def initialize(id); @id = id; @name = id.to_s.capitalize; @description = "A \#{@name}."; end
        def self.get(id); new(id); end
        def self.icon_filename(id); "Graphics/Items/\#{id}"; end
      end
      class Type
        attr_reader :name
        def initialize(id); @name = id.to_s.capitalize; end
        def self.get(id); new(id); end
      end
      class TrainerType
        def self.player_front_sprite_filename(t); "Graphics/Trainers/\#{t}"; end
      end
    end
    class Pokemon
      class Move
        attr_reader :id, :pp, :total_pp, :type
        def initialize(id, t); @id = id; @pp = 10; @total_pp = 15; @type = t; end
        def name; id.to_s.capitalize; end
      end
      Named = Struct.new(:name)
      attr_accessor :hp, :level, :name, :species
      attr_reader :moves, :status, :item
      def initialize(sp, lv, hp = 20); @species = sp; @name = sp.to_s.capitalize; @level = lv; @hp = hp; @moves = [Move.new(:TACKLE, :NORMAL)]; @status = :NONE; @item = nil; end
      def totalhp; 20; end; def attack; 9; end; def defense; 8; end; def spatk; 7; end; def spdef; 6; end; def speed; 5; end
      def egg?; false; end; def shiny?; false; end; def gender; 0; end
      def speciesName; @name; end
      def types; [:GRASS]; end
      def ability; Named.new("Overgrow"); end
      def nature; Named.new("Bold"); end
      def exp; 100; end; def happiness; 70; end; def personal_id; object_id; end
      def heal; @hp = totalhp; end
    end
    class Player
      attr_accessor :party, :money, :name
      def initialize; @party = [Pokemon.new(:CHIKORITA, 6), Pokemon.new(:PIDGEY, 3)]; @money = 3500; @name = "Eman"; end
      def public_ID; 12401; end; def badge_count; 1; end; def trainer_type; :POKEMONTRAINER_Red; end
      def has_pokedex; true; end
      def pokedex; Struct.new(:seen_count, :owned_count).new(12, 4); end
    end
    class PokemonBag
      attr_reader :pockets
      def initialize; @pockets = [[], [[:POTION, 3], [:REPEL, 1]], [], [[:BICYCLE, 1]]]; end
      def self.pocket_names; ["Items", "Medicine", "Key Items"]; end
    end
    module ItemHandlers
      def self.hasOutHandler(i); i == :POTION; end
      def self.hasUseInFieldHandler(i); i != :POTION; end
    end
    $used = []
    def pbUseItem(bag, item, scene = nil)
      $used << item
      $busy_during_use = File.read(Yami.cfg("status_file"))[/^menu=(\\w+)/, 1]
      return 2 if item == :BICYCLE
      return 0 if item == :REPEL
      1
    end
    $field = []
    def pbUseKeyItemInField(item); $field << item; true; end
    module Game
      def self.save; $saved = true; true; end
    end
    module MenuHandlers
      @@h = { pause_menu: { pokedex: { "name" => "Pokédex", "effect" => proc { |m| m.pbRefresh; $dex = true; false } },
                            quit: { "name" => "Quit", "effect" => proc { |m| m.pbHideMenu; true } } } }
      def self.each_available(menu, *args)
        @@h[menu].each { |opt, h| yield opt, h, h["name"] }
      end
    end
    class PokemonPauseMenu_Scene
      def pbRefresh; raise "the game's own menu window must not be drawn"; end
      def pbHideMenu; raise "the game's own menu window must not be drawn"; end
    end
    class PokemonPauseMenu
      def initialize(scene); @scene = scene; end
      def pbRefresh; @scene.pbRefresh; end
      def pbHideMenu; @scene.pbHideMenu; end
      def pbStartPokemonMenu; $game_menu_shown = true; :game_menu; end
    end
    class PokemonBox
      attr_reader :pokemon, :name
      def initialize(n); @name = "Box \#{n}"; @pokemon = Array.new(30); end
      def [](i); @pokemon[i]; end
      def []=(i, v); @pokemon[i] = v; end
    end
    class PokemonStorage
      attr_reader :boxes
      attr_accessor :currentBox
      def initialize; @boxes = (1..3).map { |n| PokemonBox.new(n) }; @currentBox = 1; end
      def maxBoxes; @boxes.size; end
      def maxPokemon(b); b == -1 ? 6 : 30; end
      def party; $player.party; end
      def [](x, y); x == -1 ? party[y] : @boxes[x][y]; end
      def []=(x, y, v); x == -1 ? (party[y] = v) : (@boxes[x][y] = v); end
      def pbMove(bd, id, bs, is)
        if bd == -1
          party << self[bs, is]
        else
          id = (0...30).find { |i| !self[bd, i] } if id < 0
          self[bd, id] = self[bs, is]
        end
        self[bs, is] = nil
        party.compact!
        true
      end
    end
    class PokemonStorageScreen
      def initialize(scene, storage); @scene = scene; @storage = storage; end
      def pbStartScreen(cmd); $game_pc = true; end
    end
    class PokemonGlobalMetadata; end
    class Game_Temp; attr_accessor :menu_calling, :in_menu; end
    $game_temp = Game_Temp.new
    class Scene_Map
      # a plugin's own pause menu (not PokemonPauseMenu)
      def call_menu; $plugin_menu = true; $game_temp.in_menu = false; end
    end
    $player = Player.new
    $bag = PokemonBag.new
    $storage = PokemonStorage.new
    $storage[1, 4] = Pokemon.new(:RATTATA, 2)
  RB
  $scene = Scene_Map.new
  Yami::Features::STATE["yami_menus"] = true
  Graphics.update
  check "hooks put in on the first map frame", PokemonPauseMenu.method_defined?(:yami_game_menu) && PokemonStorageScreen.method_defined?(:yami_game_pc)

  menu = PokemonPauseMenu.new(PokemonPauseMenu_Scene.new)
  $queue = [nil, "1|swap:0:1", nil, "2|use:1:0", "3|use:1:1", "4|save", "5|more:h:pokedex", "6|close"]
  r = menu.pbStartPokemonMenu
  s0 = $states[0]
  check "menu state published: trainer", s0["trainer"]["name"] == "Eman" && s0["trainer"]["money"] == 3500 && s0["trainer"]["id"] == "12401" &&
        s0["trainer"]["badges"] == 1 && s0["trainer"]["seen"] == 12 && s0["trainer"]["owned"] == 4 && s0["trainer"]["sprite"].to_s.end_with?(".png")
  pk = s0["party"][0]
  check "party: name, level, HP, types, moves, ability, nature, stats",
        pk["name"] == "Chikorita" && pk["level"] == 6 && pk["hp"] == 20 && pk["types"] == [{ "id" => "GRASS", "name" => "Grass" }] &&
        pk["moves"][0]["name"] == "Tackle" && pk["moves"][0]["maxpp"] == 15 && pk["moves"][0]["type"]["id"] == "NORMAL" &&
        pk["ability"] == "Overgrow" && pk["nature"] == "Bold" && pk["stats"] == [20, 9, 8, 7, 6, 5]
  check "party: icons cropped to one frame, a front picture", File.read(pk["icon"]) == "PNG 64x64" && File.exist?(pk["front"].to_s)
  bag = s0["bag"]["pockets"]
  check "bag: pockets named by the game, empty ones too", bag.map { |p| p["name"] } == ["Items", "Medicine", "Key Items"] &&
        bag[0]["items"].map { |i| [i["name"], i["qty"], i["use"]] } == [["Potion", 3, true], ["Repel", 1, true]] && bag[0]["items"][0]["desc"] == "A Potion."
  check "more: the game's own menu entries", s0["more"].map { |m| m["id"] } == ["h:pokedex", "h:quit"]
  check "swap: party order changed", $player.party.map(&:species) == [:PIDGEY, :CHIKORITA] && $states[1]["party"][0]["name"] == "Pidgey"
  check "use: the game's pbUseItem, with the menu hidden meanwhile", $used == [:POTION, :REPEL] && $busy_during_use == "busy"
  check "save: Game.save", $saved && $states[4]["msg"] == "Game saved."
  check "more: the game's entry runs, its menu window never drawn", $dex == true
  check "closed: status says so, nothing of the game's menu shown", status.start_with?("closed") && !$game_menu_shown && r.nil?
  # a field item: the menu closes, then the game uses it
  $queue = ["7|use:3:0"]
  menu.pbStartPokemonMenu
  check "a field item (Bicycle): menu closes, the game uses it in the field", $field == [:BICYCLE] && status.start_with?("closed")
  # the game's own menu on request
  $queue = ["8|game_menu"]
  r = menu.pbStartPokemonMenu
  check "the game's own menu when asked for", $game_menu_shown && r == :game_menu
  # an entry that closes the menu (Quit)
  $queue = ["9|more:h:quit"]
  $states.clear
  menu.pbStartPokemonMenu
  check "an entry returning true closes the menu", status.start_with?("closed") && $states.size == 1
  # off: the game's own menu
  $game_menu_shown = false
  Yami::Features::STATE["yami_menus"] = false
  menu.pbStartPokemonMenu
  check "Yami menus off: the game's own menu", $game_menu_shown
  Yami::Features::STATE["yami_menus"] = true
  # a broken state falls back to the game's own menu
  $game_menu_shown = false
  def $player.party; raise "custom party"; end
  r = menu.pbStartPokemonMenu
  check "anything unexpected: the game's own menu instead", $game_menu_shown && r == :game_menu
  class << $player; remove_method :party; end

  # a plugin's own menu, opened by the map: Yami's menu instead, theirs on request
  $states.clear
  $queue = ["20|close"]
  $game_temp.menu_calling = true
  Scene_Map.new.call_menu
  check "a plugin's pause menu (Scene_Map#call_menu): Yami's menu instead", $states.size == 1 && !$plugin_menu &&
        !$game_temp.menu_calling && !$game_temp.in_menu && $states[0]["more"].map { |m| m["id"] } == ["h:pokedex", "h:quit"]
  $queue = ["21|game_menu"]
  Scene_Map.new.call_menu
  check "  the plugin's own menu when asked for", $plugin_menu
  # PC boxes
  $states.clear
  pc = PokemonStorageScreen.new(nil, $storage)
  $queue = ["10|pcmove:1:4:-1:-1", "11|pcmove:-1:0:2:5", "12|box:2", "13|pcmove:-1:0:1:0", "14|pcmove:-1:0:1:1", "15|close"]
  pc.pbStartScreen(0)
  b0 = $states[0]["boxes"]
  check "PC: boxes, current box, names, fill, slots", b0["count"] == 3 && b0["current"] == 1 && b0["names"][2] == "Box 3" &&
        b0["fill"] == [0, 1, 0] && b0["slots"][4]["name"] == "Rattata" && b0["slots"][0].nil?
  check "PC: withdraw into the party (the game's pbMove)", $states[1]["party"].map { |p| p["name"] } == %w[Pidgey Chikorita Rattata]
  check "PC: deposit to a box slot", $storage[2, 5]&.species == :PIDGEY && $states[2]["party"].size == 2
  check "PC: switch box", $states[3]["boxes"]["current"] == 2 && $states[3]["boxes"]["slots"][5]["name"] == "Pidgey"
  check "PC: the last Pokémon able to battle stays", $states[5]["msg"].to_s.include?("last") && $player.party.map(&:species) == [:RATTATA]
  check "PC: the game's PC screen never shown", !$game_pc

when "v17"
  section("100:Essentials", <<~RB)
    module PBTypes; GRASS = 12; def self.getName(t); "Planta"; end; end
    def getConstantName(mod, v); mod.constants.find { |c| mod.const_get(c) == v }.to_s; end
    module PBItems; def self.getName(i); { 1 => "Poción", 2 => "Bici" }[i]; end; end
    module PBMoves; def self.getName(i); "Placaje"; end; end
    module PBAbilities; def self.getName(i); "Espesura"; end; end
    module PBNatures; def self.getName(i); "Osada"; end; end
    module MessageTypes; ItemDescriptions = 1; end
    def pbGetMessage(t, i); "Desc \#{i}"; end
    def pbPokemonIconFile(p); "Graphics/Icons/icon152"; end
    def pbLoadPokemonBitmap(p); Bitmap.new(160, 160); end
    def pbItemIconFile(i); "Graphics/Icons/item\#{i}"; end
    def pbTrainerSpriteFile(t); "Graphics/Characters/trainer000"; end
    def pbPocketNames; ["", "Objetos", "Clave"]; end
    class PBMove
      attr_reader :id, :pp, :totalpp, :type
      def initialize(id); @id = id; @pp = 35; @totalpp = 35; @type = 0; end
    end
    class PokeBattle_Pokemon
      attr_accessor :hp, :level, :name
      def initialize; @hp = 22; @level = 6; @name = "Chikorita"; end
      def totalhp; 22; end; def attack; 9; end; def defense; 8; end; def spatk; 7; end; def spdef; 6; end; def speed; 5; end
      def isEgg?; false; end; def isShiny?; true; end; def gender; 1; end; def status; 2; end
      def speciesName; "Chikorita"; end; def type1; 12; end; def type2; 12; end
      def moves; [PBMove.new(33), PBMove.new(0)]; end
      def ability; 65; end; def nature; 3; end; def item; 1; end
      def exp; 100; end; def growthrate; 0; end; def ot; "Rojo"; end; def personalID; 7; end; def species; 152; end
    end
    class PokeBattle_Trainer
      attr_accessor :party, :money, :name
      def initialize; @party = [PokeBattle_Pokemon.new]; @money = 500; @name = "Rojo"; end
      def publicID(id = nil); 999; end; def numbadges; 2; end; def trainertype; 0; end
      def pokedexSeen; 5; end; def pokedexOwned; 2; end; def pokedex; true; end
    end
    class PokemonBag
      attr_reader :pockets
      def initialize; @pockets = [[], [[1, 2]], [[2, 1]]]; end
    end
    module ItemHandlers; def self.hasOutHandler(i); i == 1; end; def self.hasUseInFieldHandler(i); i == 2; end; end
    def pbSave; $saved = true; true; end
    class PokemonOption_Scene; end
    class PokemonOptionScreen; def initialize(s); end; def pbStartScreen; $options = true; end; end
    def pbFadeOutIn(z); yield; end
    class PokemonMenu_Scene; end
    class PokemonMenu
      def initialize(scene); @scene = scene; end
      def pbStartPokemonMenu; $game_menu_shown = true; end
    end
    class Scene_Map; end
    $Trainer = PokeBattle_Trainer.new
    $PokemonBag = PokemonBag.new
  RB
  $scene = Scene_Map.new
  Yami::Features::STATE["yami_menus"] = true
  Graphics.update
  $queue = ["1|more:options", "2|save", "3|close"]
  PokemonMenu.new(PokemonMenu_Scene.new).pbStartPokemonMenu
  s0 = $states[0]
  pk = s0["party"][0]
  check "v17: trainer from $Trainer", s0["trainer"]["name"] == "Rojo" && s0["trainer"]["id"] == "00999" && s0["trainer"]["badges"] == 2 && s0["trainer"]["seen"] == 5
  check "v17: numeric types, items, moves named through PB* modules",
        pk["types"] == [{ "id" => "GRASS", "name" => "Planta" }] && pk["item"]["name"] == "Poción" && pk["moves"].map { |m| m["name"] } == ["Placaje"] &&
        pk["ability"] == "Espesura" && pk["nature"] == "Osada" && pk["shiny"] && pk["status"] == "POISON" && pk["ot"] == "Rojo"
  check "v17: bag pockets after the blank name", s0["bag"]["pockets"].map { |p| p["name"] } == %w[Objetos Clave] && s0["bag"]["pockets"][0]["items"][0]["desc"] == "Desc 1"
  check "v17: its screens by name (options)", s0["more"].any? { |m| m["id"] == "options" } && $options
  check "v17: pbSave", $saved && !$game_menu_shown

when "rmxp"
  section("001:RPG", <<~RB)
    D = Struct.new(:name, :description, :icon_name, :sp_cost)
    $data_items = [nil, D.new("Potion", "Heals", "021-Potion01")]
    $data_weapons = [nil, D.new("Sword", "Sharp", "001-Weapon01")]
    $data_armors = [nil]
    $data_classes = [nil, D.new("Fighter")]
    $data_states = [nil, D.new("Venom")]
    $data_skills = [nil, D.new("Cross Cut", "", "", 8)]
    class Game_Actor
      attr_reader :name, :level, :hp, :maxhp, :sp, :maxsp, :exp, :class_id, :weapon_id, :armor1_id, :armor2_id, :armor3_id, :armor4_id,
                  :states, :skills, :character_name, :battler_name, :atk, :pdef, :mdef, :str, :dex, :agi, :int
      def initialize; @name = "Aluxes"; @level = 3; @hp = 50; @maxhp = 60; @sp = 5; @maxsp = 10; @exp = 40; @class_id = 1
        @weapon_id = 1; @armor1_id = @armor2_id = @armor3_id = @armor4_id = 0; @states = [1]; @skills = [1]
        @character_name = "001-Fighter01"; @battler_name = "001-Fighter01"; @atk = @pdef = @mdef = @str = @dex = @agi = @int = 10; end
      def next_rest_exp_s; "12"; end
    end
    class Game_Party
      attr_reader :actors, :gold, :steps
      def initialize; @actors = [Game_Actor.new]; @gold = 120; @steps = 9; end
      def item_number(i); i == 1 ? 4 : 0; end
      def weapon_number(i); 1; end
      def armor_number(i); 0; end
    end
    class Game_System; attr_accessor :save_disabled; end
    class Scene_Map; end
    class Spriteset_Map; def dispose; end; end
    class Scene_Item; end
    class Scene_Status; attr_reader :i; def initialize(i); @i = i; end; end
    class Scene_Menu
      def initialize(i = 0); end
      def main; $game_menu_shown = true; end
    end
    $game_party = Game_Party.new
    $game_system = Game_System.new
  RB
  $scene = Scene_Map.new
  Yami::Features::STATE["yami_menus"] = true
  Graphics.update
  check "RPG Maker XP: Scene_Menu hooked", Scene_Menu.method_defined?(:yami_game_main)
  sc = Scene_Menu.new
  $scene = sc
  $queue = ["1|rmxp:status:0"]
  sc.main
  s0 = $states[0]
  a = s0["actors"][0]
  check "RPG Maker XP: actors with class, HP/SP, states, equipment, skills",
        a["name"] == "Aluxes" && a["cls"] == "Fighter" && a["maxsp"] == 10 && a["states"] == ["Venom"] &&
        a["equips"][0]["name"] == "Sword" && a["skills"][0]["sp"] == 8 && File.read(a["icon"]) == "PNG 160x120"
  check "RPG Maker XP: items, weapons, gold", s0["bag"]["pockets"][0]["items"][0]["qty"] == 4 && s0["bag"]["pockets"][1]["items"][0]["name"] == "Sword" && s0["trainer"]["money"] == 120
  check "RPG Maker XP: the game's status screen picked", $scene.is_a?(Scene_Status) && $scene.i == 0 && !$game_menu_shown
  sc2 = Scene_Menu.new; $scene = sc2
  $queue = ["2|close"]
  sc2.main
  check "RPG Maker XP: closed back to the map", $scene.is_a?(Scene_Map)
end
exit($fails.zero? ? 0 : 1)
