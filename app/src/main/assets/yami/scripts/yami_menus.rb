# =============================================================================
#  Yami menus: one menu for every game, drawn by the app
# =============================================================================
# When the game opens its pause menu (Pokémon Essentials v16-v21:
# PokemonMenu / PokemonPauseMenu#pbStartPokemonMenu; other RPG Maker XP
# games: Scene_Menu) or its PC boxes (PokemonStorageScreen#pbStartScreen),
# the game waits here instead while the app shows Yami's own menu over it.
# This side reads the game's data (party, bag, trainer, boxes) into a JSON
# file and carries out what the player picks - always through the game's
# own code where the game has it (pbUseItem, Game.save, its storage's
# pbMove, its menu entries), so saves, plugins and custom items keep working.
#
#   status "menu" = "open|<seq>|<state.json>"  the app shows the menu
#                   "busy|<seq>"               a game screen is up: app hides
#                   "closed|<seq>"             gone
#   the app answers in menu_cmd_file: "<n>|<command>"
#
# Anything this side does not recognise falls back to the game's own menu.
module Yami
  module Menus
    @seq = 0
    @cmd_n = nil
    @installed = false
    @icons = {}
    @open = false

    # The game's menu object, with its own window never shown: its entries
    # (v20+ MenuHandlers) call pbHideMenu, pbRefresh... on its scene.
    class NullScene
      def method_missing(*_a); nil; end
      def respond_to_missing?(*_a); true; end
    end

    module_function

    def enabled?
      Yami.cfg("mode", "play") == "play" && Yami::Features.on?("yami_menus") && !Yami.cfg("menu_cmd_file").to_s.empty?
    end

    def open?; @open; end

    # ------------------------------------------------------------- hooks
    def install
      return if @installed
      @installed = true
      hooked = []
      [:PokemonPauseMenu, :PokemonMenu].each do |c|
        next unless Object.const_defined?(c)
        k = Object.const_get(c)
        next unless k.is_a?(Class) && k.method_defined?(:pbStartPokemonMenu)
        next if k.method_defined?(:yami_game_menu)
        k.class_eval do
          alias_method :yami_game_menu, :pbStartPokemonMenu
          def pbStartPokemonMenu(*a)
            Yami::Menus.pause(self) { yami_game_menu(*a) }
          end
        end
        hooked << c
      end
      if Object.const_defined?(:PokemonStorageScreen)
        k = Object.const_get(:PokemonStorageScreen)
        if k.is_a?(Class) && k.method_defined?(:pbStartScreen) && !k.method_defined?(:yami_game_pc)
          k.class_eval do
            alias_method :yami_game_pc, :pbStartScreen
            def pbStartScreen(*a)
              Yami::Menus.pc(self) { yami_game_pc(*a) }
            end
          end
          hooked << :PokemonStorageScreen
        end
      end
      # every Essentials menu is opened by the map (Scene_Map#call_menu):
      # also those plugins make (Anil, Voltseon's...), whatever class they use
      if defined?(::Scene_Map) && ::Scene_Map.method_defined?(:call_menu) && !::Scene_Map.method_defined?(:yami_game_call_menu) &&
         (!hooked.empty? || defined?(::PokemonGlobalMetadata))
        ::Scene_Map.class_eval do
          alias_method :yami_game_call_menu, :call_menu
          def call_menu(*a)
            Yami::Menus.from_map { yami_game_call_menu(*a) }
          end
        end
        hooked << :"Scene_Map#call_menu"
      end
      # a plain RPG Maker XP game: its menu scene
      if hooked.empty? && defined?(::Scene_Menu) && ::Scene_Menu.method_defined?(:main) &&
         !::Scene_Menu.method_defined?(:yami_game_main) && $game_party.respond_to?(:actors)
        ::Scene_Menu.class_eval do
          alias_method :yami_game_main, :main
          def main(*a)
            Yami::Menus.rmxp_main(self) { yami_game_main(*a) }
          end
        end
        hooked << :Scene_Menu
      end
      Yami.log("Yami menus: #{hooked.empty? ? "no menu of this game recognised - its own menus stay" : "in place of #{hooked.join(", ")}"}")
    rescue StandardError => e
      Yami.log("Yami menus: #{e.class}: #{e.message}")
    end

    # ------------------------------------------------------------- entry points
    def pause(menu)
      return yield unless enabled? && !@open
      @menu = menu
      @flavor = :ess
      run(:pause) { yield }
    end

    # the map's menu button, before any game menu class is involved
    def from_map
      return yield unless enabled? && !@open && trainer
      $game_temp.menu_calling = false if $game_temp.respond_to?(:menu_calling=)
      $game_temp.in_menu = true if $game_temp.respond_to?(:in_menu=)
      $game_player.straighten if $game_player.respond_to?(:straighten)
      menu = nil
      [:PokemonPauseMenu, :PokemonMenu].each do |c|
        next if menu || !Object.const_defined?(c)
        menu = (Object.const_get(c).new(NullScene.new) rescue nil)
      end
      @menu = menu
      @flavor = :ess
      Yami.log("Yami menus: opened from the map")
      run(:pause) { yield }
    ensure
      $game_temp.in_menu = false if $game_temp.respond_to?(:in_menu=) && !@open
    end

    def pc(screen)
      return yield unless enabled? && !@open && screen.instance_variable_get(:@storage)
      @screen = screen
      @storage = screen.instance_variable_get(:@storage)
      @flavor = :ess
      @box = (@storage.currentBox rescue 0).to_i
      run(:pc) { yield }
    end

    # RPG Maker XP's Scene_Menu: Yami's menu over the map; picking the game's
    # item / skill / equip / status / save / end screens switches to them,
    # and they come back here as Scene_Menu does
    def rmxp_main(scene)
      return yield unless enabled? && !@open
      @flavor = :rmxp
      @rmxp_scene = scene
      @next_scene = nil
      spriteset = (Spriteset_Map.new rescue nil)
      Graphics.transition
      begin
        run(:pause) { @next_scene = :game_menu }
      ensure
        Graphics.freeze
        spriteset&.dispose rescue nil
      end
      case @next_scene
      when :game_menu
        # the game's own menu, this once
        @open = true
        begin
          scene.yami_game_main
        ensure
          @open = false
        end
      when nil
        $scene = Scene_Map.new if $scene.equal?(scene)
      else
        $scene = @next_scene if $scene.equal?(scene)
      end
    end

    # ------------------------------------------------------------- the loop
    # The game is held here (as it is in its own menu) until the player
    # closes the menu. Returns what the game's menu would.
    def run(kind)
      @open = true
      @kind = kind
      @msg = nil
      @close_after = nil
      fallback = false
      begin
        publish
        loop do
          Graphics.update
          Input.update if defined?(Input)
          cmd = read_cmd
          next unless cmd
          break if cmd == "close"
          if cmd == "game_menu"
            fallback = true
            break
          end
          perform(cmd)
          break if @close_after
          publish
        end
      rescue StandardError => e
        Yami.log("Yami menus: #{e.class}: #{e.message} at #{e.backtrace&.first(3)&.join(" < ")} - the game's own menu instead")
        fallback = true
      ensure
        Yami.status("menu", "closed|#{@seq}")
        @open = false
      end
      wait_input_release
      @close_after&.call
      if fallback
        @open = true
        begin
          return yield
        ensure
          @open = false
        end
      end
      nil
    end

    # the button that closed the menu must not reach the game
    def wait_input_release
      return unless defined?(Input) && Input.respond_to?(:press?)
      6.times do
        Graphics.update
        Input.update
        held = defined?(Input::B) && [Input::B, Input::C].any? { |b| Input.press?(b) }
        break unless held
      end
    rescue StandardError
    end

    def read_cmd
      raw = (IO.read(Yami.cfg("menu_cmd_file")) rescue nil)
      return nil if raw.nil? || raw.empty?
      n, cmd = raw.strip.split("|", 2)
      return nil if n.nil? || n == @cmd_n
      @cmd_n = n
      cmd.to_s
    end

    def publish
      @seq += 1
      dir = menu_dir
      path = File.join(dir, "state.json")
      data = @flavor == :rmxp ? rmxp_state : (@kind == :pc ? pc_state : pause_state)
      data["seq"] = @seq
      data["kind"] = @kind.to_s
      data["flavor"] = @flavor.to_s
      data["msg"] = @msg if @msg
      @msg = nil
      tmp = path + ".tmp"
      IO.write(tmp, json(data))
      File.rename(tmp, path)
      Yami.status("menu", "open|#{@seq}|#{path}")
    end

    def busy
      Yami.status("menu", "busy|#{@seq}")
      yield
    ensure
      Graphics.update rescue nil
    end

    def menu_dir
      d = File.join(Yami.cfg("save_dir").to_s, ".menu")
      Dir.mkdir(d) unless File.directory?(d)
      i = File.join(d, "icons")
      Dir.mkdir(i) unless File.directory?(i)
      d
    end

    # ------------------------------------------------------------- commands
    def perform(cmd)
      op, *args = cmd.split(":")
      case op
      when "swap"       then swap_party(args[0].to_i, args[1].to_i)
      when "use"        then use_item(args[0].to_i, args[1].to_i)
      when "save"       then save_game
      when "more"       then more(args.join(":"))
      when "box"        then @box = args[0].to_i
      when "pcmove"     then pc_move(*args.map(&:to_i))
      when "rmxp"       then rmxp_go(args[0], args[1].to_i)
      end
    rescue StandardError => e
      @msg = "Couldn't do that here (#{e.class})"
      Yami.log("Yami menus: #{cmd}: #{e.class}: #{e.message} at #{e.backtrace&.first(3)&.join(" < ")}")
    end

    def swap_party(a, b)
      party = trainer.party
      return if a == b || !party[a] || !party[b]
      party[a], party[b] = party[b], party[a]
    end

    def use_item(pocket, index)
      bag = self.bag
      slot = bag.pockets[pocket][index]
      item = slot && slot[0]
      return unless item
      ret = 0
      busy do
        ret = pbUseItem(bag, item)
      end
      if ret == 2
        # used in the field (Bicycle, Rod, Repel...): out of the menu, then use it
        @close_after = -> {
          $game_temp.in_menu = false if $game_temp.respond_to?(:in_menu=)
          if Kernel.respond_to?(:pbUseKeyItemInField) then Kernel.pbUseKeyItemInField(item)
          else pbUseKeyItemInField(item)
          end
        }
      end
      # (not used: the game has said why itself)
    end

    def save_game
      if save_disabled?
        @msg = "Saving isn't allowed right now."
        return
      end
      ok = false
      busy do
        ok = if defined?(::Game) && ::Game.respond_to?(:save) then ::Game.save
             elsif respond_to?(:pbSave, true) then pbSave
             else false
             end
      end
      @msg = ok ? "Game saved." : "The game didn't save."
    end

    # the game's own menu entries (and its other screens)
    def more(id)
      return unless @menu
      if id.start_with?("h:")
        name = id[2..].to_sym
        entry = nil
        each_menu_entry { |opt, hash, _n| entry = hash if opt == name }
        return unless entry && entry["effect"]
        close = false
        with_null_scene do
          busy { close = entry["effect"].call(@menu) }
        end
        @close_after = -> {} if close
      else
        busy { classic_screen(id) }
      end
    end

    def each_menu_entry(&b)
      return unless defined?(::MenuHandlers) && ::MenuHandlers.respond_to?(:each_available)
      begin
        ::MenuHandlers.each_available(:pause_menu, @menu, &b)
      rescue ArgumentError
        ::MenuHandlers.each_available(:pause_menu, &b)
      end
    end

    def with_null_scene
      old = @menu.instance_variable_get(:@scene)
      @menu.instance_variable_set(:@scene, NullScene.new)
      yield
    ensure
      @menu.instance_variable_set(:@scene, old)
    end

    def fade
      if respond_to?(:pbFadeOutIn, true)
        pbFadeOutIn(99999) { yield }
      else
        yield
      end
    end

    # older Essentials (v16-v19): its screens by name
    CLASSIC = {
      "pokedex" => "Pokédex", "party" => "Party", "bag" => "Bag", "card" => "Trainer card",
      "savescreen" => "Save (game's screen)", "options" => "Options",
    }.freeze

    def classic_entries
      out = []
      out << ["pokedex", CLASSIC["pokedex"]] if defined?(::PokemonPokedexMenu_Scene) || defined?(::PokemonPokedex_Scene) || defined?(::PokemonPokedexScene)
      out << ["party", CLASSIC["party"]] if defined?(::PokemonParty_Scene) || defined?(::PokemonScreen_Scene)
      out << ["bag", CLASSIC["bag"]] if defined?(::PokemonBag_Scene)
      out << ["card", CLASSIC["card"]] if defined?(::PokemonTrainerCard_Scene)
      out << ["savescreen", CLASSIC["savescreen"]] if defined?(::PokemonSave_Scene) && defined?(::PokemonSaveScreen)
      out << ["options", CLASSIC["options"]] if defined?(::PokemonOption_Scene)
      out
    end

    def classic_screen(id)
      case id
      when "pokedex"
        fade do
          if defined?(::PokemonPokedexMenu_Scene) && defined?(::PokemonPokedexMenuScreen)
            PokemonPokedexMenuScreen.new(PokemonPokedexMenu_Scene.new).pbStartScreen
          elsif defined?(::PokemonPokedex_Scene)
            PokemonPokedexScreen.new(PokemonPokedex_Scene.new).pbStartScreen
          else
            PokemonPokedex.new(PokemonPokedexScene.new).pbStartScreen
          end
        end
      when "party"
        fade do
          if defined?(::PokemonParty_Scene)
            PokemonPartyScreen.new(PokemonParty_Scene.new, trainer.party).pbPokemonScreen
          else
            PokemonScreen.new(PokemonScreen_Scene.new, trainer.party).pbPokemonScreen
          end
        end
      when "bag"
        item = nil
        fade { item = PokemonBagScreen.new(PokemonBag_Scene.new, bag).pbStartScreen }
        if item && item != 0
          @close_after = -> {
            Kernel.respond_to?(:pbUseKeyItemInField) ? Kernel.pbUseKeyItemInField(item) : pbUseKeyItemInField(item)
          }
        end
      when "card"
        fade { PokemonTrainerCardScreen.new(PokemonTrainerCard_Scene.new).pbStartScreen }
      when "savescreen"
        PokemonSaveScreen.new(PokemonSave_Scene.new).pbSaveScreen
      when "options"
        fade { PokemonOptionScreen.new(PokemonOption_Scene.new).pbStartScreen }
      end
    end

    # ------------------------------------------------------------- the game's data
    def trainer; (defined?($player) && $player) || $Trainer; end
    def save_disabled?; $game_system.respond_to?(:save_disabled) && $game_system.save_disabled ? true : false; end
    def bag; (defined?($bag) && $bag) || $PokemonBag; end
    def v19?; defined?(::GameData) && defined?(::GameData::Species); end

    def try(o, *names, default: nil)
      names.each do |n|
        next unless o.respond_to?(n)
        v = (o.send(n) rescue nil)
        return v unless v.nil?
      end
      default
    end

    def text(s)
      t = s.to_s.dup
      t.force_encoding("UTF-8")
      t.valid_encoding? ? t : t.scrub("?")
    rescue StandardError
      s.to_s
    end

    def const_name(mod, id)
      return id.to_s if id.is_a?(Symbol)
      (getConstantName(mod, id) rescue nil).to_s
    end

    def type_entry(t)
      return nil if t.nil? || (t.is_a?(Integer) && t < 0)
      name = v19? ? (GameData::Type.get(t).name rescue t.to_s) : (PBTypes.getName(t) rescue t.to_s)
      id = t.is_a?(Integer) && defined?(::PBTypes) ? const_name(PBTypes, t) : t.to_s
      { "id" => id.upcase, "name" => text(name) }
    end

    def item_name(i)
      return nil if i.nil? || i == 0
      v19? ? text(GameData::Item.get(i).name) : text(PBItems.getName(i))
    rescue StandardError
      i.to_s
    end

    def item_desc(i)
      v19? ? text(GameData::Item.get(i).description) : text(pbGetMessage(MessageTypes::ItemDescriptions, i))
    rescue StandardError
      ""
    end

    def item_icon(i)
      path = if v19? && GameData::Item.respond_to?(:icon_filename) then GameData::Item.icon_filename(i)
             elsif respond_to?(:pbItemIconFile, true) then pbItemIconFile(i)
             end
      icon_file(path)
    end

    def statuses; [nil, "SLEEP", "POISON", "BURN", "PARALYSIS", "FROZEN"]; end

    def pokemon(p, full: false, front: true)
      return nil unless p
      egg = try(p, :egg?, :isEgg?, default: false) ? true : false
      h = {
        "name" => text(p.name), "level" => p.level.to_i, "egg" => egg,
        "hp" => p.hp.to_i, "maxhp" => p.totalhp.to_i,
        "shiny" => try(p, :shiny?, :isShiny?, default: false) ? true : false,
        "gender" => (p.gender rescue 2).to_i,
        "icon" => pokemon_icon(p),
      }
      st = (p.status rescue nil)
      st = st.is_a?(Integer) ? statuses[st] : st.to_s.upcase
      h["status"] = st if st && st != "" && st != "NONE"
      it = (p.item rescue nil)
      it = it.id if it.respond_to?(:id) && !it.is_a?(Integer) && !it.is_a?(Symbol)
      it = nil if it == 0
      h["item"] = { "name" => item_name(it), "icon" => (full ? item_icon(it) : nil) } if it
      return h if egg && !full
      h["species"] = text(try(p, :speciesName) || "")
      types = if p.respond_to?(:types) then p.types else [p.type1, p.type2] end rescue []
      h["types"] = types.uniq.map { |t| type_entry(t) }.compact
      return h unless full
      unless egg
        h["stats"] = [p.totalhp, p.attack, p.defense, p.spatk, p.spdef, p.speed].map(&:to_i) rescue nil
        h["moves"] = (p.moves || []).map { |m| move(m) }.compact
        ab = (p.ability rescue nil)
        h["ability"] = text(ab.respond_to?(:name) ? ab.name : (PBAbilities.getName(ab) rescue ab)) if ab
        na = (p.nature rescue nil)
        h["nature"] = text(na.respond_to?(:name) ? na.name : (PBNatures.getName(na) rescue na)) if na
        h["exp"] = (p.exp rescue 0).to_i
        nxt = if p.respond_to?(:growth_rate) then p.growth_rate.minimum_exp_for_level(p.level + 1)
              elsif defined?(::PBExperience) && p.respond_to?(:growthrate) then PBExperience.pbGetStartExperience(p.level + 1, p.growthrate)
              end rescue nil
        h["next"] = nxt.to_i if nxt
        h["happiness"] = try(p, :happiness)
        ot = p.respond_to?(:owner) ? (p.owner.name rescue nil) : try(p, :ot)
        h["ot"] = text(ot) if ot
        h["front"] = pokemon_front(p) if front
      end
      h
    end

    def move(m)
      return nil if m.nil? || m.id.nil? || m.id == 0
      name = m.respond_to?(:name) ? m.name : PBMoves.getName(m.id)
      total = try(m, :total_pp, :totalpp, default: 0)
      { "name" => text(name), "pp" => m.pp.to_i, "maxpp" => total.to_i, "type" => type_entry(m.type) }
    rescue StandardError
      nil
    end

    def pokemon_icon(p)
      path = if v19? && GameData::Species.respond_to?(:icon_filename_from_pokemon) then GameData::Species.icon_filename_from_pokemon(p)
             else pbPokemonIconFile(p)
             end
      icon_file(path, crop: :square)
    rescue StandardError
      nil
    end

    def pokemon_front(p)
      key = "front-#{try(p, :personal_id, :personalID) || p.object_id}-#{try(p, :species)}-#{try(p, :form)}-#{try(p, :shiny?, :isShiny?) ? 1 : 0}"
      out = icon_out(key)
      return out if File.exist?(out)
      ab = if v19? && GameData::Species.respond_to?(:sprite_bitmap_from_pokemon) then GameData::Species.sprite_bitmap_from_pokemon(p)
           else pbLoadPokemonBitmap(p)
           end
      return nil unless ab
      b = ab.respond_to?(:bitmap) ? ab.bitmap : ab
      out = write_icon(key, b, crop: :frame)
      ab.dispose rescue nil
      out
    rescue StandardError
      nil
    end

    # a picture of the game's (from its folder or its archive), as a PNG the app can show
    def icon_file(path, crop: nil)
      return nil if path.nil? || path.to_s.empty?
      key = "#{path}-#{crop}"
      return @icons[key] if @icons.key?(key)
      out = icon_out(key)
      return @icons[key] = out if File.exist?(out)
      b = Bitmap.new(path.to_s)
      @icons[key] = write_icon(key, b, crop: crop)
      b.dispose rescue nil
      @icons[key]
    rescue StandardError
      @icons[key] = nil
    end

    def icon_out(key)
      k = key.to_s.gsub(/[^\w.-]+/, "_")
      k = k[-120..] if k.size > 120
      File.join(menu_dir, "icons", k + ".png")
    end

    def write_icon(key, b, crop: nil)
      out = icon_out(key)
      return out if File.exist?(out)
      w = b.width; h = b.height
      cw, ch = case crop
               when :square then w >= h * 2 ? [h, h] : [w, h]          # icons: two frames side by side
               when :frame then w >= h * 2 ? [h, h] : [w, h]           # sprite strips: the first frame
               when :chara then [w / 4, h / 4]                         # a walking sheet: facing down
               else [w, h]
               end
      if [cw, ch] != [w, h]
        c = Bitmap.new(cw, ch)
        c.blt(0, 0, b, Rect.new(0, 0, cw, ch))
        c.to_file(out)
        c.dispose
      else
        b.to_file(out)
      end
      out
    rescue StandardError
      nil
    end

    # ------------------------------------------------------------- screens' data
    def trainer_info
      t = trainer
      return {} unless t
      secs = (defined?($stats) && try($stats, :play_time)) || (Graphics.frame_count.to_i / [Graphics.frame_rate.to_i, 1].max)
      start = try($PokemonGlobal, :startTime) || (defined?($stats) && try($stats, :start_time))
      dex = try(t, :pokedex)
      seen = dex.respond_to?(:seen_count) ? dex.seen_count : try(t, :pokedexSeen)
      owned = dex.respond_to?(:owned_count) ? dex.owned_count : try(t, :pokedexOwned)
      sprite = if v19? && defined?(::GameData::TrainerType) && t.respond_to?(:trainer_type)
                 tt = t.trainer_type
                 GameData::TrainerType.respond_to?(:player_front_sprite_filename) ? GameData::TrainerType.player_front_sprite_filename(tt) : GameData::TrainerType.front_sprite_filename(tt)
               else
                 pbTrainerSpriteFile(t.trainertype)
               end rescue nil
      {
        "name" => text(t.name), "id" => format("%05d", (try(t, :public_ID, :publicID) || 0).to_i),
        "money" => (t.money rescue 0).to_i,
        "badges" => (try(t, :badge_count, :numbadges) || 0).to_i,
        "time" => secs.to_i,
        "start" => (start ? start.strftime("%b %-d, %Y") : nil),
        "seen" => seen, "owned" => owned,
        "dex" => (try(t, :has_pokedex, :pokedex) ? true : false),
        "sprite" => icon_file(sprite),
        "map" => map_name,
      }
    end

    def map_name
      return "" unless $game_map
      return text($game_map.name) if $game_map.respond_to?(:name)
      return text(pbGetMapNameFromId($game_map.map_id)) if respond_to?(:pbGetMapNameFromId, true)
      return text($data_mapinfos[$game_map.map_id].name) if defined?($data_mapinfos) && $data_mapinfos
      ""
    rescue StandardError
      ""
    end

    def bag_info
      b = bag
      return { "pockets" => [] } unless b
      pockets = b.pockets
      names = if ::PokemonBag.respond_to?(:pocket_names) then ::PokemonBag.pocket_names
              elsif defined?(::Settings) && ::Settings.respond_to?(:bag_pocket_names) then ::Settings.bag_pocket_names
              elsif respond_to?(:pbPocketNames, true) then pbPocketNames
              end rescue nil
      names ||= []
      out = []
      (1...pockets.size).each do |i|
        name = names.size == pockets.size ? names[i] : names[i - 1]
        items = (pockets[i] || []).each_with_index.map do |s, j|
          next nil unless s && s[0]
          use = (ItemHandlers.hasOutHandler(s[0]) || ItemHandlers.hasUseInFieldHandler(s[0])) rescue true
          { "i" => j, "name" => item_name(s[0]), "qty" => s[1].to_i, "icon" => item_icon(s[0]),
            "desc" => item_desc(s[0]), "use" => use ? true : false }
        end.compact
        out << { "i" => i, "name" => text(name || "Pocket #{i}"), "items" => items }
      end
      { "pockets" => out }
    end

    def more_entries
      list = []
      each_menu_entry { |opt, _h, name| list << { "id" => "h:#{opt}", "name" => text(name) } }
      list = classic_entries.map { |id, n| { "id" => id, "name" => n } } if list.empty?
      list
    rescue StandardError
      []
    end

    def pause_state
      party = trainer.party || []
      {
        "trainer" => trainer_info,
        "party" => party.compact.map { |p| pokemon(p, full: true) },
        "bag" => bag_info,
        "more" => more_entries,
        "save" => { "allowed" => !save_disabled? },
      }
    end

    # ------------------------------------------------------------- PC boxes
    def pc_state
      s = @storage
      n = s.maxBoxes.to_i
      @box = @box.clamp(0, [n - 1, 0].max)
      slots = (0...s.maxPokemon(@box).to_i).map { |i| pokemon(s[@box, i], full: true, front: false) }
      {
        "trainer" => trainer_info,
        "party" => (s.party rescue trainer.party).compact.map { |p| pokemon(p, full: true) },
        "boxes" => {
          "count" => n, "current" => @box,
          "names" => (0...n).map { |i| text((s.boxes[i].name rescue "Box #{i + 1}")) },
          "fill" => (0...n).map { |i| (0...s.maxPokemon(i).to_i).count { |j| s[i, j] } },
          "slots" => slots,
        },
      }
    end

    def able?(p); p && !try(p, :egg?, :isEgg?, default: false) && p.hp.to_i > 0; end

    # box -1 is the party
    def pc_move(sb, si, db, di)
      s = @storage
      party = s.party
      src = s[sb, si]
      return unless src
      dst = di < 0 ? nil : (db == -1 ? party[di] : s[db, di])
      if sb == -1 && db != -1
        others = party.each_with_index.reject { |_p, i| i == si }.map(&:first)
        others << dst if dst
        unless others.any? { |p| able?(p) }
          @msg = "That's your last Pokémon able to battle."
          return
        end
      end
      if db == -1 && !dst && sb != -1 && party.compact.size >= 6
        @msg = "Your party is full."
        return
      end
      if dst.nil?
        ok = db == -1 ? s.pbMove(-1, -1, sb, si) : s.pbMove(db, di, sb, si)
        @msg = "There's no room there." unless ok
        party.compact!
      else
        # both places taken: swap them
        heal = defined?(::Settings::HEAL_STORED_POKEMON) ? ::Settings::HEAL_STORED_POKEMON : false
        if db == -1 then party[di] = src else s[db, di] = src end
        if sb == -1 then party[si] = dst else s[sb, si] = dst end
        (src.heal if heal && db != -1) rescue nil
        (dst.heal if heal && sb != -1) rescue nil
      end
      s.currentBox = @box rescue nil
    end

    # ------------------------------------------------------------- RPG Maker XP
    def rmxp_state
      actors = $game_party.actors.map { |a| rmxp_actor(a) }
      items = []
      items << { "i" => 0, "name" => "Items", "items" => rmxp_list($data_items, :item_number) }
      items << { "i" => 1, "name" => "Weapons", "items" => rmxp_list($data_weapons, :weapon_number) }
      items << { "i" => 2, "name" => "Armour", "items" => rmxp_list($data_armors, :armor_number) }
      secs = Graphics.frame_count.to_i / [Graphics.frame_rate.to_i, 1].max
      {
        "trainer" => { "name" => text(($game_party.actors[0].name rescue "")), "money" => $game_party.gold.to_i,
                       "time" => secs.to_i, "steps" => ($game_party.steps rescue 0).to_i,
                       "map" => map_name },
        "actors" => actors,
        "bag" => { "pockets" => items },
        "more" => [
          { "id" => "item", "name" => "Items" }, { "id" => "skill", "name" => "Skills" },
          { "id" => "equip", "name" => "Equipment" }, { "id" => "status", "name" => "Status" },
          { "id" => "save", "name" => "Save" }, { "id" => "end", "name" => "End game" },
        ],
        "save" => { "allowed" => !save_disabled? },
      }
    end

    def rmxp_list(data, counter)
      return [] unless data
      out = []
      data.each_with_index do |d, id|
        next unless d
        n = ($game_party.send(counter, id) rescue 0).to_i
        next if n <= 0
        out << { "i" => id, "name" => text(d.name), "qty" => n, "desc" => text(d.description),
                 "icon" => rmxp_pic("Graphics/Icons/#{d.icon_name}"), "use" => false }
      end
      out
    end

    def rmxp_pic(path, crop: nil)
      return nil if path.end_with?("/")
      icon_file(path, crop: crop)
    end

    def rmxp_actor(a)
      cls = ($data_classes[a.class_id].name rescue "")
      equips = [[a.weapon_id, $data_weapons], [a.armor1_id, $data_armors], [a.armor2_id, $data_armors],
                [a.armor3_id, $data_armors], [a.armor4_id, $data_armors]].map do |id, data|
        d = id.to_i > 0 ? data[id] : nil
        d ? { "name" => text(d.name), "icon" => rmxp_pic("Graphics/Icons/#{d.icon_name}") } : nil
      end
      {
        "name" => text(a.name), "cls" => text(cls), "level" => a.level.to_i,
        "hp" => a.hp.to_i, "maxhp" => a.maxhp.to_i, "sp" => a.sp.to_i, "maxsp" => a.maxsp.to_i,
        "exp" => a.exp.to_i, "next" => (a.next_rest_exp_s rescue "").to_s,
        "states" => (a.states.map { |s| text($data_states[s].name) } rescue []),
        "stats" => [a.atk, a.pdef, a.mdef, a.str, a.dex, a.agi, a.int].map(&:to_i),
        "equips" => equips,
        "skills" => (a.skills.map { |s| { "name" => text($data_skills[s].name), "sp" => $data_skills[s].sp_cost.to_i } } rescue []),
        "icon" => rmxp_pic("Graphics/Characters/#{a.character_name}", crop: :chara),
        "front" => rmxp_pic("Graphics/Battlers/#{a.battler_name}"),
      }
    end

    def rmxp_go(what, actor)
      @next_scene = case what
                    when "item" then Scene_Item.new
                    when "skill" then Scene_Skill.new(actor)
                    when "equip" then Scene_Equip.new(actor)
                    when "status" then Scene_Status.new(actor)
                    when "save" then Scene_Save.new
                    when "end" then Scene_End.new
                    end
      @close_after = -> {} if @next_scene
    end

    # ------------------------------------------------------------- JSON
    def json(o)
      case o
      when Hash then "{" + o.map { |k, v| "#{json(k.to_s)}:#{json(v)}" }.join(",") + "}"
      when Array then "[" + o.map { |v| json(v) }.join(",") + "]"
      when String
        s = text(o)
        '"' + s.gsub(/[\\"\u0000-\u001f]/) { |c| c == "\\" ? "\\\\" : c == '"' ? '\\"' : format("\\u%04x", c.ord) } + '"'
      when Symbol then json(o.to_s)
      when Integer then o.to_s
      when Float then o.finite? ? o.round(3).to_s : "0"
      when true then "true"
      when false then "false"
      when nil then "null"
      else json(o.to_s)
      end
    end
  end
end

# Hooks go in once the game's scripts are all loaded (its first map frame).
Yami.once_when(-> { $scene && $scene.class.name.to_s =~ /Scene_Map|Scene_Menu/ }) { Yami::Menus.install }
