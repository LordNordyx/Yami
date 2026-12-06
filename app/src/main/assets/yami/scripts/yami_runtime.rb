# =============================================================================
#  Yami runtime layer — loaded by mkxp-z (preloadScript) before game scripts.
#
#  * Map data streaming   : map files read into RAM on a background thread;
#                           transfers decode from memory instead of storage
#  * Optimized maps       : per-map compact tilesets built by yami_optimizer.rb
#  * Speed-up             : frame-rate / frame-skip / hybrid turbo (F10)
#  * Widescreen           : full or panoramic, for RMXP and Pokémon Essentials
#  * Save redirection     : SaveN.rxdata written to Yami's per-game folder
#  * Graphics warm-up     : tilesets/characters pulled into the OS page cache
#
#  Developer API:
#    Graphics.yami_disable_turbo!   (Graphics.kirin_disable_turbo! is accepted too)
#    Yami.version, Yami.turbo?, Yami.widescreen
#    System.invalidate_optimized_maps
# =============================================================================

# Output goes to a file on Android (not a tty), where Ruby buffers it; flush
# every line so the engine log is current even if the game hangs.
# NOTE: never use print/p here — in RGSS those open a message box.
$stdout.sync = true rescue nil
$stderr.sync = true rescue nil
STDOUT.sync = true rescue nil
STDERR.sync = true rescue nil
$yami_t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
(STDERR.write("[yami] preload start (#{RUBY_VERSION}, cwd #{Dir.pwd})\n") rescue nil)

module Yami
  VERSION = "0.1.0"
  CFG = {}

  begin
    path = ENV["YAMI_CFG"]
    if path && File.exist?(path)
      File.foreach(path) do |line|
        k, v = line.chomp.split("=", 2)
        CFG[k] = v if k && v
      end
    end
  rescue StandardError
  end

  module_function

  def version; VERSION; end
  def cfg(k, d = nil); CFG.fetch(k, d); end
  def flag(k); CFG[k] == "true"; end
  def num(k, d); (v = CFG[k]) ? v.to_f : d; end
  def game_dir; @game_dir ||= Dir.pwd; end
  def rgss; defined?(RGSS_VERSION) ? RGSS_VERSION.to_i : ($RGSS_VERSION || 1).to_i; end

  def norm(path)
    p = path.to_s.tr("\\", "/").sub(%r{\A\./}, "")
    p.downcase
  end

  def log(msg)
    t = Process.clock_gettime(Process::CLOCK_MONOTONIC) - $yami_t0
    STDERR.write(format("[yami %6.2fs] %s\n", t, msg)) rescue nil
  end

  LOGGED_ONCE = {}
  def log_once(key, msg)
    return if LOGGED_ONCE[key]
    LOGGED_ONCE[key] = true
    log(msg)
  end

  # The game wants to start again (it launched its own Game.exe): the player
  # relaunches it once this run exits.
  def request_restart
    f = cfg("restart_file")
    IO.write(f, "1") if f && !f.empty?
  rescue StandardError
  end

  # Tiny status channel to the Android overlay (turbo state etc.).
  def status(key, value)
    @status ||= {}
    return if @status[key] == value
    @status[key] = value
    f = cfg("status_file")
    return unless f
    # IO.write, not File.*: Yami's own file must not go through the game's
    # Windows file layer (whose caches every game write updates)
    IO.write(f, @status.map { |k, v| "#{k}=#{v}\n" }.join)
  rescue StandardError
  end

  # --------------------------------------------------------------- frame hooks
  @tick_hooks = []
  @once_hooks = []
  @frame_no = 0
  @hook_fails = {}.compare_by_identity
  @hook_errors = []
  @hooks_off = []

  def on_tick(&b); @tick_hooks << b; end
  def once_pending; @once_hooks.size; end
  def once_when(cond, &b); @once_hooks << [cond, b]; end

  def frame_no; @frame_no; end

  # A failing hook must not cost every frame (an exception and a log line
  # per frame is a stutter of its own): each distinct error is logged once,
  # and a hook failing 100 frames in a row is switched off.
  def tick_hook_failed(h, e)
    n = (@hook_fails[h] = @hook_fails.fetch(h, 0) + 1)
    key = "#{e.class}: #{e.message}"
    unless @hook_errors.include?(key)
      @hook_errors << key
      where = (e.backtrace || []).find { |l| l.include?("yami_") } || (e.backtrace || [])[0]
      log("tick hook: #{key} (#{where})")
    end
    return if n < 100
    @hooks_off << h
    @hook_fails.delete(h)
    log("tick hook switched off after 100 failures in a row: #{key}")
  end

  def tick
    @frame_no += 1
    @key_snap = nil # new frame: read the keyboard afresh
    @tick_hooks.each do |h|
      h.call
      @hook_fails.delete(h) if @hook_fails.key?(h)
    rescue StandardError => e
      tick_hook_failed(h, e)
    end
    unless @hooks_off.empty?
      @tick_hooks.reject! { |h| @hooks_off.include?(h) }
      @hooks_off.clear
    end
    run_once
  end

  # Runs pending one-shot hooks whose condition now holds. Called every frame,
  # and from object creation (games build their title screen before the first
  # Graphics.update).
  def run_once
    return if @once_hooks.empty? || @running_once
    begin
      @running_once = true
      ready = @once_hooks.select { |cond, _| (cond.call rescue false) }
      # Remove before running: a hook can never run twice, even if its body
      # creates objects that call back into run_once.
      @once_hooks -= ready
      ready.each do |_, b|
        begin
          b.call
        rescue StandardError => e
          log("once hook: #{e.class}: #{e.message}")
        end
      end
    ensure
      @running_once = false
    end
  end

  # Keyboard state, one byte per SDL scancode (String), or an Array from
  # raw_key_states on engines without the live accessor. Live state works even
  # when the game replaces Input.update (older Essentials polls Windows'
  # GetAsyncKeyState for every key, every frame). One snapshot per frame —
  # refreshed at each Graphics.update and after 4 ms for code that polls in a
  # loop without drawing — instead of a fresh 512-byte String per key query.
  @key_snap = nil
  @key_snap_t = 0.0
  def key_states
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    if @key_snap.nil? || now - @key_snap_t > 0.004
      live = (Input.yami_live_key_states rescue nil)
      @key_snap = live.is_a?(String) ? live : ((Input.raw_key_states rescue nil) || [])
      @key_snap_t = now
    end
    @key_snap
  end

  def key_states_stale!; @key_snap = nil; end

  def key_down?(scancode)
    st = key_states
    st.is_a?(String) ? st.getbyte(scancode).to_i != 0 : !!st[scancode]
  rescue StandardError
    false
  end
end

# Frame profile for the session log: what a long frame was spent on.
module Yami
  module Prof
    @acc = Hash.new(0.0)
    @cnt = Hash.new(0)
    @draw = 0.0
    class << self
      attr_reader :acc, :cnt
      attr_accessor :draw
      def measure(key)
        t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        yield
      ensure
        @acc[key] += Process.clock_gettime(Process::CLOCK_MONOTONIC) - t
        @cnt[key] += 1
      end
      def reset; @acc.clear; @cnt.clear; end
    end
  end
end

class << Graphics
  alias_method :yami_update, :update
  def update(*args)
    return if defined?(Yami::Intro) && Yami::Intro.intercept_update
    Yami::Recorder.on_update(true) if defined?(Yami::Recorder) && Yami::Recorder.on
    Yami.tick
    t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    r = yami_update(*args)
    Yami::Prof.draw = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t
    r
  end
end

# =============================================================================
#  Map data streaming (RAM cache)
# =============================================================================
module Yami
  module MapCache
    @bytes = {}
    @lock = Mutex.new
    @enabled = Yami.flag("map_cache")

    module_function

    def start
      return unless @enabled
      list = File.join(Yami.game_dir, ".yami/maps.txt")
      return unless File.exist?(list)
      budget = (Yami.num("map_cache_mb", 192) * 1024 * 1024).to_i
      entries = File.readlines(list).map { |l| l.chomp.split("\t") }.select { |e| e.size >= 2 }
      @thread = Thread.new do
        used = 0
        entries.each do |rel, size|
          size = size.to_i
          break if used + size > budget
          begin
            data = File.binread(File.join(Yami.game_dir, rel))
            @lock.synchronize { @bytes[Yami.norm(rel)] = data }
            used += data.bytesize
          rescue StandardError
          end
          Thread.pass
        end
        Yami.log("map cache: #{@bytes.size} maps, #{used / 1024} KiB")
      end
      @thread.priority = -2 rescue nil
    end

    def fetch(key)
      return nil unless @enabled
      @lock.synchronize { @bytes[key] }
    end

    def clear
      @lock.synchronize { @bytes.clear }
    end
  end

  # ===========================================================================
  #  Optimized maps (output of yami_optimizer.rb)
  # ===========================================================================
  module OptMaps
    @enabled = Yami.flag("optimized_maps")
    @maps = {}
    @variants = []
    @tilesets_ok = false

    module_function

    def dir; File.join(Yami.game_dir, ".yami/opt"); end
    def enabled?; @enabled && !@maps.empty?; end

    def stat_sig(path)
      st = File.stat(path)
      "#{st.size}:#{st.mtime.to_i}"
    rescue StandardError
      nil
    end

    def load_manifest
      return unless @enabled
      manifest = File.join(dir, "maps.txt")
      return unless File.exist?(manifest)
      lines = File.readlines(manifest).map(&:chomp)
      header = lines.shift.to_s.split("\t")   # tilesets_sig
      tilesets_src = Dir.glob(File.join(Yami.game_dir, "Data", "*")).find { |f| File.basename(f).downcase == "tilesets.rxdata" }
      @tilesets_ok = tilesets_src && stat_sig(tilesets_src) == header[1]
      unless @tilesets_ok
        Yami.log("optimized maps stale (Tilesets changed) — using originals")
        return
      end
      lines.each do |l|
        name, sig = l.split("\t")
        next unless name
        @maps["data/#{name.downcase}"] = [File.join(dir, "Data", name), sig, File.join(Yami.game_dir, "Data", name)]
      end
      vfile = File.join(dir, "variants.rxdata")
      @variants = File.exist?(vfile) ? Marshal.load(File.binread(vfile)) : []
      Yami.log("optimized maps: #{@maps.size} maps, #{@variants.size} tileset variants")
    rescue StandardError => e
      Yami.log("optimized maps disabled: #{e.message}")
      @maps.clear
    end

    # Original map changed since optimization? Then fall back to it.
    def lookup(key)
      e = @maps[key]
      return nil unless e
      opt, sig, src = e
      return nil unless File.exist?(opt)
      return nil if File.exist?(src) && stat_sig(src) != sig
      opt
    end

    def patch_tilesets(arr)
      return arr unless enabled? && arr.is_a?(Array)
      @variants.each { |id, ts| arr[id] = ts }
      arr
    end

    def invalidate!
      return unless File.directory?(dir)
      File.rename(dir, dir + ".disabled-#{Time.now.to_i}")
      @maps.clear
    rescue StandardError
    end
  end
end

alias yami_load_data load_data
def load_data(path, *rest)
  Yami::Prof.measure(:load_data) { yami_load_data_inner(path, *rest) }
end

def yami_load_data_inner(path, *rest)
  return yami_load_data(path, *rest) if !path.is_a?(String) || rest.first == true
  key = Yami.norm(path)
  if Yami::OptMaps.enabled? && (opt = Yami::OptMaps.lookup(key))
    begin
      return Marshal.load(File.binread(opt))
    rescue StandardError => e
      Yami.log("optimized map #{key} unreadable (#{e.message}); using original")
    end
  end
  if (bytes = Yami::MapCache.fetch(key))
    return Marshal.load(bytes)
  end
  obj = yami_load_data(path, *rest)
  obj = Yami::OptMaps.patch_tilesets(obj) if key == "data/tilesets.rxdata"
  obj
end

module System
  def self.invalidate_optimized_maps
    Yami::OptMaps.invalidate!
  end
end

# =============================================================================
#  Speed-up (turbo)
# =============================================================================
module Yami
  module Turbo
    @mode = Yami.cfg("turbo_mode", "framerate")
    @speed = [[Yami.num("turbo_speed", 3).to_i, 2].max, 10].min
    @toggle = Yami.flag("turbo_toggle")
    @scancode = Yami.num("turbo_scancode", 67).to_i
    @active = false
    @disabled = false
    @was_down = false
    @base_rate = nil
    @base_skip = nil

    class << self
      attr_reader :active
      attr_accessor :base_rate

      def disable!
        set(false)
        @disabled = true
        Yami.status("turbo_disabled", 1)
      end

      def poll
        return if @disabled
        down = Yami.key_down?(@scancode)
        if @toggle
          set(!@active) if down && !@was_down
        else
          set(down) if down != @active
        end
        @was_down = down
      end

      def set(on)
        return if on == @active
        if on
          @base_rate = Graphics.frame_rate
          @base_skip = (Graphics.frameskip rescue nil)
          # every mode targets a higher logic rate; skip modes also drop draws
          apply_rate(@base_rate * @speed)
          (Graphics.frameskip = true rescue nil) unless @mode == "framerate"
        else
          apply_rate(@base_rate) if @base_rate
          (Graphics.frameskip = (@base_skip ? true : false) rescue nil) unless @mode == "framerate"
        end
        @active = on
        Yami.status("turbo", on ? 1 : 0)
      end

      def apply_rate(r)
        Graphics.yami_set_frame_rate(r.to_i.clamp(10, 600))
      end
    end
  end

  def self.turbo?; Turbo.active; end
end

class << Graphics
  alias_method :yami_set_frame_rate, :frame_rate=
  # Games that change the frame rate while turbo is on keep their new base rate.
  # "60 FPS" setting (like Kirin's): games asking for less run at 60 (RPG
  # Maker XP's 40). Essentials scales movement by Graphics.frame_rate, so it
  # walks at the right speed and looks smoother; animations counted in frames
  # play faster.
  def frame_rate=(v)
    Yami::Pace.requested = v.to_i if v.to_i > 0 && defined?(Yami::Pace)
    v = 60 if Yami.flag("force_60") && v.to_i < 60
    if Yami::Turbo.active
      Yami::Turbo.base_rate = v
      return yami_set_frame_rate(v * (Yami.num("turbo_speed", 3).to_i.clamp(2, 10)))
    end
    yami_set_frame_rate(v)
  end

  def yami_disable_turbo!; Yami::Turbo.disable!; end
  if Yami.flag("force_60")
    Graphics.frame_rate = 60
    Yami.log("frame rate: forced to 60 fps")
  end
  def kirin_disable_turbo!; Yami::Turbo.disable!; end
end

Yami.on_tick { Yami::Turbo.poll }

# Real engine FPS for the Android info overlay, about once per second.
module Yami
  @fps_frames = 0
  @fps_t = nil
  # Frame-time monitor for the session log: every 10 s, how many frames ran
  # long (over 1.5x the frame time), the worst one, and how many of them had
  # a Ruby GC run in them.
  @hitch = { n: 0, gc: 0, worst: 0.0, frames: 0, t: nil }
  def self.hitch_tick(now)
    h = @hitch
    gc = GC.count
    if @last_frame_t
      dt = now - @last_frame_t
      target = 1.0 / [Graphics.frame_rate.to_i, 1].max
      h[:frames] += 1
      @sec_worst = dt if dt > (@sec_worst || 0)
      if dt > target * 1.5
        h[:n] += 1
        h[:gc] += 1 if gc != @last_gc
        h[:worst] = dt if dt > h[:worst]
        # breakdown of the long frame (at most one line a second)
        if !@last_detail || now - @last_detail >= 1.0
          @last_detail = now
          draw = Prof.draw.to_f
          parts = Prof.acc.sort_by { |_, v| -v }.map { |k, v| format("%s %.0f ms x%d", k, v * 1000, Prof.cnt[k]) }
          log(format("long frame %.0f ms: game %.0f ms, draw+wait %.0f ms%s%s", dt * 1000, (dt - draw) * 1000,
                     draw * 1000, gc != @last_gc ? ", GC" : "", parts.empty? ? "" : " | " + parts.join(", ")))
        end
      end
    end
    @last_frame_t = now
    @last_gc = gc
    Prof.reset
    h[:t] ||= now
    return if now - h[:t] < 10
    log(format("frames: %d long of %d (%d with GC), worst %.0f ms", h[:n], h[:frames], h[:gc], h[:worst] * 1000)) if h[:frames] > 0
    h[:n] = h[:gc] = h[:frames] = 0
    h[:worst] = 0.0
    h[:t] = now
  end

  def self.fps_tick
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    hitch_tick(now) rescue nil
    @fps_t ||= now
    @fps_frames += 1
    return if now - @fps_t < 1.0
    status("fps", (@fps_frames / (now - @fps_t)).round)
    status("worst", ((@sec_worst || 0) * 1000).round)
    @sec_worst = 0
    # the game's own logic rate (not turbo): the app matches the display to it
    status("rate", (Turbo.active && Turbo.base_rate) || Graphics.frame_rate)
    @fps_frames = 0
    @fps_t = now
  end
end
Yami.on_tick { Yami.fps_tick }

# Progress trace for the engine log: first frame, scene changes, a heartbeat.
module Yami
  @frames = 0
  @last_scene = nil
  @last_beat = 0
  def self.trace_tick
    @frames += 1
    log("first Graphics.update — game scripts are running") if @frames == 1
    sc = ($scene.class.name rescue nil)
    if sc != @last_scene
      log("scene: #{sc}")
      @last_scene = sc
    end
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    if now - @last_beat >= 10
      @last_beat = now
      rss = (File.read("/proc/self/status")[/VmRSS:\s+(\d+)/, 1].to_i / 1024 rescue 0)
      log("alive: frame #{@frames}, #{Graphics.width}x#{Graphics.height}, scene #{sc}#{rss > 0 ? ", memory #{rss} MB" : ""}")
    end
  end
end
Yami.on_tick { Yami.trace_tick }

# =============================================================================
#  Save redirection for classic RMXP save files (SaveN.rxdata in game folder)
# =============================================================================
module Yami
  module Saves
    PATTERN = /\A(?:\.\/)?save\d*\.(?:rxdata|rvdata2?)\z/i
    @dir = Yami.cfg("save_dir")
    @on = Yami.flag("redirect_saves") && @dir && !@dir.empty?

    module_function

    # Returns the redirected path, or the original when not a save file.
    def redirect(path, writing = false)
      return path unless @on && path.is_a?(String)
      p = path.tr("\\", "/")
      return path unless p =~ PATTERN
      target = File.join(@dir, File.basename(p))
      return target if writing || raw_exist?(target)
      raw_exist?(path) ? path : target   # legacy save in game folder still loads
    end

    # Bypasses our own File.exist? hook.
    def raw_exist?(p)
      File.respond_to?(:yami_exist?) ? File.yami_exist?(p) : File.exist?(p)
    end

    def on?; @on; end
  end
end

if Yami::Saves.on?
  class << File
    alias_method :yami_open, :open
    def open(path, *args, **kw, &b)
      mode = args.first.to_s
      writing = mode.include?("w") || mode.include?("a") || mode.include?("+")
      yami_open(Yami::Saves.redirect(path, writing), *args, **kw, &b)
    end
    %i[exist? file? mtime size delete unlink].each do |m|
      next unless method_defined?(m) || respond_to?(m)
      alias_method :"yami_#{m}", m
      define_method(m) do |*a|
        a[0] = Yami::Saves.redirect(a[0]) if a[0].is_a?(String)
        send(:"yami_#{m}", *a)
      end
    end
  end
  class << FileTest
    alias_method :yami_exist?, :exist?
    def exist?(p); yami_exist?(Yami::Saves.redirect(p)); end
  end
  alias yami_save_data save_data
  def save_data(obj, path); yami_save_data(obj, Yami::Saves.redirect(path, true)); end
end

# Native entry points, saved before any game script can replace them.
module Yami
  # A screenshot as the game sees its screen: in panoramic, only its own
  # (centred) area, at its own size — games draw it back in their coordinates.
  def self.snap_ui(bmp)
    return bmp unless defined?(Yami::Wide) && Yami::Wide.panoramic? && bmp.is_a?(Bitmap)
    # a transition snapshots the screen to animate it away: all of it
    return bmp if Yami::Wide.map_caller?
    m = Yami::Wide.margin
    bw, bh = Yami::Wide.base
    return bmp unless m > 0 && bw && bmp.width > bw
    out = Bitmap.new(bw, bh)
    out.blt(0, 0, bmp, Rect.new(m, 0, bw, bh))
    bmp.dispose
    out
  rescue StandardError
    bmp
  end
end

class << Graphics
  alias_method :yami_native_resize, :resize_screen
  alias_method :yami_native_width, :width
  alias_method :yami_native_height, :height
  alias_method :yami_native_snap, :snap_to_bitmap if method_defined?(:snap_to_bitmap)
end

# =============================================================================
#  Older Pokémon Essentials (v13-v17) screen system
#
#  Its Sprite_Resizer adds a decorative border (BORDERWIDTH/BORDERHEIGHT around
#  the game, e.g. 640x480 -> 800x600), scales every Sprite/Viewport/Plane by a
#  window-size factor and replaces Graphics.snap_to_bitmap with a Windows DLL
#  screenshot. None of that makes sense on a phone: the game ends up drawn in
#  a corner of a bigger screen with the background repeating around it.
#  Yami pins it to factor 1, no border, and the real screen size.
# =============================================================================
module Yami
  module OldEss
    @active = false
    module_function

    def active?; @active; end

    def resizer?
      Object.private_method_defined?(:pbSetResizeFactor) || Object.method_defined?(:pbSetResizeFactor)
    end

    def const_or(name, d)
      Object.const_defined?(name) ? Object.const_get(name).to_i : d
    end

    def set_const(name, v, owner = Object)
      old = $VERBOSE
      return unless owner.const_defined?(name, false)
      $VERBOSE = nil
      owner.send(:remove_const, name)
      owner.const_set(name, v)
    ensure
      $VERBOSE = old
    end

    # The game's design resolution, before any border, from whichever
    # constants its Essentials generation uses: v19+ Settings::SCREEN_*,
    # v18 top-level SCREEN_* (e.g. Pokémon Myth: 512x384), v15-17
    # DEFAULTSCREEN*. nil if none (not Essentials).
    def design_size
      st = (::Settings if Object.const_defined?(:Settings) && ::Settings.is_a?(Module))
      if st && st.const_defined?(:SCREEN_WIDTH) && st.const_defined?(:SCREEN_HEIGHT)
        return [st::SCREEN_WIDTH.to_i, st::SCREEN_HEIGHT.to_i]
      end
      return [SCREEN_WIDTH.to_i, SCREEN_HEIGHT.to_i] if Object.const_defined?(:SCREEN_WIDTH) && Object.const_defined?(:SCREEN_HEIGHT)
      if Object.const_defined?(:DEFAULTSCREENWIDTH) && Object.const_defined?(:DEFAULTSCREENHEIGHT)
        return [DEFAULTSCREENWIDTH.to_i, DEFAULTSCREENHEIGHT.to_i]
      end
      nil
    rescue StandardError
      nil
    end

    # Remembered the first time it is known (before anything overwrites it).
    def base
      @base ||= design_size
    end

    BORDER_CONSTS = %i[BORDERWIDTH BORDERHEIGHT BORDER_WIDTH BORDER_HEIGHT]

    # Makes the engine screen exactly the game's size (widened if enabled).
    def fit
      w, h = base
      tw, th = defined?(Yami::Wide) ? Yami::Wide.target(w, h) : [w, h]
      Yami::Wide.base = [w, h] if defined?(Yami::Wide) && Yami::Wide.on?
      Graphics.yami_native_resize(tw, th)
      [tw, th]
    end

    def apply
      return if @active || !resizer?
      @active = true
      w, h = base
      BORDER_CONSTS.each { |c| set_const(c, 0) }
      $ResizeOffsetX = 0
      $ResizeOffsetY = 0

      Object.class_eval do
        def pbSetResizeFactor(_factor = 1, norecalc = false)
          $ResizeOffsetX = 0
          $ResizeOffsetY = 0
          if respond_to?(:pbSetResizeFactor2, true)
            begin
              pbSetResizeFactor2(1.0, norecalc) # rescales existing sprites back to 1x
            rescue StandardError => e
              Yami.log("pbSetResizeFactor2: #{e.class}: #{e.message}")
            end
          end
          $ResizeFactor = 1.0
          $ResizeFactorMul = 100
          Yami::OldEss.fit
        end
        def pbConfigureFullScreen(*); pbSetResizeFactor(1); end
        def pbConfigureWindowedScreen(*); pbSetResizeFactor(1); end
        private :pbSetResizeFactor, :pbConfigureFullScreen, :pbConfigureWindowedScreen
      end

      # The border option draws a frame picture over the edges; turn it off.
      if defined?(PokemonSystem) && PokemonSystem.method_defined?(:border)
        PokemonSystem.class_eval { def border; 0; end }
      end
      ($ResizeBorder.visible = false) rescue nil

      # Its screenshot needs rubyscreen.dll; use the engine's.
      if Graphics.respond_to?(:yami_native_snap)
        loc = (Graphics.method(:snap_to_bitmap).source_location rescue nil)
        if loc
          Graphics.define_singleton_method(:snap_to_bitmap) { |*a| Yami.snap_ui(yami_native_snap(*a)) }
        end
      end

      tw, th = fit
      # Sprite_Resizer keeps the size in class variables; keep them in step.
      gw = defined?(Yami::Wide) && Yami::Wide.panoramic? ? w : tw
      %i[@@width @@height].zip([gw, th]).each do |cv, v|
        Graphics.class_variable_set(cv, v) if Graphics.class_variable_defined?(cv)
      end
      set_const(:DEFAULTSCREENWIDTH, gw)
      pbSetResizeFactor(1) rescue nil
      Yami::Wide.claim! if defined?(Yami::Wide)
      Yami.log("older Essentials screen: #{w}x#{h} -> #{tw}x#{th}, border off, factor 1")
    end
  end
end
module Yami
  module OldEss
    module_function

    # Any game with Essentials' border system, whatever its functions are
    # called (versions and fan edits differ).
    def border_game?
      return false unless base
      BORDER_CONSTS.any? { |c| Object.const_defined?(c) } || resizer? || !$ResizeOffsetX.nil?
    end

    # Undo the border and the window factor. Idempotent; cheap.
    def neutralize!
      $ResizeOffsetX = 0
      $ResizeOffsetY = 0
      if $ResizeFactor && $ResizeFactor != 1.0
        $ResizeFactor = 1.0
        $ResizeFactorMul = 100
        begin
          pbRefreshResizeFactor if respond_to?(:pbRefreshResizeFactor, true)
        rescue StandardError => e
          Yami.log("pbRefreshResizeFactor: #{e.class}: #{e.message}")
        end
      end
      BORDER_CONSTS.each do |c|
        set_const(c, 0) if Object.const_defined?(c) && Object.const_get(c) != 0
      end
      if defined?(PokemonSystem) && PokemonSystem.method_defined?(:border) &&
         PokemonSystem.instance_method(:border).source_location.to_a[0].to_s !~ /yami_/
        PokemonSystem.class_eval { def border; 0; end }
      end
      ($ResizeBorder.visible = false) if $ResizeBorder.respond_to?(:visible=) && $ResizeBorder.visible rescue nil
      # Its fade-to-black viewport is a fixed 640x480: make it cover the display.
      size = [Graphics.yami_native_width, Graphics.yami_native_height]
      if @fade_size != size && Graphics.class_variable_defined?(:@@fadeoutvp)
        vp = Graphics.class_variable_get(:@@fadeoutvp)
        if vp.respond_to?(:yami_vp_set_rect) && !(vp.disposed? rescue false)
          vp.yami_vp_set_rect(Rect.new(0, 0, *size))
          vp.instance_variable_set(:@yami_last, nil)
          Yami::Wide::Layers.unclip(vp) if defined?(Yami::Wide::Layers)
        end
        @fade_size = size
      end
      if Graphics.respond_to?(:yami_native_snap)
        loc = (Graphics.method(:snap_to_bitmap).source_location rescue nil)
        if loc && loc[0].to_s !~ /yami_/
          Graphics.define_singleton_method(:snap_to_bitmap) { |*a| Yami.snap_ui(yami_native_snap(*a)) }
        end
      end
    end

    def expected_size
      w, h = base
      defined?(Yami::Wide) ? Yami::Wide.target(w, h) : [w, h]
    end

    def tick
      return unless border_game?
      unless @logged
        @logged = true
        Yami.log("older Essentials border system: base #{base.inspect}, resizer=#{resizer?}, " \
                 "offsets=#{$ResizeOffsetX.inspect}/#{$ResizeOffsetY.inspect}, factor=#{$ResizeFactor.inspect}")
      end
      neutralize!
      apply unless active?
      fit if [Graphics.yami_native_width, Graphics.yami_native_height] != expected_size
      pin_size!
    end

    # Sprite_Resizer keeps the screen size in Graphics' @@width/@@height and
    # its resize_screen overwrites them with whatever it is asked for (Myth:
    # the bordered 800x600). Code that reads them directly must see the size
    # the game is laid out in: its own (panoramic) or the full one (full/off).
    def pin_size!
      w, h = base
      if defined?(Yami::Wide) && Yami::Wide.on? && !Yami::Wide.panoramic?
        w, h = Graphics.yami_native_width, Graphics.yami_native_height
      end
      [[:@@width, w], [:@@height, h]].each do |cv, v|
        Graphics.class_variable_set(cv, v) if Graphics.class_variable_defined?(cv) && Graphics.class_variable_get(cv) != v
      end
    end
  end
end

# Every screen-size request ends here — including the game's own alias of
# resize_screen (Sprite_Resizer's "oldresizescreen"), taken after this runs.
class << Graphics
  def resize_screen(w, h)
    req = [w, h]
    w = w.to_i; h = h.to_i # older Essentials passes floats (size * factor)
    if Yami::OldEss.border_game?
      Yami::OldEss.neutralize!
      w, h = Yami::OldEss.base # never the bordered/scaled size
    end
    if defined?(Yami::Wide) && Yami::Wide.on?
      Yami::Wide.base = [w, h]
      w, h = Yami::Wide.target(w, h)
    end
    if (@yami_resize_logs = (@yami_resize_logs || 0) + 1) <= 12
      from = caller.find { |c| c !~ /yami_/ }.to_s.sub(/:in .*/, "")
      Yami.log("screen: #{req.join('x')} requested by #{from.empty? ? 'Yami' : from} -> #{w}x#{h}")
    end
    yami_native_resize(w, h)
  end
end

# Essentials draws frames while its scripts are still loading, so keep checking.
Yami.on_tick { Yami::OldEss.tick }

# --- native map renderer -----------------------------------------------------
# Essentials draws maps with a Ruby tilemap (CustomTilemap): many sprites
# rebuilt in Ruby as the map scrolls (stutter). The engine's own Tilemap draws
# the same map on the GPU — Kirin's "native map renderer". On by default;
# "GPU map renderer" in the settings (native_tilemap=false) turns it off.
module Yami::NativeTilemap
  # Tilesets taller than this are never handed to the GPU tilemap: the engine
  # takes its oversized-image path for them, which draws blank/black tiles on
  # Android (Pokémon Myth: 256x26000). Kirin's "Optimize maps" fixes the same
  # thing on disk; here each map gets, in memory, a compact tileset of just the
  # tile rows it uses and a remapped copy of its data for drawing only.
  COMPACT_ABOVE = 4096
  WATCH = {}.compare_by_identity   # map_data Table -> renderer (runtime edits)

  # Runtime map edits mirrored into the drawn copy. A captured original, not
  # prepend: a game script aliasing Table#[]= afterwards would otherwise
  # recurse forever (prepend + alias).
  def self.hook_table_edits
    return if ::Table.instance_variable_get(:@yami_edits)
    ::Table.instance_variable_set(:@yami_edits, true)
    orig = ::Table.instance_method(:[]=)
    ::Table.send(:define_method, :[]=) do |*a|
      r = orig.bind_call(self, *a)
      if !WATCH.empty? && (tm = WATCH[self])
        tm.yami_tile_set(a) rescue nil
      end
      r
    end
  end

  module Compact
    def tileset=(v); @yami_ts = v; yami_sync; end
    def tileset; @yami_ts; end
    def map_data=(v)
      WATCH.delete(@yami_md) if @yami_md
      @yami_md = v
      yami_sync
    end
    def map_data; @yami_md; end
    def priorities=(v); @yami_pr = v; yami_sync; end
    def priorities; @yami_pr; end

    def dispose
      WATCH.delete(@yami_md) if @yami_md
      yami_drop_compact
      super
    end

    def yami_compact?; !!@yami_cts; end

    # Runtime change to the map's own data: mirror it into the drawn copy.
    def yami_tile_set(args)
      return unless @yami_cmd && args.size == @yami_md_dims
      v = args[-1]
      if v >= 384 && !@yami_rows.key?((v - 384) >> 3)
        @yami_key = nil
        return yami_sync     # a tile row this map didn't use yet
      end
      @yami_cmd[*args[0..-2]] = yami_map_id(v)
    end

    private

    def yami_map_id(id)
      return id if id < 384
      384 + (@yami_rows[(id - 384) >> 3] << 3) + ((id - 384) & 7)
    end

    def yami_raw(m, v)
      ::Tilemap.instance_method(m).bind(self).call(v)
    end

    def yami_huge?(ts)
      ts && !(ts.disposed? rescue true) && ts.height > COMPACT_ABOVE
    end

    def yami_drop_compact
      @yami_cts.dispose if @yami_cts && !(@yami_cts.disposed? rescue true)
      @yami_cts = @yami_cmd = @yami_rows = @yami_key = nil
    end

    def yami_sync
      ts, md, pr = @yami_ts, @yami_md, @yami_pr
      if yami_huge?(ts)
        return unless md                     # wait for the map (no huge atlas)
        key = [ts.object_id, md.object_id]
        yami_build(ts, md) unless @yami_key == key && @yami_cts
        yami_raw(:tileset=, @yami_cts)
        yami_raw(:map_data=, @yami_cmd)
        yami_raw(:priorities=, yami_priorities(pr)) if pr
        WATCH[md] = self
      else
        yami_drop_compact
        WATCH.delete(md) if md
        yami_raw(:tileset=, ts) if ts
        yami_raw(:map_data=, md) if md
        yami_raw(:priorities=, pr) if pr
      end
    end

    def yami_build(ts, md)
      yami_drop_compact
      xs, ys, zs = md.xsize, md.ysize, md.zsize
      max_row = ts.height / 32
      fast = Yami::Prof.measure(:compact_tileset) { yami_build_fast(md, max_row) } rescue nil
      if fast
        rows, cmd = fast
      else
        rows, cmd = yami_build_slow(md, max_row)
      end
      cts = Bitmap.new(256, [rows.size, 1].max * 32)
      rows.each { |old, nw| cts.blt(0, nw * 32, ts, Rect.new(0, old * 32, 256, 32)) }
      @yami_rows = rows
      @yami_cts, @yami_cmd, @yami_key = cts, cmd, [ts.object_id, md.object_id]
      @yami_md_dims = zs > 1 ? 4 : (ys > 1 ? 3 : 2)
      @yami_cpr_src = nil
      Yami.log("map renderer: compact tileset #{rows.size} rows (#{rows.size * 32}px of #{ts.height}px)#{fast ? '' : ' (slow path)'}")
    end

    # The whole map in a few native array operations (a map loaded while
    # walking - Essentials' connected maps - must not cost a frame): the
    # engine Table's serialized form is 5 int32 + int16 cells.
    def yami_build_fast(md, max_row)
      if md.respond_to?(:yami_remap_rows) && ::Table.respond_to?(:_load)
        order, data = md.yami_remap_rows(max_row)   # native, one pass
        rows = {}
        order.each { |r| rows[r] = rows.size }
        return [rows, ::Table._load(data)]
      end
      return nil unless md.respond_to?(:_dump) && ::Table.respond_to?(:_load)
      bin = md._dump(-1)
      hdr = bin.byteslice(0, 20)
      ids = bin.byteslice(20, bin.bytesize - 20).unpack("s<*")
      return nil unless ids.size == md.xsize * md.ysize * md.zsize
      tiles = ids.uniq.select { |i| i >= 384 }
      used = tiles.map { |i| (i - 384) >> 3 }.uniq.select { |r| r < max_row }.sort
      rows = {}
      used.each { |r| rows[r] = rows.size }
      top = [ids.max || 0, 383].max
      lut = Array.new(top + 1) { |i| i }
      tiles.each do |i|
        r = rows[(i - 384) >> 3]
        lut[i] = r ? 384 + (r << 3) + ((i - 384) & 7) : 0
      end
      ids.each_with_index { |i, k| ids[k] = 0 if i < 0 } if ids.min.to_i < 0
      out = []
      ids.each_slice(8192) { |sl| out.concat(lut.values_at(*sl)) }
      [rows, ::Table._load(hdr + out.pack("s<*"))]
    end

    def yami_build_slow(md, max_row)
      xs, ys, zs = md.xsize, md.ysize, md.zsize
      rows = {}
      zs.times do |z| ys.times do |y| xs.times do |x|
        id = md[x, y, z]
        next if id.nil? || id < 384
        r = (id - 384) >> 3
        rows[r] = rows.size if r < max_row && !rows.key?(r)
      end end end
      @yami_rows = rows
      cmd = Table.new(xs, ys, zs)
      zs.times do |z| ys.times do |y| xs.times do |x|
        id = md[x, y, z] || 0
        cmd[x, y, z] = (id >= 384 && !rows.key?((id - 384) >> 3)) ? 0 : yami_map_id(id)
      end end end
      [rows, cmd]
    end

    def yami_priorities(pr)
      return @yami_cpr if @yami_cpr_src.equal?(pr) && @yami_cpr
      cpr = Table.new(384 + [@yami_rows.size, 1].max * 8)
      n = [pr.xsize, 384].min
      n.times { |i| cpr[i] = pr[i] }
      @yami_rows.each do |old, nw|
        8.times do |c|
          src = 384 + (old << 3) + c
          cpr[384 + (nw << 3) + c] = pr[src] if src < pr.xsize
        end
      end
      @yami_cpr_src, @yami_cpr = pr, cpr
      cpr
    end
  end

  # Essentials variants hand their tilemap extra properties (v18:
  # terrain_tags, others elsewhere). The engine Tilemap renders without them;
  # keep whatever is set so the scripts that read it back still work.
  def self.renderer
    @renderer ||= Class.new(::Tilemap) do
      include Compact
      def method_missing(name, *args, &blk)
        n = name.to_s
        if n.end_with?("=") && args.size == 1
          (@yami_extra ||= {})[n.chomp("=")] = args[0]
        elsif args.empty? && !blk && n =~ /\A[a-z_]\w*\z/
          (@yami_extra ||= {})[n]
        else
          super
        end
      end

      def respond_to_missing?(name, priv = false)
        n = name.to_s
        n.end_with?("=") || (@yami_extra && @yami_extra.key?(n)) || super
      end
    end
  end

  def self.install
    return true if @done
    return false unless Object.const_defined?(:TilemapLoader) && Object.const_defined?(:Tilemap)
    @done = true
    hook_table_edits
    unless TilemapLoader.method_defined?(:setClass) && TilemapLoader.method_defined?(:updateClass)
      Yami.log("native map renderer: unfamiliar TilemapLoader, left as is")
      return true
    end
    TilemapLoader.class_eval do
      alias_method :yami_game_updateClass, :updateClass
      def updateClass
        return yami_game_updateClass if @yami_native_failed
        begin
          setClass(Yami::NativeTilemap.renderer)
        rescue StandardError => e
          @yami_native_failed = true
          Yami.log("native map renderer failed (#{e.class}: #{e.message}); using the game's")
          @tilemap = nil if @tilemap && @tilemap.class == Yami::NativeTilemap.renderer && (@tilemap.disposed? rescue true)
          yami_game_updateClass
        end
      end
    end
    Yami.log("native map renderer: Essentials' TilemapLoader uses the engine Tilemap")
    true
  end
end

# Native map renderer for Essentials (see Yami::NativeTilemap), unless disabled.
unless Yami::CFG["native_tilemap"] == "false"
  # Locals, not @ivars: the engine evaluates preload scripts with self = nil,
  # so a top-level `@x ||= ...` raised FrozenError on every frame.
  ntm_done = false
  Yami.on_tick { ntm_done ||= (defined?(Yami::NativeTilemap) && Yami::NativeTilemap.install) }
end

# =============================================================================
#  GPU map renderer for Pokémon Essentials v20+ (TilemapRenderer)
# =============================================================================
# v20+ draws maps with one Ruby sprite per tile and walks all of them every
# frame (~900 in 16:9, plus repositioning and re-sorting while scrolling):
# the main cost of walking around. Kirin replaces it with a native renderer;
# here TilemapRenderer.new hands out a subclass that keeps the game's
# interface but draws each loaded map ($map_factory.maps) with one engine
# Tilemap. Same depth rules as v21: priorities, bridges (bridge tiles drop to
# the ground while on a bridge), reflective tiles below reflections (-100).
# Left alone when a plugin changed TilemapRenderer, the game uses extra
# autotiles or zoom, or native_tilemap=false.
module Yami
  module V20Maps
    module_function

    def eligible?
      return @eligible unless @eligible.nil?
      @eligible = begin
        why = nil
        if !defined?(::TilemapRenderer) || !defined?(::Game_Map) || !defined?(::GameData::TerrainTag)
          why = "not Essentials v20+"
        elsif ::TilemapRenderer::ZOOM_X != 1 || ::TilemapRenderer::ZOOM_Y != 1
          why = "map zoom"
        elsif !::TilemapRenderer::EXTRA_AUTOTILES.empty?
          why = "extra autotiles"
        else
          files = %i[initialize update refresh_tile refresh_tile_bitmap refresh_tile_z check_if_screen_moved].map do |m|
            ::TilemapRenderer.instance_method(m).source_location&.first rescue :missing
          end
          why = "TilemapRenderer changed by a script" if files.uniq.size != 1 || files.include?(:missing)
        end
        if why
          Yami.log("GPU map renderer (v20+): not used (#{why})")
          false
        else
          Yami.log("GPU map renderer (v20+): Essentials' TilemapRenderer drawn by the engine")
          true
        end
      rescue StandardError => e
        Yami.log("GPU map renderer (v20+): not used (#{e.class}: #{e.message})")
        false
      end
    end

    def install
      return true if @installed
      return false unless defined?(::TilemapRenderer) && defined?(::Scene_Map)
      @installed = true
      klass = renderer_class
      ::TilemapRenderer.singleton_class.send(:define_method, :new) do |*a, &b|
        if equal?(::TilemapRenderer) && Yami::V20Maps.eligible?
          klass.new(*a, &b)
        else
          super(*a, &b)
        end
      end
      true
    end

    # Copies of a map's data split by reflective tiles: [others, reflective].
    def split(data, refl_ids)
      xs, ys, zs = data.xsize, data.ysize, data.zsize
      main = Table.new(xs, ys, zs)
      refl = Table.new(xs, ys, zs)
      if data.respond_to?(:_dump) && ::Table.respond_to?(:_load)
        bin = data._dump(-1)
        hdr = bin.byteslice(0, 20)
        ids = bin.byteslice(20, bin.bytesize - 20).unpack("s<*")
        top = [ids.max.to_i, 0].max
        lm = Array.new(top + 1) { |i| refl_ids[i] ? 0 : i }
        lr = Array.new(top + 1) { |i| refl_ids[i] ? i : 0 }
        ids.map! { |i| i < 0 ? 0 : i }
        om = []; orf = []
        ids.each_slice(8192) { |sl| om.concat(lm.values_at(*sl)); orf.concat(lr.values_at(*sl)) }
        return [::Table._load(hdr + om.pack("s<*")), ::Table._load(hdr + orf.pack("s<*"))]
      end
      zs.times { |z| ys.times { |y| xs.times { |x|
        id = data[x, y, z].to_i
        if refl_ids[id] then refl[x, y, z] = id else main[x, y, z] = id end
      } } }
      [main, refl]
    end

    def renderer_class
      @renderer_class ||= Class.new(::TilemapRenderer) do
        def initialize(viewport)
          @tilesets  = ::TilemapRenderer::TilesetBitmaps.new
          @autotiles = ::TilemapRenderer::AutotileBitmaps.new
          @tone      = Tone.new(0, 0, 0, 0)
          @color     = Color.new(0, 0, 0, 0)
          @last_tone = Tone.new(0, 0, 0, 0)
          @last_color = Color.new(0, 0, 0, 0)
          @self_viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
          @viewport  = viewport || @self_viewport
          @ox = @oy = 0
          @visible = true
          @disposed = false
          @yami_ts = {}     # filename => [bitmap, count] (original images)
          @yami_at = {}
          @yami_maps = {}   # map_id => entry
        end

        def dispose
          return if @disposed
          @yami_maps.each_value { |e| yami_drop(e) }
          @yami_maps.clear
          (@yami_ts.values + @yami_at.values).each { |b, _| b.dispose if b && !b.disposed? }
          @yami_ts.clear
          @yami_at.clear
          @self_viewport.dispose
          @self_viewport = nil
          @disposed = true
        end

        def disposed?; @disposed; end

        def add_tileset(filename); yami_add(@yami_ts, filename) { pbGetTileset(filename) }; end
        def remove_tileset(filename); yami_remove(@yami_ts, filename); end
        def add_autotile(filename); yami_add(@yami_at, filename) { pbGetAutotile(filename) }; end
        def remove_autotile(filename); yami_remove(@yami_at, filename); end
        def add_extra_autotiles(_id); end
        def remove_extra_autotiles(_id); end
        def refresh; @yami_refresh = true; end

        def update
          return if @disposed
          tone_changed = @last_tone != @tone
          color_changed = @last_color != @color
          @last_tone = @tone.clone if tone_changed
          @last_color = @color.clone if color_changed
          bridge = ($PokemonGlobal.bridge rescue 0).to_i > 0
          live = {}
          $map_factory.maps.each do |map|
            id = map.map_id
            e = @yami_maps[id]
            if e.nil? || @yami_refresh || !e[:map].equal?(map) || !e[:data].equal?(map.data) ||
               e[:tileset] != map.tileset_name || e[:autotiles] != map.autotile_names
              yami_drop(e) if e
              e = @yami_maps[id] = yami_build(map)
              tone_changed = color_changed = true
              e[:bridge] = nil
            end
            live[id] = true
            ox = (map.display_x.to_f / Game_Map::X_SUBPIXELS).round
            oy = (map.display_y.to_f / Game_Map::Y_SUBPIXELS).round
            if e[:bridge] != bridge
              e[:bridge] = bridge
              e[:main].priorities = bridge ? e[:prio_bridge] : e[:prio]
            end
            e[:tilemaps].each do |tm|
              tm.ox = ox
              tm.oy = oy
              tm.tone = @tone if tone_changed
              tm.color = @color if color_changed
              tm.update
            end
          end
          @yami_maps.keys.each do |id|
            next if live[id]
            yami_drop(@yami_maps.delete(id))
          end
          @yami_refresh = false
        end

        # runtime edits of the map's own data, mirrored into the split copies
        def yami_tile_set(args)
          @yami_maps.each_value do |e|
            next unless e[:split]
            v = args[-1]
            idx = args[0..-2]
            if e[:refl_ids][v]
              e[:main_data][*idx] = 0
              e[:refl_data][*idx] = v
            else
              e[:main_data][*idx] = v
              e[:refl_data][*idx] = 0
            end
          end
        end

        private

        def yami_add(store, filename)
          return if filename.nil? || filename.empty?
          if (e = store[filename])
            e[1] += 1
          else
            store[filename] = [yield, 1]
          end
        end

        def yami_remove(store, filename)
          return if filename.nil? || filename.empty? || !store[filename]
          e = store[filename]
          e[1] -= 1
          return if e[1] > 0
          store.delete(filename)
          e[0].dispose if e[0] && !e[0].disposed?
        end

        def yami_tilemap(map, data, prio)
          tm = Yami::NativeTilemap.renderer.new(@viewport)
          tm.tileset = @yami_ts[map.tileset_name]&.first
          map.autotile_names.each_with_index do |name, i|
            next if name.nil? || name.empty? || i > 6
            bmp = @yami_at[name]&.first
            tm.autotiles[i] = bmp if bmp
          end
          tm.map_data = data
          tm.priorities = prio
          tm
        end

        def yami_build(map)
          prio = map.priorities
          tags = map.terrain_tags
          n = prio.xsize
          refl_ids = {}
          bridge_ids = []
          n.times do |i|
            t = tags ? tags[i].to_i : 0
            next if t == 0
            d = GameData::TerrainTag.try_get(t)
            next unless d
            refl_ids[i] = true if i >= 48 && d.shows_reflections
            bridge_ids << i if d.bridge
          end
          prio_bridge = prio
          unless bridge_ids.empty?
            prio_bridge = prio.clone
            bridge_ids.each { |i| prio_bridge[i] = 0 }
          end
          e = { map: map, data: map.data, tileset: map.tileset_name, autotiles: map.autotile_names.dup,
                prio: prio, prio_bridge: prio_bridge, refl_ids: refl_ids }
          if refl_ids.empty?
            e[:main] = yami_tilemap(map, map.data, prio)
            e[:tilemaps] = [e[:main]]
          else
            main_data, refl_data = Yami::V20Maps.split(map.data, refl_ids)
            refl_prio = prio.clone
            refl_ids.each_key { |i| refl_prio[i] = 0 if i < refl_prio.xsize }
            e[:main] = yami_tilemap(map, main_data, prio)
            refl = yami_tilemap(map, refl_data, refl_prio)
            refl.yami_ground_z = -100 if refl.respond_to?(:yami_ground_z=)
            e.merge!(split: true, main_data: main_data, refl_data: refl_data)
            e[:tilemaps] = [refl, e[:main]]
            Yami::NativeTilemap::WATCH[map.data] = self
          end
          e
        end

        def yami_drop(e)
          return unless e
          Yami::NativeTilemap::WATCH.delete(e[:data]) if e[:split]
          e[:tilemaps].each { |tm| tm.dispose unless tm.disposed? }
        end
      end
    end
  end
end

unless Yami::CFG["native_tilemap"] == "false"
  v20_done = false
  Yami.on_tick do
    v20_done ||= begin
      if defined?(::TilemapRenderer)
        Yami::NativeTilemap.hook_table_edits if defined?(::Table)
        Yami::V20Maps.install
      else
        false
      end
    end
  end
end

# =============================================================================
#  Widescreen
# =============================================================================
module Yami
  module Wide
    @mode = Yami.cfg("widescreen", "off")
    @ratio = Yami.num("ratio", 0.0)
    @base = nil

    class << self
      attr_accessor :base
      def mode; @mode; end
      def on?; @mode != "off" && @ratio > 1.0; end

      # "auto": Pokémon Essentials (menus drawn for 4:3) -> panoramic, other
      # games -> full. Decided as soon as the game's first scripts exist.
      def panoramic?
        return false unless on?
        return true if @mode == "panoramic"
        return false unless @mode == "auto"
        return @auto unless @auto.nil?
        pano = essentials?
        if pano || ($yami_boot_frames || 0) > 0
          @auto = pano
          Yami.log("widescreen auto: #{pano ? 'panoramic (Pokémon Essentials)' : 'full'}")
        end
        pano
      end

      # Pokémon Essentials, any generation, recognisable while its scripts load:
      # its screen constants (v15-17 DEFAULTSCREEN*, v18 SCREEN_* + BORDER_*,
      # v19+ Settings::SCREEN_*), or its Sprite_Resizer. (PBSpecies is not
      # usable: Essentials loads it from its data files later on.)
      def essentials?
        return true if Yami::OldEss.design_size
        Object.const_defined?(:PBSpecies) || Object.const_defined?(:BORDER_WIDTH) ||
          Object.const_defined?(:BORDERWIDTH) || ($ResizeFactorMul.is_a?(Integer) && Object.const_defined?(:ScreenBorder))
      rescue StandardError
        false
      end

      def target(w, h)
        return [w, h] unless on?
        nw = ((h * @ratio) / 4.0).round * 4
        nw > w ? [nw, h] : [w, h]
      end

      def real_w; Graphics.yami_width; end
      def base_w; (@base || [real_w])[0]; end
      def margin; panoramic? ? (real_w - base_w) / 2 : 0; end

      # --- map code vs UI ----------------------------------------------------
      # Panoramic: map code works with the full display width; everything else
      # (battles, messages, menus, title) keeps the game's width and is centred.
      # mkxp-z names script sections "NNN:Name". Two kinds of map code:
      #  * map rendering (Spriteset_Map, tilemap, character sprites): anything
      #    running inside it is map, e.g. dark-cave / flash overlays that
      #    Essentials creates from event handlers while the spriteset is built.
      #    Nothing in there opens a menu or a battle.
      #  * map logic (Game_Map, Game_Player, Game_Event...): only as the direct
      #    caller. Essentials starts wild battles from inside Game_Player#update
      #    and runs event messages inside the map update; those stay UI.
      # (scripts loaded from a folder are named "026_Spriteset_Map.rb": same names)
      RENDER_SECTION = /\A(?:Spriteset_Map|Spriteset_MapAnimation|Sprite_Character|
                          Tilemap|CustomTilemap|TilemapLoader|TilemapRenderer|
                          DynamicShadows|Ombra|FootPrints?|WaterBubble|
                          # screen transitions and battle intros: whole-screen effects
                          Transitions?\b|\w*_Transitions?\b|PField_BattleAnimation|
                          Overworld_Battle(?:Intro)?Animations?|Battle_?Intro_?Anim)/ix
      MAP_SECTION = /\A(?:Game_Map|Game_Player|Game_Character|Game_Event|Game_Follower|
                       Sprite_Reflection|Sprite_Shadow|Sprite_SurfBase|DependentEvent|Weather|
                       RPG__Weather|PField_Weather|Overworld_?Weather|Follow)/ix
      INFRA_SECTION = /\A(?:Sprite_?Resizer)/i
      # message system: textboxes / choices span the 16:9 width over the map
      DIALOG_SECTION = /\A(?:Messages?\b|PokemonMessages|Window_Message)/ix
      # window/text libraries: count as whoever called them
      LIB_SECTION = /\A(?:SpriteWindow|DrawText|BitmapCache|SpriteWrapper|AnimatedBitmap|Sprite_Window)/ix

      # :render, :map, :ui or :infra for a backtrace path
      # (no path: code run from C, e.g. by the engine itself — never a game script)
      def section_kind(path)
        return :infra unless path.is_a?(String) && !path.empty?
        (@section_kind ||= {})[path] ||= begin
          path = path.scrub("?") unless path.valid_encoding? # names from Windows code pages
          name = File.basename(path).sub(/\A\[?\d+\]?[:\s_]*/, "").sub(/\.rb\z/, "")
          if path.include?("yami_") || path.start_with?("<internal") || name =~ INFRA_SECTION
            :infra
          elsif name =~ RENDER_SECTION
            :render
          elsif name =~ MAP_SECTION
            :map
          elsif name =~ DIALOG_SECTION
            :dialog
          elsif name =~ LIB_SECTION
            :lib
          else
            :ui
          end
        end
      end

      # Map overlays whose methods are also called from UI-side code (e.g. the
      # dark-cave sprite: Flash re-centres its light from field-move code).
      # Wrapped once the game's scripts have loaded (nothing aliases them
      # afterwards), so their code always counts as map rendering.
      RENDER_CLASSES = %w[DarknessSprite]
      def render_depth; @render_depth || 0; end
      def render_depth=(v); @render_depth = v; end

      def wrap_render_classes!
        return unless panoramic?
        RENDER_CLASSES.each do |n|
          next unless Object.const_defined?(n)
          k = Object.const_get(n)
          next if !k.is_a?(Class) || k.instance_variable_get(:@yami_render)
          k.instance_variable_set(:@yami_render, true)
          # Captured originals, not prepend: a later `alias` of these methods
          # then simply wraps ours (prepend + alias would recurse forever).
          (k.public_instance_methods(false) + k.private_instance_methods(false)).uniq.each do |m|
            orig = k.instance_method(m)
            priv = k.private_method_defined?(m)
            k.send(:define_method, m) do |*a, &b|
              Yami::Wide.render_depth += 1
              begin
                orig.bind(self).call(*a, &b)
              ensure
                Yami::Wide.render_depth -= 1
              end
            end
            k.send(:private, m) if priv
          end
          Yami.log("panoramic: #{n} draws at full width")
        end
      end

      # Games ask for Graphics.width hundreds of times a frame; walking the
      # stack each time cost milliseconds and fed the GC (stutter). A call
      # site (its 3 nearest frames) gets the same answer within a frame, so
      # the full walk runs once per site per frame.
      # Key: the 3 nearest frames of game code (Yami's layer and the game's
      # own resizer wrappers skipped, they're the same for every caller), or
      # nil when the nearest 8 frames don't have 3 (then: no caching).
      def site_key(locs)
        k = 0
        n = 0
        locs.each do |l|
          next if section_kind(l.path) == :infra
          k = (k * 31 + l.lineno) ^ l.path.hash
          return k if (n += 1) == 3
        end
        nil
      end

      def site_cache(kind)
        f = Yami.frame_no
        if @site_frame != f
          @site_frame = f
          @site_map = {}
          @site_dialog = {}
        end
        kind == :map ? @site_map : @site_dialog
      end

      # Inside the game's battle transition (pbBattleAnimation), outside the
      # battle it wraps: the whole screen is the stage.
      def full_depth; @full_depth || 0; end
      def full_depth=(v); @full_depth = v; end

      # the battle itself runs inside the transition's block: there the
      # screen is the game's again (wide menus lay it out)
      def suspend_full
        d = @full_depth || 0
        rd = @render_depth || 0
        @full_depth = 0
        @render_depth = 0
        yield
      ensure
        @full_depth = d
        @render_depth = rd
      end

      FULL_METHODS = %i[pbBattleAnimation pbBattleAnimationCore].freeze
      # Wrapped once defined, and again if the game (or a plugin loaded
      # later) redefines it; checked every second, two lookups.
      def wrap_full_methods!
        return if !panoramic? || ((@full_check = (@full_check || 0) - 1) > 0)
        @full_check = 60
        FULL_METHODS.each do |n|
          next unless Object.private_method_defined?(n) || Object.method_defined?(n)
          orig = Object.instance_method(n)
          next if orig.source_location.to_a.first.to_s.include?("yami_")
          priv = Object.private_method_defined?(n)
          Object.send(:define_method, n) do |*a, &blk|
            inner = blk && proc { |*x| Yami::Wide.suspend_full { blk.call(*x) } }
            Yami::Wide.full_depth += 1
            begin
              orig.bind(self).call(*a, &inner)
            ensure
              Yami::Wide.full_depth -= 1
            end
          end
          Object.send(:private, n) if priv
          Yami.log("panoramic: #{n} (battle transition) drawn at full width")
        end
      end

      def map_caller?
        return true if (@render_depth || 0) > 0 || (@full_depth || 0) > 0
        key = site_key(caller_locations(2, 8))
        return map_caller_walk unless key
        cache = site_cache(:map)
        r = cache[key]
        return r unless r.nil?
        cache[key] = map_caller_walk
      rescue StandardError => e
        # Graphics.width must never take a game down: treat as UI
        Yami.log("map_caller?: #{e.class}: #{e.message}") unless @mc_logged
        @mc_logged = true
        false
      end

      def map_caller_walk
        nearest = true
        caller_locations(3, 40).each do |loc|
          k = section_kind(loc.path)
          next if k == :infra
          return true if k == :render || (nearest && k == :map)
          nearest = false
        end
        false
      end

      # Is this the message system, while the map is showing? (window
      # libraries are transparent; anything else stops the search)
      def dialog_caller?
        return false unless Yami::Wide::Layers.map_shown_cached?
        key = site_key(caller_locations(2, 8))
        return dialog_caller_walk unless key
        cache = site_cache(:dialog)
        r = cache[key]
        return r unless r.nil?
        cache[key] = dialog_caller_walk
      rescue StandardError
        false
      end

      def dialog_caller_walk
        caller_locations(3, 40).each do |loc|
          k = section_kind(loc.path)
          next if k == :infra || k == :lib
          return k == :dialog
        end
        false
      end

      # Shared full-width layer for wide dialogue (unclipped, above the map).
      def dialog_viewport
        rw, rh = Graphics.yami_width, Graphics.yami_height
        v = @dialog_vp
        if v.nil? || (v.disposed? rescue true) || @dialog_size != [rw, rh]
          (v.dispose rescue nil) if v
          v = Viewport.allocate
          v.send(:yami_vp_init, 0, 0, rw, rh)
          v.z = 99_999
          Yami::Wide::Layers.unclip(v)
          @dialog_vp = v
          @dialog_size = [rw, rh]
        end
        v
      end

      # Panoramic: "Show Picture" images are cutscene art in the game's
      # coordinates; centre the map's picture layer (Spriteset_Map @viewport2,
      # RMXP and Essentials) like other UI. Checked each frame: cheap.
      def center_pictures!
        return unless panoramic?
        sp = ($scene.instance_variable_get(:@spriteset) rescue nil)
        return unless sp && sp.class.name.to_s.include?("Spriteset_Map")
        vp = sp.instance_variable_get(:@viewport2)
        return if !vp.is_a?(Viewport) || vp.instance_variable_get(:@yami_pic) || (vp.disposed? rescue true)
        bw, bh = base
        r = [0, 0, bw, bh] # game coordinates; the engine centres the UI layer
        vp.yami_vp_set_rect(Rect.new(*r))
        vp.instance_variable_set(:@yami_last, r)
        vp.yami_unclipped = false if vp.respond_to?(:yami_unclipped=)
        Yami::Wide::Layers.forget_map(vp)
        vp.instance_variable_set(:@yami_pic, true)
      rescue StandardError => e
        Yami.log("pictures layer: #{e.class}: #{e.message}")
      end

      # Panoramic + a game that defines its own Graphics.width (older
      # Essentials): menus keep the game's width, map code (camera, tilemap,
      # map viewports) sees the full display width.
      def claim_panoramic!
        %i[width height].each do |m|
          meth = (Graphics.method(m) rescue nil)
          loc = meth && meth.source_location
          next unless loc && !loc[0].to_s.include?("yami_")
          native = m == :width ? :yami_native_width : :yami_native_height
          # Never the game's own value for UI: older Essentials keeps it in
          # @@width/@@height, which Pokémon Myth sets to the bordered 800x600
          # later on (menus/textboxes then laid out for 800x600 in a 640x480
          # frame: shifted screens, text off screen).
          idx = m == :width ? 0 : 1
          Graphics.define_singleton_method(m) do
            if Yami::Wide.map_caller? || (idx == 0 && Yami::Wide.dialog_caller?)
              send(native)
            else
              (Yami::Wide.base || [send(native), send(native)])[idx]
            end
          end
          Yami.log("panoramic: wrapped the game's Graphics.#{m} (UI: the game's size, map: the full #{m})")
        end
      end

      # Older Essentials keeps the size in DEFAULTSCREENWIDTH and may redefine
      # Graphics.width/height in Ruby — possibly after this runtime started.
      # Report the real size to it (full mode). Cheap; runs every frame.
      def claim!
        return unless on?
        return claim_panoramic! if panoramic?
        rw = Graphics.yami_width
        if Object.const_defined?(:DEFAULTSCREENWIDTH) && DEFAULTSCREENWIDTH != rw
          Yami::OldEss.base # remember the game's own size first
          Yami::OldEss.set_const(:DEFAULTSCREENWIDTH, rw)
        end
        %i[width height].each do |m|
          loc = (Graphics.method(m).source_location rescue nil)
          next unless loc && !loc[0].to_s.include?("yami_")
          native = m == :width ? :yami_width : :yami_height
          Graphics.define_singleton_method(m) { send(native) }
          Yami.log("widescreen: game redefined Graphics.#{m}; reporting the real #{m}")
        end
      end
    end
  end

  def self.widescreen; Wide.mode; end
end

if Yami::Wide.on?
  class << Graphics
    alias_method :yami_width, :width
    alias_method :yami_height, :height
    # Panoramic: UI code sees the original width; map code sees the full width.
    def width
      return yami_width unless Yami::Wide.panoramic?
      Yami::Wide.map_caller? || Yami::Wide.dialog_caller? ? yami_width : Yami::Wide.base_w
    end
  end

  # Widen the default resolution right away (RMXP games never call resize_screen).
  Graphics.resize_screen(Graphics.yami_width, Graphics.height)
  Yami.on_tick { Yami::Wide.claim!; Yami::Wide.center_pictures!; Yami::Wide::Curtains.sync; Yami::Wide::Layers.sync }
  # map overlay classes, as soon as they exist (one constant lookup per frame)
  Yami.on_tick { Yami::Wide.wrap_render_classes! }

  # --- full-screen viewports ----------------------------------------------------
  module Yami::Wide
    # Where a viewport the game asks for should really be drawn. Returns the
    # rect and whether it is a centred full-screen UI viewport.
    # kind: :ui_full / :ui (panoramic UI: kept exactly as the game set it —
    # the engine draws the whole UI layer in the centred box), :map (map
    # code: screen coordinates, full width), :plain (full / off modes)
    def self.adjust(x, y, w, h)
      bw, bh = base
      full = x == 0 && w == bw && h == bh
      if panoramic?
        return [[x, y, (full ? Graphics.yami_width : w), h], :map] if map_caller?
        return [[x, y, w, h], full ? :ui_full : :ui]
      end
      [[x, y, (full ? Graphics.yami_width : w), h], :plain] # full-screen effects span the display
    end

    # Panoramic: fades and flashes on a centred full-screen UI viewport (its
    # colour) are mirrored onto the side margins, so the whole display fades.
    module Curtains
      @list = []
      class << self
        def track(vp); @list << [vp, nil] unless @list.any? { |v, _| v.equal?(vp) }; end

        def make(x, w)
          v = Viewport.allocate
          v.send(:yami_vp_init, x, 0, w, Graphics.yami_height)
          Yami::Wide::Layers.unclip(v)
          v
        end

        def sync
          return if @list.empty?
          m = Yami::Wide.margin
          @list.reject! do |entry|
            vp, cur = entry
            if (vp.disposed? rescue true)
              cur&.each { |c| c.dispose unless c.disposed? }
              next true
            end
            c = vp.color
            on = m > 0 && c.alpha.to_i > 0 && vp.visible
            if on && !cur
              rw = Graphics.yami_width
              cur = entry[1] = [make(0, m), make(m + Yami::Wide.base_w, rw - m - Yami::Wide.base_w)]
            end
            cur&.each do |cv|
              cv.visible = on
              next unless on
              cv.z = vp.z
              cv.color.set(c.red, c.green, c.blue, c.alpha)
            end
            false
          end
        rescue StandardError => e
          Yami.log("curtains: #{e.class}: #{e.message}")
          @list.clear
        end
      end
    end
  end

  # --- adaptive layers ----------------------------------------------------------
  # Panoramic: the engine clips every UI element to the centred box (UI never
  # spills into the sides) except layers marked unclipped (map, fades,
  # curtains). When a full-screen UI scene covers the map, or no map is shown,
  # the engine fills the sides with a soft, dimmed enlargement of the box
  # instead of black bars ("ambient"); over the map (pause menu, dialogue) the
  # sides show the map.
  module Yami::Wide::Layers
    # Sides of 4:3 menus on a wide screen: the menu's own art blurred, dimmed
    # further, or pure black (AMOLED). Setting "menu_sides".
    AMBIENT_DIM = { "art" => 45, "dim" => 80, "black" => 100, "panels" => 55 }.fetch(Yami.cfg("menu_sides", "art"), 45)
    @map_vps = []
    @ui_full = []   # [viewport, [children]]
    @state = nil

    class << self
      def engine?; Graphics.respond_to?(:yami_ui_clip); end

      def unclip(o)
        o.instance_variable_set(:@yami_unclip, true)
        o.yami_unclipped = true if o.respond_to?(:yami_unclipped=)
      rescue StandardError
      end

      def classify(vp, kind)
        case kind
        when :map
          unclip(vp)
          @map_vps << vp unless @map_vps.any? { |v| v.equal?(vp) }
        when :ui
          vp.instance_variable_set(:@yami_full, false)
          Yami::Wide::Spread.track_vp(vp)
        when :ui_full
          vp.instance_variable_set(:@yami_full, true)
          Yami::Wide::Curtains.track(vp)
          @ui_full << [vp, {}.compare_by_identity] unless @ui_full.any? { |v, _| v.equal?(vp) }
        end
      end

      def forget_map(vp); @map_vps.reject! { |v| v.equal?(vp) }; end

      # children of full-screen UI viewports (background detection)
      def adopt(child, vp)
        return unless vp
        e = @ui_full.find { |v, _| v.equal?(vp) }
        e[1][child] = true if e
      end

      def alive?(o); !(o.disposed? rescue true); end

      # an opaque picture covering (most of) the box: a full-screen scene
      def covering?(vp, kids)
        bw, bh = Yami::Wide.base
        kids.reject! { |c, _| !alive?(c) }
        kids.each_key.any? do |c|
          next false unless (c.visible rescue false)
          b = (c.bitmap rescue nil)
          next false unless b && !(b.disposed? rescue true)
          # only pictures loaded from files are backgrounds; canvases games
          # draw on (Bitmap.new(w, h): HUDs, overlays, text) are see-through
          next false unless b.instance_variable_get(:@yami_file)
          next false if ((c.opacity rescue nil) || 255) < 200
          next true if c.is_a?(Plane) # tiles the whole viewport
          zx = (c.zoom_x rescue nil) || 1
          zy = (c.zoom_y rescue nil) || 1
          b.width * zx >= bw * 0.9 && b.height * zy >= bh * 0.5 && ((c.x rescue nil) || 0) <= bw * 0.1
        end
      end

      def map_shown?
        # the map's layers can outlive the map scene (Essentials keeps them in
        # class variables): only count them while the map scene runs
        return false unless $scene && $scene.class.name.to_s.include?("Scene_Map")
        @map_vps.reject! { |v| !alive?(v) }
        top = @map_vps.select { |v| v.visible }.map { |v| v.z.to_i }.max
        return false unless top
        @ui_full.reject! { |v, _| !alive?(v) }
        @ui_full.none? { |v, kids| v.visible && v.z.to_i >= top && covering?(v, kids) }
      end

      def map_shown_cached?
        @map_shown_cached = map_shown? if @map_shown_cached.nil?
        @map_shown_cached
      end

      def sync
        @map_shown_cached = Yami::Wide.panoramic? ? map_shown? : false
        return unless engine?
        pano = Yami::Wide.panoramic?
        m = Yami::Wide.margin
        bw, bh = Yami::Wide.base || [Graphics.yami_width, Graphics.yami_height]
        clip = pano && m > 0 ? [m, 0, bw, bh] : nil
        amb = clip && !@map_shown_cached ? [m, bw, AMBIENT_DIM, Yami::Wide::Spread.active? ? true : false] : nil
        state = [clip, amb]
        return if state == @state
        @state = state
        clip ? Graphics.yami_ui_clip(*clip) : Graphics.yami_ui_clip_off
        # (the 4th argument only when needed: engines before it take three)
        amb ? (amb[3] ? Graphics.yami_ambient(*amb) : Graphics.yami_ambient(*amb[0, 3])) : Graphics.yami_ambient_off
      rescue StandardError => e
        Yami.log("layers: #{e.class}: #{e.message}")
        @state = :error
        (Graphics.yami_ui_clip_off; Graphics.yami_ambient_off) rescue nil
      end
    end
  end

  class Viewport
    alias_method :yami_vp_init, :initialize
    alias_method :yami_vp_set_rect, :rect= if method_defined?(:rect=)
    def initialize(*a)
      Yami.run_once unless Yami.once_pending.zero?
      Yami::OldEss.tick
      Yami::Wide.claim!
      # Normalise Viewport.new(rect) here. Never re-dispatch to `initialize`:
      # a game subclass may override it and hand a Rect back to super, which
      # would recurse forever (stack overflow seen with Pokémon Essentials).
      if a.size == 1 && a[0].is_a?(Rect)
        r = a[0]
        a = [r.x, r.y, r.width, r.height]
      end
      return yami_vp_init(*a) unless a.size == 4
      n, kind = Yami::Wide.adjust(*a)
      @yami_last = n
      yami_vp_init(*n)
      Yami::Wide::Layers.classify(self, kind)
    end

    # Older Essentials creates every viewport as 100x100 and sets the real
    # size through rect= (its Sprite_Resizer), so adjust here too. A rect the
    # game read back from us and hands over again is passed through as is.
    def rect=(r)
      return yami_vp_set_rect(r) unless r.respond_to?(:width)
      v = [r.x, r.y, r.width, r.height]
      return yami_vp_set_rect(r) if v == @yami_last
      n, kind = Yami::Wide.adjust(*v)
      @yami_last = n
      yami_vp_set_rect(n == v ? r : Rect.new(*n))
      Yami::Wide::Layers.classify(self, kind)
    end
  end

  # --- panoramic: object hooks ------------------------------------------------
  # UI objects are never moved or resized by Yami (the engine draws the UI
  # layer in the centred box). These hooks only: register children of
  # full-screen UI viewports (background detection), mark map overlays drawn
  # without a viewport as map, and put message windows over the map into the
  # wide dialogue layer. Captured originals (not prepend/alias): Essentials
  # aliases these same methods.
  if %w[panoramic auto].include?(Yami::Wide.mode)
    unless Sprite.instance_variable_get(:@yami_hooked)
      Sprite.instance_variable_set(:@yami_hooked, true)
      sinit = Sprite.instance_method(:initialize)
      ssetvp = Sprite.instance_method(:viewport=)
      Sprite.send(:define_method, :initialize) do |*a, &b|
        sinit.bind(self).call(*a, &b)
        if Yami::Wide.panoramic?
          vp = viewport
          if vp
            Yami::Wide::Layers.adopt(self, vp)
          elsif Yami::Wide.map_caller?
            Yami::Wide::Layers.unclip(self) # map overlay drawn without a viewport
          elsif Yami::Wide.dialog_caller?
            ssetvp.bind(self).call(Yami::Wide.dialog_viewport) # wide textbox over the map
          end
          Yami::Wide::Spread.track(self) unless Yami::Wide.map_caller?
        end
      end
      Sprite.send(:define_method, :viewport=) do |v|
        ssetvp.bind(self).call(v)
        Yami::Wide::Layers.adopt(self, v) if v && Yami::Wide.panoramic?
      end
    end

    unless Plane.instance_variable_get(:@yami_hooked)
      Plane.instance_variable_set(:@yami_hooked, true)
      pinit = Plane.instance_method(:initialize)
      psetvp = Plane.instance_method(:viewport=)
      Plane.send(:define_method, :initialize) do |*a, &b|
        pinit.bind(self).call(*a, &b)
        if Yami::Wide.panoramic?
          Yami::Wide::Layers.adopt(self, a[0]) if a[0].is_a?(Viewport)
          Yami::Wide::Spread.track(self) unless Yami::Wide.map_caller?
        end
      end
      Plane.send(:define_method, :viewport=) do |v|
        psetvp.bind(self).call(v)
        Yami::Wide::Layers.adopt(self, v) if v && Yami::Wide.panoramic?
      end
    end

    # pictures loaded from files (backgrounds) vs canvases (overlays)
    unless Bitmap.instance_variable_get(:@yami_hooked)
      Bitmap.instance_variable_set(:@yami_hooked, true)
      binit = Bitmap.instance_method(:initialize)
      Bitmap.send(:define_method, :initialize) do |*a, &b|
        if a.size == 1 && a[0].is_a?(String)
          Yami::Prof.measure(:image_load) { binit.bind(self).call(*a, &b) }
          @yami_file = true
        else
          binit.bind(self).call(*a, &b)
        end
      end
    end

    # the game's screenshots: its own area at its own size
    if Graphics.respond_to?(:yami_native_snap)
      Graphics.define_singleton_method(:snap_to_bitmap) { |*a| Yami.snap_ui(yami_native_snap(*a)) }
    end
  end

  # --- 16:9 menus: the game's UI spread across the wide screen ---------------
  # Menus, battles and screens were laid out by hand for 4:3. Rather than
  # stretch them, each part is moved sideways (the engine draws it shifted;
  # the game never sees its coordinates change): things on the left half go
  # towards the left edge, things on the right half towards the right edge,
  # the middle stays put, and anything wider than most of the screen
  # (backgrounds, full-width text boxes) stays centred. The shift grows
  # smoothly from the middle outwards, so a part sliding across the screen
  # never jumps, and parts sitting inside a panel move with that panel, so
  # composite pieces (a window's frame and its text, a databox and its HP
  # bar) stay together. Essentials' windows (made of several sprites) move
  # as one. Live switch: in-game menu "Wide menus".
  module Yami::Wide::Spread
    PANEL_SHARE = 0.75 # a part this much inside a panel moves with it
    @objs = []
    @vps = []
    @shifted = {}.compare_by_identity
    @any = false

    class << self
      def engine?
        @engine = Sprite.method_defined?(:yami_shift=) if @engine.nil?
        @engine
      end

      # a viewport whose parts are laid out one by one: full-screen ones, and
      # any that spans the width (Elite Battle System's battle viewport is
      # shorter than the screen, the message area below it)
      def wide_vp?(vp)
        return true if vp.instance_variable_get(:@yami_full)
        bw = Yami::Wide.base[0]
        r = vp.rect
        r.width >= bw * 0.95 && r.x.abs <= bw * 0.03
      rescue StandardError
        false
      end

      def active?
        @active
      end

      # Battles only: their parts (battlers, databoxes, command boxes) stand
      # on their own and spread well; other menus are drawn as one picture
      # and stay 4:3 in the middle (Yami's own menus are the 16:9 ones)
      def compute_active
        @active = engine? && Yami::Wide.panoramic? && Yami::Features.on?("wide_ui") && Yami::Wide.margin > 0 && battle?
      end

      def battle?
        return false if defined?(Yami::Intro) && Yami::Intro.menu_depth > 0   # its bag, party, summary...
        return true if defined?(Yami::Intro) && !Yami::Intro.state.nil?
        return true if $scene && $scene.class.name.to_s =~ /Battle/
        $game_temp.respond_to?(:in_battle) && $game_temp.in_battle ? true : false
      rescue StandardError
        false
      end

      def track(o); @objs << o if @objs.size < 6000; end
      def track_vp(v); @vps << v unless @vps.any? { |x| x.equal?(v) }; end
      def alive?(o); !(o.disposed? rescue true); end

      # where a part is on the game's screen: [x, y, w, h], or nil when it is
      # not drawn or moves with something else (a smaller viewport)
      def rect_of(o)
        return nil if o.instance_variable_get(:@yami_unclip) || o.instance_variable_get(:@yami_ext) || !(o.visible rescue false)
        vx = 0
        vp = (o.viewport rescue nil)
        if vp
          return nil if vp.instance_variable_get(:@yami_unclip) || !(vp.visible rescue true)
          return nil unless wide_vp?(vp) # inside a smaller viewport: moves with it
          vx = vp.rect.x - vp.ox
        end
        if o.is_a?(Window)
          w = o.width.to_i; h = o.height.to_i
          return nil if w <= 0 || h <= 0
          [vx + o.x, o.y, w, h]
        else
          return nil unless o.respond_to?(:src_rect)
          b = o.bitmap
          return nil if b.nil? || b.disposed? || o.opacity.to_i == 0
          sr = o.src_rect
          zx = o.zoom_x.to_f.abs; zy = o.zoom_y.to_f.abs
          w = sr.width * zx; h = sr.height * zy
          return nil if w <= 0 || h <= 0
          [vx + o.x - o.ox * zx, o.y - o.oy * zy, w, h]
        end
      rescue StandardError
        nil
      end

      # the shift for a part centred at cx: none in the middle, the full
      # margin from a quarter of the way in, smooth in between
      def curve(cx, bw, m)
        t = ((cx - bw / 2.0) / (bw * 0.25)).clamp(-1.0, 1.0)
        (t * m).round
      end

      def set(o, v)
        return if (@shifted[o] || 0) == v
        o.yami_shift = v
        @shifted[o] = v
        @any = true if v != 0
      rescue StandardError
        @shifted[o] = v
      end

      def reset_all
        @shifted.each_key { |o| (o.yami_shift = 0) rescue nil if alive?(o) }
        @shifted.clear
        @any = false
        hide_extensions
      end

      # ---- backgrounds carried on into the sides ------------------------------
      # A full-screen background picture (a battle's, a menu's) stays centred;
      # its own edges, mirrored, continue it into the sides. A mirror image
      # meets the original exactly at the join, so horizons, grass and sky run
      # on without a seam. Two companion sprites (or planes) share the
      # background's bitmap and follow it every frame; the game never sees them.
      def background?(o, bw, bh)
        return false if o.instance_variable_get(:@yami_ext) || o.instance_variable_get(:@yami_unclip)
        return false unless (o.visible rescue false)
        vp = (o.viewport rescue nil)
        return false unless vp && wide_vp?(vp) && (vp.visible rescue true)
        b = (o.bitmap rescue nil)
        return false unless b && !b.disposed?
        file = b.instance_variable_get(:@yami_file)
        # (also while it fades in: the sides fade with it, never pop in later)
        return false if (o.opacity rescue 255).to_i <= 0
        return file ? true : false if o.is_a?(Plane)
        return false unless o.is_a?(Sprite)
        return false if o.mirror || o.zoom_x.to_f <= 0 || (o.angle.to_f != 0 rescue false)
        # covers the whole width (also a bigger, zoomed or panning one)
        zx = o.zoom_x.to_f
        sr = o.src_rect
        left = o.x - o.ox * zx
        wide = sr.width * zx
        unless left <= 2 && left + wide >= bw - 2
          # a battle's background sliding in (Essentials v20/21 slide the
          # backdrop across as the battle opens): carried on too, from wherever
          # its edges are, so the sides never show the battle's 4:3 first
          return false unless file && wide >= bw - 4 && left < bw && left + wide > 0 &&
                              defined?(Yami::Intro) && Yami::Intro.opening?
        end
        h = sr.height * o.zoom_y.to_f.abs
        # fills most of its viewport's height (a battle viewport can be shorter than the screen)
        vh = (vp.rect.height rescue bh)
        return h >= [bh * 0.5, vh * 0.8].min if file
        # drawn, not loaded (a battle intro's black bars, a solid panel): only
        # when solid at both edges - never a see-through text canvas
        h >= bh * 0.15 && opaque_edges?(b, sr, left, zx, bw)
      rescue StandardError
        false
      end

      def opaque_edges?(b, sr, left, zx, bw)
        xs = [sr.x + ((0 - left) / zx).floor, sr.x + ((bw - 1 - left) / zx).floor]
        xs.all? do |x|
          [0.2, 0.5, 0.8].all? do |f|
            y = sr.y + (sr.height * f).to_i
            x >= 0 && x < b.width && y >= 0 && y < b.height && b.get_pixel(x, y).alpha.to_i >= 250
          end
        end
      rescue StandardError
        false
      end

      def companion(o)
        c = o.is_a?(Plane) ? Plane.new(o.viewport) : Sprite.new(o.viewport)
        c.instance_variable_set(:@yami_ext, true)
        c
      end

      def follow(o, c, side, m, bw)
        c.bitmap = o.bitmap unless c.bitmap.equal?(o.bitmap)
        c.z = o.z - 1
        c.visible = true
        c.opacity = o.opacity
        c.blend_type = o.blend_type
        (c.tone = o.tone) rescue nil
        (c.color = o.color) rescue nil
        c.zoom_x = o.zoom_x; c.zoom_y = o.zoom_y
        if o.is_a?(Plane)
          # a tiled background just keeps tiling: shifted by the margin, offset back
          c.ox = o.ox + side * m
          c.oy = o.oy
        else
          # the strip of picture at its edge (the screen's, or its own while
          # it slides in), mirrored outwards to the outer edge of the side
          sr = o.src_rect
          zx = o.zoom_x.to_f
          left = o.x - o.ox * zx
          right = left + sr.width * zx
          if side < 0
            e = [left, 0].max
            sw = [((e + m) / zx).ceil, sr.width].min
            sx = (sr.x + (e - left) / zx).round
            sw = [sw, sr.x + sr.width - sx].min
            c.x = e + m - sw * zx
          else
            e = [right, bw].min
            sw = [((bw + m - e) / zx).ceil, sr.width].min
            sx = [(sr.x + (e - left) / zx).round - sw, sr.x].max
            c.x = e - m
          end
          c.mirror = true
          c.src_rect.set(sx, sr.y, [sw, 1].max, sr.height)
          c.y = o.y
          c.ox = 0
          c.oy = o.oy
        end
        set(c, side * m)
      end

      def extend_backgrounds(m, bw, bh)
        @ext ||= {}.compare_by_identity
        on = Yami::Features.on?("wide_bg")
        seen = {}.compare_by_identity
        if on
          @objs.each do |o|
            next unless (o.is_a?(Sprite) || o.is_a?(Plane)) && background?(o, bw, bh)
            pair = (@ext[o] ||= [companion(o), companion(o)])
            if !pair[0].viewport.equal?(o.viewport)
              pair.each { |c| c.dispose unless c.disposed? }
              pair = @ext[o] = [companion(o), companion(o)]
            end
            follow(o, pair[0], -1, m, bw)
            follow(o, pair[1], 1, m, bw)
            seen[o] = true
          end
        end
        @ext.delete_if do |o, pair|
          next false if seen[o]
          gone = !alive?(o)
          pair.each do |c|
            next if c.disposed?
            gone ? c.dispose : (c.visible = false)
          end
          gone
        end
      rescue StandardError => e
        Yami.log_once("wide_bg", "wide backgrounds: #{e.class}: #{e.message} at #{e.backtrace&.first}")
      end

      def extended?
        extended_count > 0
      end

      def extended_count
        (@ext || {}).count { |_, pr| pr.any? { |c| !c.disposed? && c.visible } }
      end

      def hide_extensions
        @ext&.each_value { |pair| pair.each { |c| c.visible = false unless c.disposed? } }
      end

      # the sprites (and windows) an object keeps in its own variables
      def owned(o, tracked, grouped, depth = 0)
        out = []
        o.instance_variables.each do |iv|
          next if iv == :@yami_ext
          v = o.instance_variable_get(iv)
          vals = v.is_a?(Array) ? v : v.is_a?(Hash) ? v.values : [v]
          vals.each do |x|
            next if x.equal?(o) || !tracked[x] || grouped[x] || out.any? { |y| y.equal?(x) }
            out << x
            out.concat(owned(x, tracked, grouped, depth + 1)) if depth < 2
          end
        end
        out.reject { |x| x.equal?(o) }.uniq(&:object_id)
      rescue StandardError
        []
      end

      # viewports showing a full-screen picture with a full-screen canvas
      # of drawn text over it
      def painted_viewports(bw, bh)
        pics = {}.compare_by_identity
        canv = {}.compare_by_identity
        @objs.each do |o|
          next unless o.is_a?(Sprite) && (o.visible rescue false) && o.opacity.to_i > 0
          next if o.instance_variable_get(:@yami_ext)
          vp = (o.viewport rescue nil)
          next if vp && (vp.instance_variable_get(:@yami_unclip) || !wide_vp?(vp))
          r = rect_of(o)
          next unless r && r[0] <= 4 && r[2] >= bw * 0.9 && r[3] >= bh * 0.8
          key = vp || :screen
          if o.bitmap.instance_variable_get(:@yami_file)
            pics[key] = true
          elsif !canv[key] && !opaque_edges?(o.bitmap, o.src_rect, r[0], o.zoom_x.to_f, bw)
            canv[key] = true
          end
        rescue StandardError
          next
        end
        out = {}.compare_by_identity
        pics.each_key { |k| out[k] = true if canv[k] }
        out
      end

      def sync
        was = @active
        compute_active
        unless @active
          reset_all if @any || was
          return
        end
        m = Yami::Wide.margin
        bw, bh = Yami::Wide.base
        @objs.reject! { |o| !alive?(o) }
        @vps.reject! { |v| !alive?(v) }
        @shifted.delete_if { |o, _| !alive?(o) }
        parts = []
        grouped = {}.compare_by_identity
        # Essentials' windows: one part made of all their sprites
        @objs.each do |o|
          next unless o.is_a?(Window)
          sp = o.instance_variable_get(:@sprites)
          next unless sp.is_a?(Hash)
          members = sp.values.compact
          members.each { |x| grouped[x] = true }
          grouped[o] = true
          next unless (o.visible rescue false)
          vx = 0
          vp = (o.viewport rescue nil)
          if vp
            next if vp.instance_variable_get(:@yami_unclip) || !wide_vp?(vp)
            vx = vp.rect.x - vp.ox
          end
          w = o.width.to_i; h = o.height.to_i
          next if w <= 0 || h <= 0
          parts << [members + [o], vx + o.x, o.y, w, h, vp, true]
        rescue StandardError
          next
        end
        # a part drawn as several sprites held by one (Essentials' party
        # panels: background, HP bar, ball, icon, the text canvas) moves as one
        tracked = {}.compare_by_identity
        @objs.each { |o| tracked[o] = true }
        @objs.each do |o|
          next if grouped[o] || o.is_a?(Plane)
          kids = owned(o, tracked, grouped)
          next if kids.empty?
          members = [o] + kids
          members.each { |x| grouped[x] = true }
          rs = members.map { |x| rect_of(x) }.compact
          next if rs.empty?
          x0 = rs.map { |r| r[0] }.min; y0 = rs.map { |r| r[1] }.min
          x1 = rs.map { |r| r[0] + r[2] }.max; y1 = rs.map { |r| r[1] + r[3] }.max
          parts << [members, x0, y0, x1 - x0, y1 - y0, (o.viewport rescue nil), o.is_a?(Window)]
        rescue StandardError
          next
        end
        # a menu painted as one picture (the boxes in the background art,
        # the text on a full-screen canvas over it - a trainer card, a bag):
        # nothing in it can move without leaving its box, so it stays as made
        painted = painted_viewports(bw, bh)
        # smaller UI viewports (a list, a panel) move as one
        @vps.each do |v|
          next if v.instance_variable_get(:@yami_unclip) || v.instance_variable_get(:@yami_full) || !(v.visible rescue false)
          r = v.rect
          next if r.width >= bw * 0.95
          parts << [[v], r.x, r.y, r.width, r.height, nil, false]
        end
        @objs.each do |o|
          next if grouped[o]
          r = rect_of(o)
          parts << [[o], *r, (o.viewport rescue nil), o.is_a?(Window)] if r
        end
        # biggest first: a part's panel is the smallest bigger part around it
        parts.sort_by! { |p| -(p[3] * p[4]) }
        shifts = Array.new(parts.size)
        parts.each_with_index do |p, i|
          _, x, y, w, h = p
          s = nil
          j = i - 1
          while j >= 0
            q = parts[j]
            # a panel: in the same viewport, bigger, and not a full-screen
            # background (a wide bar counts, unless it is a text box window)
            if q[5].equal?(p[5]) && q[3] * q[4] > w * h &&
               (q[3] < bw * 0.7 || (q[4] < bh * 0.5 && !q[6]))
              ix = [x + w, q[1] + q[3]].min - [x, q[1]].max
              iy = [y + h, q[2] + q[4]].min - [y, q[2]].max
              if ix > 0 && iy > 0 && ix * iy >= PANEL_SHARE * w * h
                s = shifts[j]
                break
              end
            end
            j -= 1
          end
          s = 0 if painted[p[5] || :screen] || (p[5].nil? && !painted.empty?)
          s ||= w >= bw * 0.7 ? 0 : curve(x + w / 2.0, bw, m)
          shifts[i] = s
          p[0].each { |o| set(o, s) }
        end
        extend_backgrounds(m, bw, bh)
      rescue StandardError => e
        Yami.log_once("spread", "wide menus: #{e.class}: #{e.message} at #{e.backtrace&.first}")
      end
    end
  end

  # Windows (the engine's and Essentials' own, which are made of sprites)
  # are registered as they are made; subclasses inherit this.
  if %w[panoramic auto].include?(Yami::Wide.mode) && !Window.instance_variable_get(:@yami_tracked)
    Window.instance_variable_set(:@yami_tracked, true)
    Window.singleton_class.prepend(Module.new do
      def new(*a, &b)
        o = super
        Yami::Wide::Spread.track(o) if Yami::Wide.panoramic? && !Yami::Wide.map_caller?
        o
      end
    end)
  end

  # --- 4:3 menus: side panels ---------------------------------------------------
  # With wide menus off, a full-screen menu or battle leaves the sides to the
  # blurred art. "Menu sides: Side panels" puts two glass panels there: the
  # party on the left (Pokémon games), time and play time on the right.
  module Yami::Wide::Wings
    @vps = nil
    @tick = 0
    class << self
      def wanted?
        Yami::Wide.panoramic? && !Yami::Wide::Spread.active? && Yami::Wide.margin >= 70 &&
          !Yami::Wide::Layers.map_shown_cached? && $scene && !$scene.class.name.to_s.include?("Scene_Map") &&
          Yami.cfg("menu_sides", "art") == "panels"
      end

      def party
        t = (defined?($player) && $player) || (defined?($Trainer) && $Trainer)
        p = t && t.respond_to?(:party) ? t.party : nil
        p.is_a?(Array) ? p.compact.first(6) : []
      rescue StandardError
        []
      end

      def build
        m = Yami::Wide.margin
        h = Graphics.yami_height
        @vps = [0, Graphics.yami_width - m].map do |x|
          v = Viewport.allocate
          v.send(:yami_vp_init, x, 0, m, h)
          Yami::Wide::Layers.unclip(v)
          v.z = 99_000
          sp = Sprite.new(v)
          sp.bitmap = Bitmap.new(m, h)
          [v, sp]
        end
      end

      def text(b, x, y, w, str, size, color, align = 0)
        b.font.size = size
        b.font.color = color
        b.draw_text(x, y, w, size + 6, str, align)
      end

      def panel(b, x, y, w, h)
        b.fill_rect(x, y, w, h, Color.new(255, 255, 255, 28))
        b.fill_rect(x, y, w, 1, Color.new(255, 255, 255, 70))
      end

      def draw
        m = Yami::Wide.margin
        h = Graphics.yami_height
        ink = Color.new(240, 242, 250)
        mist = Color.new(156, 166, 194)
        # left: the party
        b = @vps[0][1].bitmap
        b.clear
        list = party
        unless list.empty?
          pad = 8
          row = [(h - 2 * pad) / 6, 44].min
          list.each_with_index do |pk, i|
            y = pad + i * row
            panel(b, pad, y, m - 2 * pad, row - 6)
            name = (pk.name rescue "?").to_s
            lv = (pk.level rescue nil)
            text(b, pad + 6, y + 2, m - 2 * pad - 12, name, 13, ink)
            text(b, pad + 6, y + 2, m - 2 * pad - 12, lv ? "Lv.#{lv}" : "", 11, mist, 2)
            hp = (pk.hp rescue nil); tot = (pk.totalhp rescue nil)
            if hp && tot && tot > 0
              bw = m - 2 * pad - 12
              b.fill_rect(pad + 6, y + row - 14, bw, 4, Color.new(255, 255, 255, 40))
              f = (hp.to_f / tot).clamp(0, 1)
              col = f > 0.5 ? Color.new(80, 220, 140) : (f > 0.2 ? Color.new(240, 200, 60) : Color.new(240, 80, 90))
              b.fill_rect(pad + 6, y + row - 14, (bw * f).round, 4, col)
            end
          end
        end
        # right: time and play time
        b = @vps[1][1].bitmap
        b.clear
        panel(b, 8, 8, m - 16, 64)
        text(b, 8, 14, m - 16, Time.now.strftime("%H:%M"), 22, ink, 1)
        secs = Graphics.frame_count.to_i / [Graphics.frame_rate.to_i, 1].max
        text(b, 8, 44, m - 16, format("Played %d:%02d", secs / 3600, secs / 60 % 60), 11, mist, 1)
      rescue StandardError => e
        Yami.log_once("wings", "side panels: #{e.class}: #{e.message}")
      end

      def sync
        if wanted?
          build unless @vps
          @vps.each { |v, _| v.visible = true }
          @tick -= 1
          if @tick <= 0
            @tick = 30
            draw
          end
        elsif @vps
          @vps.each { |v, _| v.visible = false }
        end
      rescue StandardError => e
        Yami.log_once("wings2", "side panels: #{e.class}: #{e.message}")
        @vps = nil
      end
    end
  end
  Yami.on_tick { Yami::Wide::Spread.sync; Yami::Wide::Wings.sync }

  # --- after the game's scripts are loaded ------------------------------------
  Yami.once_when(-> { defined?(Game_Player) && defined?(Game_Map) }) do
    Yami::OldEss.apply # must settle the real size first
    rw = Graphics.yami_width
    rh = Graphics.height
    essentials = defined?(Settings) && Settings.const_defined?(:SCREEN_WIDTH)
    # Older Essentials has its own camera code: never apply the stock RMXP patches to it.
    essentials_old = !essentials && %i[DEFAULTSCREENWIDTH PBSpecies PokeBattle_Pokemon PokemonSystem]
                                      .any? { |c| Object.const_defined?(c) }
    silence = ->(&blk) { v = $VERBOSE; $VERBOSE = nil; blk.call; $VERBOSE = v }

    # Older Essentials (v15-v18): screen size lives in top-level constants, and
    # its Sprite_Resizer may redefine Graphics.width/height in Ruby.
    Yami::Wide.claim!

    if essentials
      if !Yami::Wide.panoramic?
        silence.call { Settings.send(:remove_const, :SCREEN_WIDTH); Settings.const_set(:SCREEN_WIDTH, rw) }
      end
      if Game_Player.const_defined?(:SCREEN_CENTER_X) && defined?(Game_Map::TILE_WIDTH)
        xs = defined?(Game_Map::X_SUBPIXELS) ? Game_Map::X_SUBPIXELS : 4
        silence.call do
          Game_Player.send(:remove_const, :SCREEN_CENTER_X)
          Game_Player.const_set(:SCREEN_CENTER_X, ((rw / 2) - (Game_Map::TILE_WIDTH / 2)) * xs)
        end
      end
    elsif essentials_old
      # Its camera reads Graphics.width (now the real width) — nothing to patch.
    elsif Game_Player.const_defined?(:CENTER_X) && Game_Player.const_defined?(:CENTER_Y)
      # Stock RMXP camera assumes a 20x15 tile screen. (Only games that still
      # have it: this hook can run while Essentials is loading, before
      # anything identifies it as Essentials.)
      if Game_Player.const_defined?(:CENTER_X)
        silence.call do
          Game_Player.send(:remove_const, :CENTER_X)
          Game_Player.const_set(:CENTER_X, ((rw / 2) - 16) * 4)
        end
      end
      Game_Map.class_eval do
        def scroll_right(distance)
          @display_x = [@display_x + distance, [(width * 128) - (Graphics.yami_width * 4), 0].max].min
        end
        def scroll_down(distance)
          @display_y = [@display_y + distance, [(height * 128) - (Graphics.yami_height * 4), 0].max].min
        end
      end
      Game_Player.class_eval do
        def center(x, y)
          max_x = [($game_map.width * 128) - (Graphics.yami_width * 4), 0].max
          max_y = [($game_map.height * 128) - (Graphics.yami_height * 4), 0].max
          $game_map.display_x = [0, [x * 128 - Game_Player::CENTER_X, max_x].min].max
          $game_map.display_y = [0, [y * 128 - Game_Player::CENTER_Y, max_y].min].max
        end
      end
    end

    Yami.log("widescreen #{Yami::Wide.mode}: #{rw}x#{rh} (base #{Yami::Wide.base.inspect})")
  end
end

# =============================================================================
#  Graphics warm-up: read tileset / autotile / character files once in the
#  background so the first map load doesn't wait on storage.
# =============================================================================
if Yami.flag("warm_graphics") && Yami.cfg("mode") != "optimize"
  Thread.new do
    begin
      sleep 0.5 until ($yami_boot_frames || 0) >= 300
      budget = 256 * 1024 * 1024
      used = 0
      %w[Tilesets Autotiles Characters Panoramas Fogs].each do |sub|
        Dir.glob(File.join(Yami.game_dir, "Graphics", sub, "**", "*")).each do |f|
          next unless File.file?(f)
          sz = File.size(f)
          break if used + sz > budget
          File.open(f, "rb") { |io| io.read(1 << 20) while !io.eof? }
          used += sz
          Thread.pass
        end
      end
    rescue StandardError
    end
  end.priority = -3
end

unless Yami.cfg("mode") == "optimize"
  Yami::OptMaps.load_manifest
  # Stream maps only once the game is up, so it never competes with boot I/O
  # (games on SD cards go through a slow FUSE layer).
  $yami_boot_frames = 0
  Yami.on_tick { $yami_boot_frames += 1 }
  Yami.once_when(-> { $yami_boot_frames >= 180 }) { Yami::MapCache.start }
end
# =============================================================================
#  Player features: instant text, cheats, minimap
# =============================================================================
# The player screen writes a small control file (key=value lines) whenever a
# quick-menu switch changes; read a few times a second with IO.read (outside
# the game's Windows file layer). The launch settings are the defaults.
module Yami
  module Features
    STATE = {
      "instant_text" => Yami.flag("instant_text"),
      "minimap" => Yami.flag("minimap"),
      "wide_ui" => Yami.cfg("wide_ui", "true") == "true",
      "wide_bg" => Yami.cfg("wide_bg", "true") == "true",
      "yami_menus" => Yami.cfg("yami_menus", "true") == "true",
    }
    LOOK_KEYS = %w[look_scaling look_integer look_shader look_intensity].freeze
    @raw = nil
    @next = 0
    @look = nil

    module_function

    def on?(k); STATE[k] ? true : false; end

    # Shiny odds from the game settings: 1 in N for Pokémon created from now
    # on, or nil for the game's own.
    def shiny_odds
      n = Yami.cfg("shiny_odds", "0").to_i
      n >= 128 ? n : nil
    end

    def poll
      return if (@next -= 1) > 0
      @next = 10
      path = Yami.cfg("control_file")
      return unless path
      raw = (IO.read(path) rescue nil)
      return if raw.nil? || raw == @raw
      @raw = raw
      look = {}
      raw.each_line do |l|
        k, v = l.strip.split("=", 2)
        next unless k && v
        if k == "state_cmd"
          Yami::SaveStates.request(v)
        elsif k == "report_cmd"
          Yami::Inspector.request(v)
        elsif k == "record_cmd"
          Yami::Recorder.request(v)
        elsif STATE.key?(k)
          STATE[k] = v == "true"
        elsif LOOK_KEYS.include?(k)
          look[k] = v
        end
      end
      apply_look(look) unless look.empty?
    rescue StandardError => e
      Yami.log("features: #{e.class}: #{e.message}")
    end

    # The in-game menu's Look: scaling, pixel-perfect fit and shader, live.
    # The first values are the ones the game started with.
    def apply_look(look)
      if @look.nil?
        @look = look
        return
      end
      return if look == @look
      old = @look
      @look = look
      if look["look_scaling"] != old["look_scaling"] && Graphics.respond_to?(:smooth_scaling=)
        Graphics.smooth_scaling = look["look_scaling"].to_i
      end
      if look["look_integer"] != old["look_integer"] && Graphics.respond_to?(:integer_scaling=)
        Graphics.integer_scaling = look["look_integer"] == "true"
      end
      if (look["look_shader"] != old["look_shader"] || look["look_intensity"] != old["look_intensity"]) &&
         Graphics.respond_to?(:yami_post_shader)
        Graphics.yami_post_shader(look["look_shader"].to_s, (look["look_intensity"] || 1).to_f)
      end
      Yami.log("look: scaling #{look['look_scaling']}, pixel perfect #{look['look_integer']}, shader #{File.basename(look['look_shader'].to_s)}")
    end

    def tick
      poll
    end
  end

  # Shiny odds (game setting): decided once, when a Pokémon is created, so
  # Pokémon you already have stay as they are (Essentials up to v18 works
  # shininess out from the ID on every check). Wrapped once the scripts have
  # loaded (captured original, not prepend).
  module ShinyOdds
    module_function

    def install
      return if @done
      return unless defined?($scene) && $scene
      @done = true
      return unless Yami::Features.shiny_odds
      klass, var = if defined?(::PokeBattle_Pokemon) then [::PokeBattle_Pokemon, :@shinyflag]
                   elsif defined?(::Pokemon) && ::Pokemon.method_defined?(:shiny?) then [::Pokemon, :@shiny]
                   end
      return unless klass
      orig = klass.instance_method(:initialize)
      klass.send(:define_method, :initialize) do |*a, &b|
        r = orig.bind_call(self, *a, &b)
        odds = Yami::Features.shiny_odds
        instance_variable_set(var, true) if odds && rand(odds).zero?
        r
      end
      Yami.log("shiny odds: 1 in #{Yami::Features.shiny_odds} (#{klass})")
    end
  end

  # Dialogue at once: while a message is typing out, skip ahead each frame,
  # exactly as pressing the confirm button does (pauses inside a message and
  # the wait for the button still work). Essentials' message window.
  module InstantText
    module_function

    def install
      return true if @done
      return false unless defined?($scene) && $scene
      @done = true
      return true unless defined?(::Window_AdvancedTextPokemon)
      k = ::Window_AdvancedTextPokemon
      return true unless k.method_defined?(:skipAhead) && k.method_defined?(:busy?)
      orig = k.instance_method(:update)
      k.send(:define_method, :update) do |*a, &b|
        r = orig.bind_call(self, *a, &b)
        if Yami::Features.on?("instant_text") && busy? && !(respond_to?(:pausing?) && pausing?) &&
           !(respond_to?(:letterbyletter) && !letterbyletter)
          skipAhead rescue nil
        end
        r
      end
      Yami.log("instant text: Essentials message window")
      true
    end
  end

  # A small map of the current area in the top-right corner: walkable
  # ground, water, grass, the player.
  module Minimap
    RADIUS = 6              # tiles shown each way from the player: always 13 x 13
    MARGIN = 8
    CELLS_PER_FRAME = 600   # building work per frame, spread so it never stutters
    INK   = [16, 12, 24, 255].pack("C4")
    PAPER = Color.new(8, 8, 12, 215)
    module_function

    def screen_w
      Graphics.respond_to?(:yami_native_width) ? Graphics.yami_native_width : Graphics.width
    end

    def visible_now?
      return false unless Yami::Features.on?("minimap")
      return false unless defined?(::Scene_Map) && $scene.is_a?(::Scene_Map) && $game_map && $game_player
      if defined?(Yami::Wide::Layers) && Yami::Wide.panoramic?
        return Yami::Wide::Layers.map_shown_cached? rescue true
      end
      true
    end

    def sprites = [@frame, @sprite, @over]

    def tick
      unless visible_now?
        sprites.each { |s| s.visible = false if s && !s.disposed? }
        return
      end
      build_start if @map_id != $game_map.map_id || @data_id != $game_map.data.object_id
      build_step if @building
      show
    rescue StandardError => e
      Yami.log("minimap: #{e.class}: #{e.message}") unless @logged
      @logged = true
    end

    def viewport
      if @vp.nil? || @vp.disposed?
        @vp = Viewport.new(0, 0, screen_w, Graphics.respond_to?(:yami_native_height) ? Graphics.yami_native_height : Graphics.height)
        @vp.z = 90_000
        @vp.yami_unclipped = true if @vp.respond_to?(:yami_unclipped=)
        @vp.instance_variable_set(:@yami_overlay, true)
      end
      @vp
    end

    # The whole map is drawn once, 1:1, every tile a tiny copy of the real
    # one (6x6, or 4x4 on huge maps): the tiles the map uses are shrunk on
    # the GPU into one strip and read back once; each stack of layers is
    # composed once per distinct stack; walls are dimmed; ink lines trace
    # where you can and can't walk, with a soft shadow under walls.
    # The window then just slides over it, following the player.
    def build_start
      m = $game_map
      @map_id = m.map_id
      @data_id = m.data.object_id
      @w = m.width
      @h = m.height
      @t = @w * @h > 90_000 ? 6 : 8          # px per tile
      @pix = "\0".b * (@w * @t * @h * @t * 4)
      @walk = Array.new(@w * @h, true)
      @row = 0
      @ids = {}
      @tiles = {}
      @stacks = {}
      @phase = :scan
      @building = true
      @neutral = (defined?(::PBTerrain) && ::PBTerrain.const_defined?(:Neutral)) ? ::PBTerrain::Neutral : nil
    end

    def build_step
      case @phase
      when :scan then scan_rows
      when :sample then sample_tiles
      when :compose then compose_rows
      when :ink then ink_rows
      end
    end

    def rows_per_frame = [CELLS_PER_FRAME / [@w, 1].max, 1].max

    def scan_rows
      data = $game_map.data
      stop = [@row + rows_per_frame * 3, @h].min
      (@row...stop).each do |y|
        @w.times do |x|
          3.times do |z|
            id = data[x, y, z]
            @ids[id] = true if id && id >= 48 && !@ids.key?(id)
          end
        end
      end
      @row = stop
      return if @row < @h
      @row = 0
      @order = @ids.keys
      @phase = :sample
      @sampled = 0
    end

    def borrow(kind, name)
      return nil if name.nil? || name.empty?
      if defined?(::RPG::Cache) && ::RPG::Cache.respond_to?(kind)
        b = ::RPG::Cache.send(kind, name)
        @borrowed << b if b && b.respond_to?(:addRef)   # counted: give it back after
        return b
      end
      nil
    rescue StandardError
      nil
    end

    def sample_tiles
      if @sampled == 0
        @borrowed = []
        @strip.dispose if @strip && !@strip.disposed?
        @strip = Bitmap.new([@order.size * 4, 4].max, 4)
        @ts_bmp = borrow(:tileset, $game_map.tileset_name)
        @at_bmps = ($game_map.autotile_names || []).map { |n| borrow(:autotile, n) }
      end
      stop = [@sampled + 96, @order.size].min
      (@sampled...stop).each do |i|
        src, rect = tile_source(@order[i])
        next unless src && !src.disposed?
        @strip.stretch_blt(Rect.new(i * 4, 0, 4, 4), src, rect) rescue nil
      end
      @sampled = stop
      return if @sampled < @order.size
      raw = (@strip.raw_data rescue nil)
      if raw && raw.bytesize >= @order.size * 64
        w = @strip.width
        @order.each_with_index do |id, i|
          r = g = b = a = 0
          4.times do |yy|
            4.times do |xx|
              o = (yy * w + i * 4 + xx) * 4
              pa = raw.getbyte(o + 3)
              r += raw.getbyte(o) * pa; g += raw.getbyte(o + 1) * pa; b += raw.getbyte(o + 2) * pa; a += pa
            end
          end
          @tiles[id] = a > 0 ? [r / a, g / a, b / a, a / (16 * 255.0)] : nil
        end
      end
      @borrowed.each { |bm| bm.dispose rescue nil }
      @borrowed = []
      @strip.dispose
      @strip = nil
      @phase = :compose
      @row = 0
    end

    def tile_source(id)
      if id >= 384
        return [nil, nil] unless @ts_bmp
        t = id - 384
        [@ts_bmp, Rect.new((t % 8) * 32, (t / 8) * 32, 32, 32)]
      else
        b = @at_bmps[id / 48 - 1]
        return [nil, nil] unless b
        # the autotile's plain middle piece (small one-tile autotiles: itself)
        b.height <= 32 ? [b, Rect.new(0, 0, 32, 32)] : [b, Rect.new(32, 64, 32, 32)]
      end
    end

    WALK  = [96, 96, 112]
    WALL  = [40, 40, 52]
    WATER = [52, 96, 170]
    GRASS = [52, 112, 70]

    def kind(tag)
      return nil if tag.nil? || tag == 0
      if defined?(::GameData::TerrainTag)
        d = ::GameData::TerrainTag.try_get(tag)
        return :water if d && d.respond_to?(:can_surf) && d.can_surf
        return :grass if d && d.respond_to?(:land_wild_encounters) && d.land_wild_encounters
      elsif defined?(::PBTerrain)
        return :water if ::PBTerrain.respond_to?(:isSurfable?) && ::PBTerrain.isSurfable?(tag)
        return :grass if ::PBTerrain.respond_to?(:isGrass?) && ::PBTerrain.isGrass?(tag)
      end
      nil
    rescue StandardError
      nil
    end

    def shade(c, f) = [(c[0] * f).clamp(0, 255).to_i, (c[1] * f).clamp(0, 255).to_i, (c[2] * f).clamp(0, 255).to_i]
    def px(c) = [c[0], c[1], c[2], 255].pack("C4")

    # A cell as pixel art: one flat colour from the real tiles (snapped to
    # steps, so neighbouring areas merge into clean shapes) and a small
    # drawn mark for grass and water. Cached: there are few distinct cells.
    def cell(col, walk, look)
      @stacks[[col, walk, look]] ||= begin
        t = @t
        base = px(col)
        s = base * (t * t)
        put = ->(x, y, c) { s[(y * t + x) * 4, 4] = c if x < t && y < t }
        if look == :grass
          d = px(shade(col, 0.72))
          [[1, 2], [0, 3], [2, 3], [4, 4], [3, 5], [5, 5]].each { |x, y| put.(x * t / 6, y * t / 6, d) }
        elsif look == :water
          l = px(shade(col, 1.28))
          [[1, 1], [2, 1], [3, 4], [4, 4]].each { |x, y| put.(x * t / 6, y * t / 6, l) }
        end
        s
      end
    end

    def snap(v) = ((v.clamp(0, 255) + 12) / 24 * 24).clamp(0, 255).to_i

    def compose_rows
      m = $game_map
      data = m.data
      pas = m.passages
      pri = m.priorities
      tags = m.terrain_tags
      t = @t
      stride = @w * t * 4
      stop = [@row + rows_per_frame, @h].min
      (@row...stop).each do |y|
        @w.times do |x|
          walk = true
          look = nil
          cr = cg = cb = ca = 0.0
          2.downto(0) do |z|                     # colour: every layer, top down, like the game draws them
            id = data[x, y, z]
            next if id.nil? || id == 0
            c = @tiles[id] or next
            next if ca >= 0.97
            k = (1.0 - ca) * c[3]
            cr += k * c[0]; cg += k * c[1]; cb += k * c[2]; ca += k
          end
          2.downto(0) do |z|                     # walking: the game's own rule
            id = data[x, y, z]
            next if id.nil? || id == 0
            tg = tags ? tags[id] : 0
            next if @neutral && tg == @neutral
            look ||= kind(tg)
            if (pas[id] & 0x0f) == 0x0f
              walk = false
              break
            end
            break if pri[id] == 0
          end
          @walk[y * @w + x] = walk
          col = if ca > 0.05
                  r, g, b = cr / ca, cg / ca, cb / ca
                  l = (r + g + b) / 3.0                          # a little more colour
                  r = l + (r - l) * 1.3; g = l + (g - l) * 1.3; b = l + (b - l) * 1.3
                  f = walk ? 1.12 : 0.62                         # paths forward, walls back
                  [snap(r * f), snap(g * f), snap(b * f)]
                else
                  !walk ? (look == :water ? WATER : WALL) : (look == :water ? WATER : look == :grass ? GRASS : WALK)
                end
          blk = cell(col, walk, look)
          o = (y * t) * stride + x * t * 4
          t.times { |yy| @pix[o + yy * stride, t * 4] = blk.byteslice(yy * t * 4, t * 4) }
        end
      end
      @row = stop
      return if @row < @h
      @row = 0
      @phase = :ink
    end

    # Ink where walkable meets blocked; a soft shadow under the wall above.
    def ink_rows
      t = @t
      stride = @w * t * 4
      stop = [@row + rows_per_frame, @h].min
      (@row...stop).each do |y|
        @w.times do |x|
          o = (y * t) * stride + x * t * 4
          unless @walk[y * @w + x]
            if y > 0 && @walk[(y - 1) * @w + x]               # light catching the top of a wall
              t.times do |i|
                q = o + i * 4
                r, g, b, a = @pix.byteslice(q, 4).unpack("C4")
                @pix[q, 4] = [[r + 40, 255].min, [g + 40, 255].min, [b + 40, 255].min, a].pack("C4")
              end
            end
            next
          end
          up = y > 0 && !@walk[(y - 1) * @w + x]
          if up
            t.times { |i| @pix[o + i * 4, 4] = INK }
            t.times do |i|                               # second row: shadow
              q = o + stride + i * 4
              r, g, b, a = @pix.byteslice(q, 4).unpack("C4")
              @pix[q, 4] = [r * 3 / 5, g * 3 / 5, b * 3 / 5, a].pack("C4")
            end
          end
          t.times { |i| @pix[o + (t - 1) * stride + i * 4, 4] = INK } if y + 1 < @h && !@walk[(y + 1) * @w + x]
          t.times { |i| @pix[o + i * stride, 4] = INK } if x > 0 && !@walk[y * @w + x - 1]
          t.times { |i| @pix[o + i * stride + (t - 1) * 4, 4] = INK } if x + 1 < @w && !@walk[y * @w + x + 1]
        end
      end
      @row = stop
      finish if @row >= @h
    end

    def finish
      @building = false
      @phase = nil
      @stacks = {}
      @tiles = {}
      @bmp.dispose if @bmp && !@bmp.disposed?
      bw = @w * @t
      bh = @h * @t
      @bmp = Bitmap.new(bw, bh)
      if @bmp.respond_to?(:raw_data=)
        @bmp.raw_data = @pix
      else
        bh.times do |y|                              # runs of one colour per call
          x = 0
          while x < bw
            c = @pix[(y * bw + x) * 4, 4]
            x2 = x
            x2 += 1 while x2 + 1 < bw && @pix[(y * bw + x2 + 1) * 4, 4] == c
            r, g, b, al = c.unpack("C4")
            @bmp.fill_rect(x, y, x2 - x + 1, 1, Color.new(r, g, b, al))
            x = x2 + 1
          end
        end
      end
      @pix = nil
      make_sprites
      @sprite.bitmap = @bmp
    end

    def view = (2 * RADIUS + 1) * @t

    def make_sprites
      v = view
      if @frame.nil? || @frame.disposed? || @frame.bitmap.width != v + 4
        sprites.each { |s| s.dispose if s && !s.disposed? }
        @frame = Sprite.new(viewport)
        fb = Bitmap.new(v + 4, v + 4)
        fb.fill_rect(0, 0, v + 4, v + 4, Color.new(0, 0, 0, 170))           # ink border
        fb.fill_rect(1, 1, v + 2, v + 2, Color.new(255, 255, 255, 60))      # glass edge
        fb.fill_rect(2, 2, v, v, PAPER)
        [[0, 0], [v + 3, 0], [0, v + 3], [v + 3, v + 3]].each { |cx, cy| fb.fill_rect(cx, cy, 1, 1, Color.new(0, 0, 0, 0)) }
        @frame.bitmap = fb
        @frame.z = 0
        @sprite = Sprite.new(viewport)
        @sprite.z = 1
        @over = Sprite.new(viewport)
        @over.bitmap = Bitmap.new(v, v)
        @over.z = 2
      end
    end

    def tile_pos(ch)
      if ch.respond_to?(:real_x) && ch.real_x
        [ch.real_x / 128.0, ch.real_y / 128.0]
      else
        [ch.x.to_f, ch.y.to_f]
      end
    end

    def show
      return unless @sprite && !@sprite.disposed? && @sprite.bitmap
      t = @t
      v = view
      fx = screen_w - v - 4 - MARGIN
      fy = MARGIN
      @frame.x = fx; @frame.y = fy; @frame.visible = true
      px, py = tile_pos($game_player)
      left = ((px + 0.5) * t - v / 2.0).round
      top = ((py + 0.5) * t - v / 2.0).round
      sx = [left, 0].max; sy = [top, 0].max
      ex = [left + v, @w * t].min; ey = [top + v, @h * t].min
      if ex > sx && ey > sy
        @sprite.src_rect = Rect.new(sx, sy, ex - sx, ey - sy)
        @sprite.x = fx + 2 + (sx - left)
        @sprite.y = fy + 2 + (sy - top)
        @sprite.visible = true
      else
        @sprite.visible = false
      end
      draw_marks(px, py) if (Yami.frame_no % 3) == 0 || !@over.visible
      @over.x = fx + 2; @over.y = fy + 2; @over.visible = true
    end

    # NPCs as warm dots, the player as an arrow pointing where they face.
    def draw_marks(px, py)
      b = @over.bitmap
      b.clear
      t = @t
      v = view
      half = v / 2.0
      evs = ($game_map.events rescue nil) || {}
      dot = Color.new(255, 214, 120)
      evs.each_value do |ev|
        next if (ev.character_name.to_s.empty? rescue true)
        next if ev.instance_variable_get(:@erased)
        ex, ey = tile_pos(ev)
        cx = (half + (ex - px) * t).round
        cy = (half + (ey - py) * t).round
        next if cx < 1 || cy < 1 || cx > v - 2 || cy > v - 2
        b.fill_rect(cx - 1, cy - 1, 3, 3, Color.new(0, 0, 0, 200))
        b.fill_rect(cx, cy, 1, 1, dot)
        b.fill_rect(cx - 1, cy, 3, 1, dot); b.fill_rect(cx, cy - 1, 1, 3, dot)
      end
      blink = (Yami.frame_no / 20) % 2 == 0
      arrow(b, half.floor, half.floor, ($game_player.direction rescue 2), Color.new(255, 255, 255, blink ? 255 : 200))
    end

    # a 5-wide, 3-tall arrowhead, outlined in ink
    def arrow(b, cx, cy, dir, col)
      ink = Color.new(0, 0, 0, 220)
      [[-1, 0], [1, 0], [0, -1], [0, 1]].each { |dx, dy| arrow_shape(b, cx + dx, cy + dy, dir, ink) }
      arrow_shape(b, cx, cy, dir, col)
    end

    def arrow_shape(b, cx, cy, dir, c)
      3.times do |i|                       # i = 0 at the tip
        w = 1 + 2 * i
        case dir
        when 8 then b.fill_rect(cx - i, cy - 1 + i, w, 1, c)
        when 4 then b.fill_rect(cx - 1 + i, cy - i, 1, w, c)
        when 6 then b.fill_rect(cx + 1 - i, cy - i, 1, w, c)
        else        b.fill_rect(cx - i, cy + 1 - i, w, 1, c)
        end
      end
    end
  end

end

# -----------------------------------------------------------------------------
# Save states: the whole game state (what the game's own save writes: map,
# player, party, bag, switches, variables, running events), any time on the
# map, in 4 slots. Restored the way the game's own load does it.
# -----------------------------------------------------------------------------
module Yami
  module SaveStates
    SLOTS = 4
    # globals that make up a game: RMXP's $game_*, Essentials' (all versions)
    KEEP = /\A\$(game_|Pokemon|Trainer\z|player\z|bag\z|stats\z|MapFactory\z|map_factory\z|PokemonGlobal\z)/
    SKIP = /\A\$(game_temp|PokemonTemp|game_temp_|PokemonEncounters)/
    module_function

    def dir
      d = File.join(Yami.cfg("save_dir").to_s, ".states")
      Dir.mkdir(d) unless File.directory?(d)
      d
    end

    def path(n, ext) = File.join(dir, "slot#{n}.#{ext}")

    # "save:2:17" (action, slot, sequence number from the menu)
    def request(v)
      act, slot, seq = v.to_s.split(":")
      return if seq.nil? || seq == @seq
      @seq = seq
      @pending = [act, slot.to_i.clamp(1, SLOTS)]
    end

    def say(msg)
      @n = (@n || 0) + 1
      Yami.status("state_msg", "#{@n}|#{msg}")
      Yami.log("save state: #{msg}")
    end

    def tick
      @ready = true
      return unless @pending
      act, slot = @pending
      on_map = defined?(::Scene_Map) && $scene.is_a?(::Scene_Map)
      # saving needs the map; loading also works from the title screen (like
      # an emulator), once the game's database exists
      unless on_map || (act == "load" && $scene && defined?(::Scene_Map) && database_ready)
        say(act == "load" ? "start the game first (title screen), then load" : "only on the map: not in battles or menus")
        @pending = nil
        return
      end
      @pending = nil
      act == "load" ? load(slot) : save(slot)
    rescue StandardError => e
      say("failed: #{e.class}: #{e.message[0, 80]}")
    end

    # The database RMXP's title screen loads: a state loaded from the title
    # needs it, and some games only read it when a game starts.
    DATABASE = %w[actors classes skills items weapons armors enemies troops states
                  animations tilesets common_events system].freeze

    def database_ready
      DATABASE.each do |n|
        g = "$data_#{n}"
        next if eval(g)
        f = "Data/#{n.split("_").map(&:capitalize).join}.rxdata"
        $__yami_state_v = (load_data(f) rescue nil)
        eval("#{g} = $__yami_state_v") if $__yami_state_v
      end
      $__yami_state_v = nil
      !$data_tilesets.nil? && !$data_system.nil?
    rescue StandardError
      false
    end

    def names
      global_variables.map(&:to_s).select { |g| g =~ KEEP && g !~ SKIP }
    end

    def save(slot)
      data = {}
      skipped = []
      names.each do |g|
        v = eval(g)
        next if v.nil?
        begin
          Marshal.dump(v)
          data[g] = v
        rescue StandardError
          skipped << g
        end
      end
      map = ($game_map.respond_to?(:map_id) ? $game_map.map_id : 0) rescue 0
      mapname = (pbGetMapNameFromId(map) rescue nil) || ((load_data("Data/MapInfos.rxdata")[map].name rescue nil)) || "Map #{map}"
      meta = { "time" => Time.now.to_i, "frames" => Graphics.frame_count, "map" => map, "map_name" => mapname.to_s }
      tmp = path(slot, "tmp")
      IO.binwrite(tmp, Marshal.dump([meta, data]))
      File.rename(tmp, path(slot, "yst"))
      IO.write(path(slot, "txt"), "#{meta["time"]}\n#{meta["map_name"]}\n")
      begin
        snap = Graphics.snap_to_bitmap
        snap.to_file(path(slot, "png")) if snap.respond_to?(:to_file)
        snap.dispose
      rescue StandardError
      end
      Yami.log("save state #{slot}: #{data.size} parts#{skipped.empty? ? "" : ", skipped #{skipped.join(" ")}"}")
      say("saved to slot #{slot}")
    end

    def load(slot)
      f = path(slot, "yst")
      return say("slot #{slot} is empty") unless File.exist?(f)
      meta, data = Marshal.load(IO.binread(f))
      data.each do |g, v|
        next unless g =~ KEEP
        $__yami_state_v = v
        eval("#{g} = $__yami_state_v")
      end
      $__yami_state_v = nil
      Graphics.frame_count = meta["frames"] if meta["frames"]
      # what a fresh load sets up again
      $game_temp = ::Game_Temp.new if defined?(::Game_Temp)
      $PokemonTemp = ::PokemonTemp.new if defined?(::PokemonTemp) && $PokemonTemp
      $game_map = $MapFactory.map if defined?($MapFactory) && $MapFactory.respond_to?(:map)
      $game_map = $map_factory.map if defined?($map_factory) && $map_factory.respond_to?(:map)
      ($game_map.need_refresh = true) rescue nil
      ($game_player.center($game_player.x, $game_player.y)) rescue nil
      ($game_system.bgm_play($game_system.playing_bgm)) rescue nil
      ($game_system.bgs_play($game_system.playing_bgs)) rescue nil
      $scene = ::Scene_Map.new
      say("loaded slot #{slot}")
    end
  end
end

# -----------------------------------------------------------------------------
# Essentials' own WeakRef (its bitmap cache) finds objects by id with
# ObjectSpace._id2ref and relies on a finalizer removing dead ids. Ruby 1.8 ran
# finalizers during GC; Ruby 3 runs them later, so for a moment a freed bitmap
# is still "alive" and _id2ref raises "is recycled object" (RefError) out of
# the cache: in Xenoverse that ends the main loop. Ask Ruby directly instead:
# alive only if the object really is, and a dead one reads as nil.
# -----------------------------------------------------------------------------
module Yami
  module WeakRefFix
    module_function

    def game_weakref?
      defined?(::WeakRef) && ::WeakRef.method_defined?(:__getobj__) &&
        (::WeakRef.instance_method(:__getobj__).source_location || []).first.to_s !~ %r{/lib/ruby/[^/]+/weakref\.rb\z}
    end

    def install
      k = ::WeakRef
      return if k.instance_variable_get(:@yami_fixed)
      k.instance_variable_set(:@yami_fixed, true)
      get = k.instance_method(:__getobj__)
      alive = k.method_defined?(:weakref_alive?) ? k.instance_method(:weakref_alive?) : nil
      k.send(:define_method, :__getobj__) do
        begin
          Yami.quiet { get.bind_call(self) }
        rescue RangeError, StandardError => e
          raise unless e.is_a?(RangeError) || e.class.name.to_s =~ /RefError/
          nil
        end
      end
      k.send(:define_method, :weakref_alive?) do
        id = instance_variable_get(:@__id)
        if id
          begin
            o = Yami.quiet { ObjectSpace._id2ref(id) }
            next false if o.respond_to?(:disposed?) && o.disposed?
          rescue RangeError, ArgumentError
            next false
          end
        end
        alive ? alive.bind_call(self) : true
      end
      Yami.log("Essentials WeakRef: alive checks made exact for Ruby 3 (bitmap cache)")
    end
  end
end
Yami.once_when(-> { Yami::WeakRefFix.game_weakref? }) { Yami::WeakRefFix.install }

# -----------------------------------------------------------------------------
# "Report a problem": a picture of the game's insides at this moment -
# screenshot, scene, map, the player and every character with its sprite
# (drawn or not, and why), the running event, viewports, recent errors - so a
# problem can be seen, not guessed.
# -----------------------------------------------------------------------------
module Yami
  module Inspector
    module_function

    def request(v)
      return if v.to_s.empty? || v == @seq
      @seq = v
      @pending = true
    end

    def tick
      return unless @pending
      @pending = false
      dir = File.join(Yami.cfg("save_dir").to_s, ".reports")
      Dir.mkdir(dir) unless File.directory?(dir)
      stamp = Time.now.strftime("%Y%m%d-%H%M%S")
      txt = File.join(dir, "report-#{stamp}.txt")
      png = File.join(dir, "report-#{stamp}.png")
      begin
        # the whole screen as it is shown (wide modes: not only the 4:3 middle)
        snap = Graphics.respond_to?(:yami_native_snap) ? Graphics.yami_native_snap : Graphics.snap_to_bitmap
        snap.to_file(png) if snap.respond_to?(:to_file)
        snap.dispose
      rescue StandardError
        png = ""
      end
      sheet = Yami::Recorder.sheet_path
      sheet = "" unless sheet && File.exist?(sheet)
      Yami::RAISED_PAUSED[0] = true
      text = begin
        report
      ensure
        Yami::RAISED_PAUSED[0] = false
      end
      IO.write(txt, text)
      Yami.status("report", "#{stamp}|#{txt}|#{png}|#{sheet}")
      Yami.log("problem report written: #{txt}")
    rescue StandardError => e
      Yami.log("problem report failed: #{e.class}: #{e.message}")
    end

    # ---------------------------------------------------------------- helpers
    def short(v, n = 70)
      s = case v
          when nil then "nil"
          when Bitmap then (v.disposed? ? "Bitmap(disposed)" : "Bitmap #{v.width}x#{v.height}")
          when Array then v.size > 6 ? "Array(#{v.size})" : "[#{v.map { |x| short(x, 20) }.join(", ")}]"
          when Hash then "Hash(#{v.size})"
          when String, Symbol, Numeric, true, false then v.inspect
          when Rect then "Rect(#{v.x},#{v.y},#{v.width},#{v.height})"
          when Color, Tone then "#{v.class}(#{v.red.to_i},#{v.green.to_i},#{v.blue.to_i},#{(v.respond_to?(:alpha) ? v.alpha : v.gray).to_i})"
          else "#<#{v.class}>"
          end
      s.length > n ? s[0, n] + "…" : s
    rescue StandardError
      "#<#{v.class}>"
    end

    def ivars(o, only = nil)
      return "nil" if o.nil?
      names = o.instance_variables
      names &= only.map { |x| :"@#{x}" } if only
      names.map { |iv| "#{iv.to_s.delete("@")}=#{short(o.instance_variable_get(iv))}" }.join("  ")
    rescue StandardError => e
      "(#{e.class})"
    end

    def try
      yield
    rescue StandardError, NameError => e
      "(#{e.class}: #{e.message.to_s[0, 60]})"
    end

    def sprite_line(sp)
      return "nil" unless sp
      return "disposed" if sp.respond_to?(:disposed?) && sp.disposed?
      bm = sp.bitmap rescue nil
      vp = sp.viewport rescue nil
      sr = sp.src_rect rescue nil
      parts = []
      parts << "visible=#{sp.visible}" rescue nil
      parts << "opacity=#{sp.opacity}" rescue nil
      parts << "xyz=#{sp.x},#{sp.y},#{sp.z}" rescue nil
      parts << "ox/oy=#{sp.ox},#{sp.oy}" rescue nil
      parts << "zoom=#{sp.zoom_x.round(2)}x#{sp.zoom_y.round(2)}" rescue nil
      parts << "bitmap=#{short(bm)}"
      parts << "src=#{short(sr)}" if sr
      parts << "blend=#{sp.blend_type}" rescue nil
      parts << "viewport=#{vp ? "#{short(vp.rect)} z=#{vp.z} visible=#{vp.visible}#{vp.disposed? ? " DISPOSED" : ""}" : "none"}" rescue nil
      parts.join("  ")
    end

    def character_sprites
      ss = $scene.instance_variable_get(:@spriteset) rescue nil
      # Essentials keeps one spriteset per loaded map in @spritesets
      if ss.nil?
        h = ($scene.instance_variable_get(:@spritesets) rescue nil)
        ss = h[$game_map.map_id] || h.values.first if h.is_a?(Hash)
      end
      list = (ss && ss.instance_variable_get(:@character_sprites)) || []
      [ss, list]
    end

    # ----------------------------------------------------------------- report
    def report
      out = []
      out << "Yami problem report · #{Time.now} · frame #{Yami.frame_no} · Graphics.frame_count #{(Graphics.frame_count rescue "?")}"
      out << "scene: #{$scene.class}   screen #{(Graphics.width rescue "?")}x#{(Graphics.height rescue "?")}   widescreen #{(Yami::Wide.mode rescue "?")}"

      if (tl = Yami::Recorder.timeline_text)
        out << "\n== Last battle start, frame by frame (ms since start, phase, frame drawn?, the game's frame counter,"
        out << "   background layers carried into the sides, Yami's black cover opacity, the game's code running)"
        out << tl
      end

      out << "\n== Map"
      out << try {
        m = $game_map
        name = (pbGetMapNameFromId(m.map_id) rescue nil) || ((load_data("Data/MapInfos.rxdata")[m.map_id].name rescue nil))
        "map #{m.map_id} #{name.inspect}  size #{m.width}x#{m.height}  display #{m.display_x},#{m.display_y}  tileset #{(m.tileset_name rescue "?").inspect}\n" \
          "autotiles #{(m.autotile_names rescue []).inspect}\n" \
          "events #{m.events.size}  need_refresh=#{(m.need_refresh rescue "?")}"
      }
      out << try { "map factory: #{$MapFactory.maps.map { |mm| mm.map_id }.inspect}" } if defined?($MapFactory) && $MapFactory

      out << "\n== Player ($game_player)"
      out << try { ivars($game_player) }
      out << try { "screen_x/y/z = #{$game_player.screen_x},#{$game_player.screen_y},#{$game_player.screen_z(32) rescue $game_player.screen_z}" }

      out << "\n== Sprites of the characters (Spriteset_Map @character_sprites)"
      ss, list = character_sprites
      out << "spriteset: #{ss.class}  #{ss ? ivars(ss).split("  ").map { |x| x[/\A\w+/] }.join(" ") : ""}"
      player_sprites = list.select { |sp| (sp.character rescue nil).equal?($game_player) }
      out << "player sprites in the list: #{player_sprites.size}"
      player_sprites.each do |sp|
        out << "  PLAYER #{sp.class}: #{sprite_line(sp)}"
        out << "    its variables: #{ivars(sp)}"
      end
      others = []
      ObjectSpace.each_object(::Sprite) do |sp|
        next if (sp.disposed? rescue true)
        c = (sp.character rescue nil) if sp.respond_to?(:character)
        others << sp if c.equal?($game_player) && !player_sprites.include?(sp)
      end rescue nil
      others.first(6).each { |sp| out << "  PLAYER (outside the list) #{sp.class}: #{sprite_line(sp)}" }
      out << "  no sprite anywhere shows the player" if player_sprites.empty? && others.empty?
      list.first(60).each do |sp|
        c = (sp.character rescue nil)
        next if c.equal?($game_player)
        id = (c.respond_to?(:id) ? c.id : "?") rescue "?"
        nm = (c.instance_variable_get(:@event).name rescue nil)
        g = (c.character_name rescue "?")
        out << "  ev #{id} #{nm.to_s[0, 16].inspect} at #{(c.x rescue "?")},#{(c.y rescue "?")} gfx=#{g.inspect} transparent=#{(c.transparent rescue "?")} | #{sprite_line(sp)}"
      end

      out << "\n== Where the game is right now (its own code, innermost first)"
      begin
        frames = caller_locations.reject { |l| l.path.to_s =~ /yami_/ || l.path.to_s.start_with?("<") }
        frames.first(14).each do |l|
          src = (Yami::LoopWatch.source_line(l.path, l.lineno) rescue "")
          out << "    #{File.basename(l.path.to_s)}:#{l.lineno} #{l.label}  #{src}"
        end
      rescue StandardError => e
        out << "  (#{e.class})"
      end

      out << "\n== Events on this map (where each character is and what it is doing)"
      begin
        m = $game_map
        dx = m.display_x.to_f; dy = m.display_y.to_f
        sw = (Graphics.width rescue 512) * 4; sh = (Graphics.height rescue 384) * 4   # real units: 128 per tile
        n = 0
        m.events.keys.sort.each do |id|
          e = m.events[id]
          g = (e.character_name rescue "").to_s
          next if g.empty? && !(e.move_route_forcing rescue false)   # invisible logic events
          n += 1
          break out << "  ..." if n > 50
          rx = (e.real_x rescue 0).to_f; ry = (e.real_y rescue 0).to_f
          on = rx >= dx - 128 && rx <= dx + sw && ry >= dy - 128 && ry <= dy + sh
          mr = (e.instance_variable_get(:@move_route) rescue nil)
          mi = (e.instance_variable_get(:@move_route_index) rescue nil).to_i
          cmd = (mr && mr.list[mi]) rescue nil
          nm = (e.instance_variable_get(:@event).name rescue "")
          out << "  ev #{id} #{nm.to_s[0, 14].inspect} at #{e.x},#{e.y} #{on ? "ON screen" : "off screen"}  gfx=#{g[0, 20].inspect}" \
                 "#{(e.transparent rescue false) ? " transparent" : ""}#{(e.through rescue false) ? " through" : ""}" \
                 "#{(e.moving? rescue false) ? " MOVING" : ""}#{(e.move_route_forcing rescue false) ? " forced-route" : ""}" \
                 "  route #{mi}/#{(mr.list.size rescue "?")}#{cmd ? " next=#{cmd.code}" : ""}" \
                 "  speed=#{(e.move_speed rescue "?")} freq=#{(e.move_frequency rescue "?")} type=#{(e.move_type rescue "?")}" \
                 "  wait=#{(e.instance_variable_get(:@wait_count) rescue "?")}#{(e.instance_variable_get(:@starting) rescue false) ? " starting" : ""}"
        end
        out << "  camera (display) at tile #{(dx / 128).round(1)},#{(dy / 128).round(1)}; player at #{$game_player.x},#{$game_player.y}"
      rescue StandardError => e
        out << "  (#{e.class}: #{e.message.to_s[0, 60]})"
      end

      out << "\n== Running event"
      out << try {
        it = $game_system.map_interpreter
        cmd = (it.instance_variable_get(:@list) || [])[it.instance_variable_get(:@index).to_i]
        "running=#{(it.running? rescue "?")}  #{ivars(it, %w[event_id index wait_count message_waiting move_route_waiting loop_count])}  " \
          "command=#{cmd ? "#{cmd.code} #{short(cmd.parameters, 120)}" : "none"}"
      }
      out << try {
        it = $game_system.map_interpreter
        list = it.instance_variable_get(:@list) || []
        i = it.instance_variable_get(:@index).to_i
        lines = []
        j = i
        if list[j] && list[j].code == 355
          lines << list[j].parameters[0].to_s
          j += 1
          while list[j] && list[j].code == 655
            lines << list[j].parameters[0].to_s
            j += 1
          end
        end
        lines.empty? ? "" : "  its script:\n" + lines.first(20).map { |l| "    | #{l}" }.join("\n")
      }
      out << "\n== Game_Temp"
      out << try { ivars($game_temp) }

      out << "\n== Viewports (alive)"
      begin
        n = 0
        ObjectSpace.each_object(::Viewport) do |vp|
          next if (vp.disposed? rescue true)
          n += 1
          out << "  rect=#{short(vp.rect)} z=#{vp.z} visible=#{vp.visible} ox/oy=#{vp.ox},#{vp.oy} color=#{short(vp.color)} tone=#{short(vp.tone)}" if n <= 25
        end
        out << "  (#{n} viewports)"
      rescue StandardError => e
        out << "  (#{e.class})"
      end

      out << "\n== Sprites alive: #{(ObjectSpace.each_object(::Sprite).count { |s| !(s.disposed? rescue true) } rescue "?")}" \
             "   Bitmaps alive: #{(ObjectSpace.each_object(::Bitmap).count { |b| !(b.disposed? rescue true) } rescue "?")}"

      out << "\n== " + Yami::LoopWatch.dump("Last lines run in the map scene / main loop (oldest first)").sub(/\A/, "") unless Yami::LoopWatch::RING.empty?
      out << "\n== Recent errors raised in the game (including handled ones)"
      out.concat(Yami::RAISED.map { |e, m, at| "  #{e}: #{m}\n      at #{at}" }) if defined?(Yami::RAISED)

      out << "\n== Game globals"
      out << global_variables.map(&:to_s).select { |g| g =~ /\A\$(game_|Pokemon|Trainer|MapFactory|player|scene)/ }
                             .map { |g| "#{g}=#{short((eval(g) rescue nil), 30)}" }.join("  ")
      out.join("\n") + "\n"
    end
  end
end

Yami.on_tick { Yami::Inspector.tick }
Yami.on_tick { Yami::SaveStates.tick }
Yami.on_tick { Yami::Features.tick }
# "60 FPS" keeps walking at the right speed (Essentials scales movement by
# the frame rate), but waits are counted in frames: an event's "Wait 20
# frames", a move route's wait step and Essentials' pbWait(n) ran 1.5x
# faster than the walking, so in cutscenes the camera (a move route full of
# waits) went on ahead while the characters were still walking. Waits are
# stretched by the same factor, so they take as long as at the game's rate.
module Yami
  module Pace
    @requested = 40   # RPG Maker XP's own rate until the game sets one
    class << self
      attr_accessor :requested
    end
    module_function

    def factor
      return 1.0 unless Yami.flag("force_60")
      base = Yami::Turbo.active ? (Yami::Turbo.base_rate || 60) : Graphics.frame_rate
      f = base.to_f / [@requested.to_i, 1].max
      f > 1.01 ? f : 1.0
    rescue StandardError
      1.0
    end

    def install
      return true if @done
      return false unless defined?($scene) && $scene
      @done = true
      return true unless Yami.flag("force_60") && Yami.respond_to?(:cfg) && Yami.cfg("rgss").to_i <= 1
      n = 0
      ic = [:Interpreter, :Game_Interpreter].map { |c| Object.const_defined?(c) ? Object.const_get(c) : nil }.compact.first
      if ic && ic.method_defined?(:command_106)
        wait_cmd = ic.instance_method(:command_106)
        ic.send(:define_method, :command_106) do |*a, &b|
          r = wait_cmd.bind_call(self, *a, &b)
          w = @wait_count.to_i
          @wait_count = (w * Yami::Pace.factor).round if w > 0
          r
        end
        n += 1
      end
      if defined?(::Game_Character) && ::Game_Character.method_defined?(:move_type_custom)
        custom = ::Game_Character.instance_method(:move_type_custom)
        ::Game_Character.send(:define_method, :move_type_custom) do |*a, &b|
          cmd = (@move_route.list[@move_route_index] rescue nil)
          r = custom.bind_call(self, *a, &b)
          if cmd && cmd.code == 15 && @wait_count.to_i > 0
            @wait_count = ((@wait_count + 1) * Yami::Pace.factor).round - 1
          end
          r
        end
        n += 1
      end
      if Object.private_method_defined?(:pbWait) || Object.method_defined?(:pbWait)
        pbwait = Object.instance_method(:pbWait)
        if pbwait.arity != 0
          Object.send(:define_method, :pbWait) do |frames = 1, *a, &b|
            frames = (frames * Yami::Pace.factor).round if frames.is_a?(Integer)
            pbwait.bind_call(self, frames, *a, &b)
          end
          Object.send(:private, :pbWait)
          n += 1
        end
      end
      Yami.log("60 FPS: #{n} kinds of frame-counted waits stretched to match (x#{Yami::Pace.factor.round(2)})")
      true
    end
  end
end
Yami.on_tick { Yami::Pace.install }
Yami.on_tick { Yami::ShinyOdds.install }
Yami.on_tick { Yami::InstantText.install }
Yami.on_tick { Yami::Minimap.tick }

Yami.status("turbo", 0)
Yami.log("runtime #{Yami::VERSION} ready (rgss #{Yami.rgss}, widescreen=#{Yami::Wide.mode})")


# A game that ends itself says so in the log (and where), so a game closing
# itself is never mistaken for a crash. system/spawn/backticks starting the
# game's own .exe mean "restart".
module Kernel
  {
    exit: "exit", exit!: "exit!", abort: "abort",
  }.each do |m, label|
    orig = instance_method(m)
    define_method(m) do |*a|
      where = (caller(1, 3) || []).map { |c| c.sub(/:in .*/, "") }.join(" < ")
      Yami.log("game called #{label}(#{a.map(&:inspect).join(", ")[0, 60]}) at #{where}") rescue nil
      orig.bind_call(self, *a)
    end
    private m
  end
end

# Kernel.exit / Process.exit (the module forms) as well
[Kernel, Process].each do |mod|
  %i[exit exit! abort].each do |m|
    next unless mod.respond_to?(m)
    orig = mod.method(m)
    mod.define_singleton_method(m) do |*a|
      where = (caller(1, 3) || []).map { |c| c.sub(/:in .*/, "") }.join(" < ")
      Yami.log("game called #{mod}.#{m}(#{a.map(&:inspect).join(", ")[0, 60]}) at #{where}") rescue nil
      orig.call(*a)
    end
  end
end

module Kernel
  %i[system spawn `].each do |m|
    next unless private_method_defined?(m) || method_defined?(m)
    orig = instance_method(m)
    define_method(m) do |*a, &b|
      cmd = a.flatten.map(&:to_s).join(" ")
      if cmd =~ /\.exe\b/i
        YamiWin32.launch(cmd) if defined?(YamiWin32)
        next(m == :` ? "" : (m == :spawn ? 0 : true))
      end
      orig.bind_call(self, *a, &b)
    end
    private m
  end
end

# The last few exceptions raised inside the game, even ones its code (or a
# Ruby 3 `loop`, which swallows StopIteration) rescues silently: the usual
# cause of a game that "just closes".
module Yami
  RAISED = []
  RAISED_PAUSED = [false]   # while Yami looks around (problem report)
  PROGRAM_ERRORS = [ArgumentError, NoMethodError, TypeError, NameError, ZeroDivisionError,
                    FloatDomainError, LocalJumpError, FrozenError, RangeError]
  PROGRAM_LOGGED = [0]
  QUIET = [0]
  # Yami's own checks that expect to fail sometimes (and handle it): their
  # errors aren't the game's and stay out of the list. Everything else -
  # wherever it is raised - is recorded.
  def self.quiet
    QUIET[0] += 1
    yield
  ensure
    QUIET[0] -= 1
  end
  def self.raised_summary
    RAISED.map { |e, m, at| "#{e}: #{m} at #{at}" }.join("\n    ")
  end
end
begin
  TracePoint.new(:raise) do |tp|
    e = tp.raised_exception
    next if e.is_a?(SystemExit) || Yami::RAISED_PAUSED[0] || Yami::QUIET[0] > 0
    # routine: Windows-style "is a folder" / missing-file answers that file
    # probing code expects and handles
    next if defined?(Yami::DirAsFileError) && e.is_a?(Yami::DirAsFileError)
    path = tp.path.to_s
    next if path.start_with?("<internal:")
    at = (caller(2, 8) || []).map { |c| c.sub(/:in .*/, "").sub(%r{\A.*/}, "") }
    at.unshift("#{File.basename(tp.path.to_s)}:#{tp.lineno}")
    entry = [e.class.to_s, e.message.to_s[0, 120], at.uniq.join(" < ")]
    Yami::RAISED.delete_if { |x| x[0] == entry[0] && x[2] == entry[2] }   # each distinct error once, latest last
    Yami::RAISED << entry
    Yami::RAISED.shift while Yami::RAISED.size > 16
    # programming errors in game code: written to the log the moment they
    # happen, with the game's own line, so the cause is there even when the
    # game catches it and shows only its own message ("Script error within
    # event ...") or no report is taken afterwards
    # (NameError for a missing constant/variable is how many scripts probe
    #  for optional parts - routine, not logged; NoMethodError still is)
    if Yami::PROGRAM_ERRORS.any? { |k| e.is_a?(k) } && (!e.instance_of?(NameError)) && path !~ /yami_/ && !path.start_with?("/") &&
       !Yami::LOGGED_ONCE["err:#{entry[0]}:#{entry[2]}"] && (Yami::PROGRAM_LOGGED[0] += 1) <= 40
      Yami.quiet do
        src = (defined?(Yami::LoopWatch) && Yami::LoopWatch.source_line(path, tp.lineno)) rescue nil
        Yami.log_once("err:#{entry[0]}:#{entry[2]}",
                      "game error: #{entry[0]}: #{entry[1]}\n    at #{entry[2]}" +
                      (src.to_s.empty? ? "" : "\n    #{File.basename(path)}:#{tp.lineno}: #{src.to_s.strip[0, 160]}"))
      end rescue nil
    end
  end.enable
rescue StandardError
end

# -----------------------------------------------------------------------------
# Which line left the main loop? Line tracing on just the methods that run the
# game's main loop: every Scene_Map method and the top-level functions of the
# Main script. Keeps the last lines run; when the loop ends (or a throw jumps
# out of it) they are written to the log with the game's own source code.
# -----------------------------------------------------------------------------
module Yami
  module LoopWatch
    RING = []
    module_function

    def record(path, line)
      last = RING[-1]
      if last && last[0] == path && last[1] == line
        last[2] += 1
      else
        RING << [path, line, 1]
        RING.shift while RING.size > 80
      end
    end

    def install
      targets = []
      if defined?(::Scene_Map)
        (::Scene_Map.instance_methods(false) + ::Scene_Map.private_instance_methods(false)).uniq.each do |m|
          um = ::Scene_Map.instance_method(m)
          targets << um if um.source_location && um.source_location[0] !~ /yami_/
        end
      end
      # and the map loading under it
      [["PokemonMapFactory", nil], ["Game_Map", %i[setup initialize]], ["Spriteset_Map", %i[initialize]]].each do |cname, only|
        next unless Object.const_defined?(cname)
        k = Object.const_get(cname)
        ms = only || (k.instance_methods(false) + k.private_instance_methods(false)).uniq
        ms.each do |m|
          um = (k.instance_method(m) rescue next)
          targets << um if um.source_location && um.source_location[0] !~ /yami_/
        end
      end
      Object.private_instance_methods(false).each do |m|
        um = (Object.instance_method(m) rescue next)
        loc = um.source_location
        targets << um if loc && loc[0] =~ /main/i && loc[0] !~ /yami_/
      end
      n = 0
      targets.each do |um|
        tp = TracePoint.new(:line) { |t| record(t.path, t.lineno) }
        begin
          Yami.quiet { tp.enable(target: um) }
          n += 1
        rescue StandardError, ArgumentError
        end
      end
      Yami.log("loop watch: tracing #{n} methods of the map scene and the main loop")
    rescue StandardError => e
      Yami.log("loop watch unavailable: #{e.class}: #{e.message}")
    end

    # the game's script files, by base name (they are .rb files on disk)
    def source_line(path, line)
      @files ||= {}
      key = File.basename(path.to_s)
      @files[key] ||= begin
        @dirs ||= begin
          main = Dir.glob("{*,*/*}/*[Mm]ain.rb").first     # where the game keeps its .rb scripts
          [".", main && File.dirname(main), "Scripts", "Data/Scripts", "Data"].compact.uniq
        end
        f = [path.to_s, *@dirs.map { |d| File.join(d, key) }].find { |c| File.file?(c) }
        f ? File.readlines(f) : []
      rescue StandardError
        []
      end
      @files[key][line - 1].to_s.strip[0, 140]
    end

    def dump(title)
      return "" if RING.empty?
      lines = RING.last(45).map do |path, line, count|
        "    #{File.basename(path.to_s)}:#{line}#{count > 1 ? " (x#{count})" : ""}  #{source_line(path, line)}"
      end
      "#{title}\n#{lines.join("\n")}"
    end
  end
end
Yami.once_when(-> { defined?(::Scene_Map) && $scene }) { Yami::LoopWatch.install }

# a throw jumps out of loops without an error: say where it went
module Kernel
  yami_throw = instance_method(:throw)
  define_method(:throw) do |*a|
    where = (caller(1, 4) || []).map { |c| c.sub(/:in .*/, "").sub(%r{\A.*/}, "") }.join(" < ")
    Yami.log_once("throw:#{a[0].inspect}:#{where}", "game threw #{a[0].inspect} at #{where}") rescue nil
    yami_throw.bind_call(self, *a)
  end
  private :throw
end

yami_kthrow = Kernel.method(:throw)
Kernel.define_singleton_method(:throw) do |*a|
  where = (caller(1, 4) || []).map { |c| c.sub(/:in .*/, "").sub(%r{\A.*/}, "") }.join(" < ")
  Yami.log_once("kthrow:#{a[0].inspect}:#{where}", "game threw #{a[0].inspect} at #{where}") rescue nil
  yami_kthrow.call(*a)
end

# However the game's scripts end (main loop left because $scene became nil,
# an exception, exit), say how, with the scene and the last error.
#
# And if the main loop just stopped while a scene is still running, with no
# exit, no error and no quit from the player, that isn't the game ending: it
# is a Ruby 3 difference (a swallowed StopIteration ends `loop do`). Keep the
# scene running instead of closing the game.
at_exit do
  err = $!
  how = if err.nil? then "main loop ended"
        elsif err.is_a?(SystemExit) then "exit(#{err.status})"
        else "#{err.class}: #{err.message.to_s[0, 200]}"
        end
  where = err && err.backtrace ? err.backtrace.first(4).join(" < ") : ""
  line = "#{how}; scene #{$scene.class}#{where.empty? ? "" : " at #{where}"}"
  Yami.log("game scripts ended: #{line}") rescue nil
  Yami.log("  last exceptions raised in the game:\n    #{Yami.raised_summary}") rescue nil unless Yami::RAISED.empty?
  loopdump = (Yami::LoopWatch.dump("  last lines run in the map scene / main loop (oldest first):") rescue "")
  Yami.log(loopdump) unless loopdump.empty?

  qf = ENV["YAMI_QUIT_FILE"]
  player_quit = qf && !qf.empty? && File.exist?(qf)
  resumes = 0
  while err.nil? && !player_quit && $scene && $scene.respond_to?(:main) && resumes < 50
    resumes += 1
    Yami.log("main loop stopped with #{$scene.class} still running (not a quit): continuing the game (#{resumes})") rescue nil
    Yami::RAISED.clear
    quick = 0
    begin
      while $scene && !(qf && File.exist?(qf))
        f0 = Yami.frame_no
        $scene.main
        # a scene that ends again at once, over and over, can't be kept alive
        quick = Yami.frame_no - f0 <= 2 ? quick + 1 : 0
        break if quick >= 3
      end
    rescue SystemExit
      break
    end
    if quick >= 3
      Yami.log("  the scene keeps ending at once: letting the game close") rescue nil
      break
    end
    player_quit = qf && File.exist?(qf)
    Yami.log("  ended again: scene #{$scene.class}; last exceptions:\n    #{Yami.raised_summary}") rescue nil
    line = "main loop ended after #{resumes} resume(s); scene #{$scene.class}"
  end

  # straight to the app, before the engine shuts down (the library is back
  # before the log could be read)
  # (a game quitting from its own menu clears $scene: nothing to report)
  unless player_quit || (err.nil? && $scene.nil?)
    f = ENV["YAMI_SELF_EXIT_FILE"]
    note = line + (Yami::RAISED.empty? ? "" : "\nLast exceptions: #{Yami.raised_summary}") +
           (loopdump.empty? ? "" : "\n#{loopdump}")
    (IO.write(f, note) if f && !f.empty?) rescue nil
  end
end

# =============================================================================
#  Battle intros and outros: Yami's own, the same in every game
# =============================================================================
# Every Essentials version starts a battle with pbBattleAnimation: it snaps
# the screen, plays a transition, then runs the battle inside its block, and
# afterwards fades back to the map. Yami wraps it (and again if a game or a
# plugin redefines it) to:
#  - give the transition the whole screen (wide modes: real width, full
#    snapshot) - while the battle inside keeps its own layout;
#  - with "Battle intro: Yami" (default), play one of its own full-screen
#    intros instead: a double flash, then the map shatters, slices apart,
#    spins away, dissolves into pixels or closes in an iris, ending black.
#    The game's own animation still runs (its music and state changes
#    happen as written) but hidden behind black and fast-forwarded: its
#    frames are not drawn or waited for. When the battle begins the cover
#    lifts and the battle fades in as the game made it. After the battle,
#    the game's way back is hidden the same way and Yami reveals the map
#    with an opening iris / bars.
module Yami
  module Intro
    STYLES = %w[swirl shatter slice vortex pixels iris].freeze
    FULL_METHODS = %i[pbBattleAnimation].freeze
    @state = nil        # nil | :intro | :hidden | :exit
    @warp = 0.0         # seconds the game's clocks are ahead (hidden frames)
    @skips = 0
    @check = 0

    class << self
      def mode; Yami.cfg("battle_intro", "yami"); end
      def yami?; mode == "yami"; end

      def wide?
        defined?(Yami::Wide) && Yami::Wide.respond_to?(:full_depth=) && Yami::Wide.panoramic?
      end

      def screen_w; Graphics.respond_to?(:yami_width) ? Graphics.yami_width : Graphics.width; end
      def screen_h; Graphics.respond_to?(:yami_height) ? Graphics.yami_height : Graphics.height; end
      def frames(sec); (sec * [Graphics.frame_rate.to_i, 20].max).round; end

      # ---- wrapping -----------------------------------------------------------
      # The battle's own messages and menus: its opening (backdrop sliding
      # in, bases, the black fade, boxes) is over once it first speaks
      READY_METHODS = %i[pbDisplayMessage pbDisplayPausedMessage pbDisplayConfirmMessage pbShowCommands
                         pbCommandMenu pbCommandMenuEx pbFightMenu].freeze

      def battle_scene_classes
        out = []
        out << ::Battle::Scene if defined?(::Battle::Scene) && ::Battle::Scene.is_a?(Class)
        out << ::PokeBattle_Scene if defined?(::PokeBattle_Scene) && ::PokeBattle_Scene.is_a?(Class)
        out
      end

      def hook_ready!
        battle_scene_classes.each do |k|
          READY_METHODS.each do |m|
            al = :"yami_ready_#{m}"
            next unless k.method_defined?(m) && !k.method_defined?(al)
            k.send(:alias_method, al, m)
            k.send(:define_method, m) do |*a, &b|
              Yami::Intro.battle_ready!(m)
              send(al, *a, &b)
            end
          end
        end
      rescue StandardError => e
        Yami.log_once("intro_ready", "battle start: #{e.class}: #{e.message}")
      end

      def battle_ready!(why)
        return unless @state == :lift && !@ready
        @ready = now
        @ready_why = why
        Yami::Recorder.mark("the battle speaks (#{why}): its opening is done")
      end

      # Full-screen menus opened in a battle (party, bag, summary...): while
      # one is up the battle's wide layout steps aside and the menu stays 4:3
      def menu_depth; @menu_depth || 0; end

      def hook_menus!
        return if @menus_hooked
        @menus_hooked = true
        @menu_depth = 0
        n = 0
        Object.constants.each do |c|
          next unless c.to_s =~ /Scene\z/ && c.to_s !~ /Battle|Map|Title|Intro|Load|Credits|Movie|Spriteset/
          k = (Object.const_get(c) rescue nil)
          next unless k.is_a?(Class) && k.method_defined?(:pbStartScene) && k.method_defined?(:pbEndScene)
          next if k.method_defined?(:yami_menu_start)
          k.send(:alias_method, :yami_menu_start, :pbStartScene)
          k.send(:alias_method, :yami_menu_end, :pbEndScene)
          k.send(:define_method, :pbStartScene) do |*a, &b|
            unless @yami_menu_on
              @yami_menu_on = true
              Yami::Intro.menu_in
            end
            yami_menu_start(*a, &b)
          end
          k.send(:define_method, :pbEndScene) do |*a, &b|
            begin
              yami_menu_end(*a, &b)
            ensure
              if @yami_menu_on
                @yami_menu_on = false
                Yami::Intro.menu_out
              end
            end
          end
          n += 1
        end
        Yami.log("battle menus: #{n} menu scenes stay 4:3 when opened in a battle") if n > 0
      rescue StandardError => e
        Yami.log_once("intro_menus", "battle menus: #{e.class}: #{e.message}")
      end

      def menu_in; @menu_depth = menu_depth + 1; end
      def menu_out; @menu_depth = [menu_depth - 1, 0].max; end

      def wrap!
        return if (@check -= 1) > 0
        @check = 60
        hook_ready!
        hook_menus! if $scene && $scene.class.name.to_s =~ /Scene_Map/
        FULL_METHODS.each do |n|
          next unless Object.private_method_defined?(n) || Object.method_defined?(n)
          orig = Object.instance_method(n)
          next if orig.source_location.to_a.first.to_s.include?("yami_")
          priv = Object.private_method_defined?(n)
          Object.send(:define_method, n) do |*a, &blk|
            Yami::Intro.around(self, orig, a, blk)
          end
          Object.send(:private, n) if priv
          Yami.log("battle transition #{n}: #{Yami::Intro.yami? ? "Yami's intros" : "the game's own"}" \
                   "#{Yami::Intro.wide? ? ", whole screen" : ""}")
        end
      end

      def around(obj, orig, args, blk)
        return orig.bind(obj).call(*args, &blk) if @state # nested: leave it alone
        wide = wide?
        Yami::Wide.full_depth += 1 if wide
        own = yami?
        @menu_depth = 0
        hook_ready!
        Yami::Recorder.start(own)
        @t0 = now if own
        @t_anim = @t_block = nil
        snap = own ? snapshot : nil
        @state = :intro if own && snap
        inner = blk && proc do |*x|
          finish_intro
          r = wide ? Yami::Wide.suspend_full { blk.call(*x) } : blk.call(*x)
          start_exit if own
          r
        end
        begin
          @snap = snap
          orig.bind(obj).call(*args, &inner)
        ensure
          Yami::Wide.full_depth -= 1 if wide
          finish_exit
          finish_intro
          cover_off
          @state = nil
          Yami::Recorder.finish
        end
      end

      def snapshot
        b = Graphics.respond_to?(:yami_native_snap) ? Graphics.yami_native_snap : Graphics.snap_to_bitmap
        b
      rescue StandardError => e
        Yami.log_once("intro_snap", "battle intro: no snapshot (#{e.class}): the game's own")
        nil
      end

      # ---- Graphics.update while the game's own transition runs ----------------
      # true = this update is handled here (the caller returns at once)
      def intercept_update
        return false unless @state
        case @state
        when :intro
          @state = :busy
          Yami::Recorder.mark("Yami's intro starts")
          play_intro
          Yami::Recorder.mark("Yami's intro done; the game's own transition runs hidden")
          @t_anim = now
          cover_on
          @state = :hidden
          @skips = 0
          @hidden_n = 0
          true
        when :lift
          # The battle's own opening (its backdrop and bases sliding in, the
          # black fading off, the boxes) runs hidden and fast-forwarded like
          # the transition before it, until the battle first speaks ("A wild
          # ... appeared!"): then everything is where the game puts it. A
          # few frames more for the 16:9 picture (background carried into
          # the sides), then the cover fades out at once.
          @first_frame ||= now
          unless @ready
            if now - @first_frame < 2.0
              fast_forward
              return true
            end
            @ready = now
            @ready_why = "time limit"
            Yami::Recorder.mark("the battle's opening: time limit")
          end
          @lift += 1
          animate_cover
          if @fade
            @fade += 1
            if @fade >= frames(0.3) || !@cover
              cover_off
              @state = :battle
              Yami::Recorder.mark("cover gone: the battle is visible")
              report_timing
            else
              f = 1 - @fade / frames(0.3).to_f
              cover_opacity(f)
            end
          else
            # every layer of the background (sky, ground, platforms...) in
            # the sides, and no new one for a few frames
            if wait_for_sides?
              n = Yami::Wide::Spread.extended_count
              @settled = n > 0 && n == @last_n ? (@settled || 0) + 1 : 0
              @last_n = n
              need = 4
            else
              @settled = (@settled || 0) + 1
              need = 2
            end
            if @settled >= need || @lift >= frames(0.6)
              Yami::Recorder.mark("cover starts fading (#{@settled >= need ? "settled" : "time limit"})")
              @lift_reason = "opening done (#{@ready_why}), " +
                             (@settled >= need ? (wait_for_sides? ? "#{@last_n} background layer(s) in 16:9" : "first frames") : "waited 0.6 s")
              @fade = 0
            end
          end
          false
        when :hidden, :exit_hidden
          @hidden_n = (@hidden_n || 0) + 1 if @state == :hidden
          fast_forward
          true
        else
          false
        end
      end

      # the game's own frames: not drawn, not waited for - but every 30th
      # one goes through, so the frame counter and the window keep moving
      def fast_forward
        Yami::Recorder.on_update(@skips % 30 == 29)
        @skips += 1
        t = now
        # drawn ~30 times a second (the swirl turns smoothly), the rest skipped
        if @last_draw.nil? || t - @last_draw >= 1.0 / 30 || @skips > 3600
          @last_draw = t
          animate_cover
          Yami.tick
          Graphics.yami_update
        else
          # a skipped frame still counts: transitions that wait for
          # Graphics.frame_count to move on finish in their own number of
          # updates, not 30 times as many - and so do those that wait on
          # the clock (Anil's): the game's clocks move a frame's time on too
          (Graphics.frame_count += 1) rescue nil
          @warp += 1.0 / [Graphics.frame_rate.to_i, 1].max
        end
      end

      def finish_intro
        return unless @state == :hidden || @state == :intro || @state == :busy
        @snap&.dispose unless @snap&.disposed?
        @snap = nil
        @t_block = now
        Yami::Recorder.mark("the battle begins (pbBattleAnimation's block)")
        if @cover_vp
          @state = :lift
          @ready = nil
          @skips = 0
          @lift = 0
          @fade = nil
          @settled = 0
          @last_n = -1
          @first_frame = nil
        else
          @state = :battle
        end
      end

      # Yami's own clock: real time, never the game's warped one
      def now
        Process.respond_to?(:yami_real_clock) ? Process.yami_real_clock(Process::CLOCK_MONOTONIC) : Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      # how far the game's clocks have been moved on (they never go back)
      def warp; @warp; end

      def wait_for_sides?
        wide? && defined?(Yami::Wide::Spread) && Yami::Wide::Spread.active? && Yami::Features.on?("wide_bg")
      end

      # where the time went, once per battle (in the session log / reports)
      def report_timing
        return unless @t0
        ms = ->(a, b) { a && b ? ((b - a) * 1000).round : "?" }
        Yami.log("battle start: Yami's intro #{ms.(@t0, @t_anim)} ms, game's own transition (hidden) " \
                 "#{ms.(@t_anim, @t_block)} ms over #{@hidden_n} updates, battle set-up until its first frame " \
                 "#{ms.(@t_block, @first_frame)} ms, cover lifted after #{@lift} frames (#{@lift_reason}); " \
                 "black in all #{ms.(@t_anim, now)} ms")
        @t0 = nil
      end

      # while hidden, the game's own screen transitions finish at once
      def hiding?; @state == :hidden || @state == :exit_hidden; end

      def start_exit
        if @state == :lift
          cover_off
          @state = :battle
        end
        return unless @state == :battle
        cover_on
        @state = :exit_hidden
        @skips = 0
      end

      def finish_exit
        return unless @state == :exit_hidden
        @state = :busy
        # the map as the game left it, under the cover
        @cover_vp.visible = false if @cover_vp
        shot = snapshot
        @cover_vp.visible = true if @cover_vp
        play_outro(shot) if shot
        shot&.dispose
        cover_off
        @state = nil
      end

      # ---- drawing helpers ------------------------------------------------------
      def stage
        w = screen_w; h = screen_h
        v = Viewport.allocate
        if v.respond_to?(:yami_vp_init, true) then v.send(:yami_vp_init, 0, 0, w, h)
        else v.send(:initialize, 0, 0, w, h)
        end
        Yami::Wide::Layers.unclip(v) if defined?(Yami::Wide::Layers)
        v.z = 999_999
        v
      end

      # While the game works out of sight: a swirl turning on black instead
      # of a plain black screen
      def cover_on
        return if @cover_vp && !@cover_vp.disposed?
        @cover_vp = stage
        @cover = Sprite.new(@cover_vp)
        @cover.bitmap = Bitmap.new(8, 8)
        @cover.bitmap.fill_rect(0, 0, 8, 8, Color.new(0, 0, 0))
        @cover.zoom_x = screen_w / 8.0 + 1
        @cover.zoom_y = screen_h / 8.0 + 1
        @swirl_t0 ||= now   # carries on from the intro's swirl, without a jump
        @last_draw = nil
        @cover_alpha = 1.0
        @swirl = swirl_sprites(@cover_vp, 1)
        animate_cover
      rescue StandardError => e
        Yami.log_once("swirl", "battle start swirl: #{e.class}: #{e.message}")
      end

      # the swirl: a bright one and a faint, bigger one turning the other way
      def swirl_sprites(vp, z0)
        b = swirl_bitmap
        return [] unless b
        z = screen_h / 360.0
        [[1.0, 255], [1.9, 70]].each_with_index.map do |(zoom, op), i|
          sp = Sprite.new(vp)
          sp.bitmap = b
          sp.ox = b.width / 2
          sp.oy = b.height / 2
          sp.x = screen_w / 2
          sp.y = screen_h / 2
          sp.zoom_x = sp.zoom_y = z * zoom
          sp.opacity = 0
          sp.z = z0 + i
          sp.instance_variable_set(:@yami_op, op)
          sp.instance_variable_set(:@yami_z, z * zoom)
          sp
        end
      end

      # size: 1 = full; alpha: 0..1; the angle follows the clock from the
      # swirl's start, so every stage of it turns as one
      def turn_swirl(sprites, size, alpha)
        t = now - (@swirl_t0 || now)
        sprites.each_with_index do |sp, i|
          next if sp.disposed?
          sp.angle = i.zero? ? -t * 200 : t * 70
          pulse = 1 + 0.05 * Math.sin(t * 5 + i)
          sp.zoom_x = sp.zoom_y = sp.instance_variable_get(:@yami_z) * pulse * size
          sp.opacity = sp.instance_variable_get(:@yami_op) * alpha
        end
      end

      # four arms of square "pixels", bright at the heart, fading outwards
      def swirl_bitmap
        return @swirl_bmp if @swirl_bmp && !@swirl_bmp.disposed?
        size = 320
        c = size / 2.0
        b = Bitmap.new(size, size)
        arms = 4
        n = 70
        arms.times do |arm|
          n.times do |i|
            f = i / n.to_f
            r = 8 + f * 148
            a = arm * Math::PI * 2 / arms + f * Math::PI * 2.4
            d = (2 + f * 9).round
            alpha = (255 * (1 - f)**0.7).round
            next if alpha < 8
            x = (c + r * Math.cos(a) - d / 2.0).round
            y = (c + r * Math.sin(a) - d / 2.0).round
            b.fill_rect(x, y, d, d, Color.new(185 + (60 * (1 - f)).round, 200 + (40 * (1 - f)).round, 255, alpha))
          end
        end
        b.fill_rect(c.round - 5, c.round - 5, 10, 10, Color.new(255, 255, 255, 230))
        @swirl_bmp = b
      rescue StandardError
        nil
      end

      def animate_cover
        return unless @swirl && !@swirl.empty?
        t = now - (@swirl_t0 || now)
        fade_in = [t / 0.35, 1.0].min
        a = @cover_alpha || 1.0
        # as the cover goes the swirl opens out past the screen's edges
        turn_swirl(@swirl, 1 + (1 - a) * 3.0, fade_in * a)
      rescue StandardError
        nil
      end

      def cover_opacity(f)
        @cover_alpha = f
        @cover.opacity = 255 * f if @cover
        animate_cover
      end

      def cover_off
        return unless @cover_vp
        @cover&.bitmap&.dispose
        @cover&.dispose
        (@swirl || []).each { |sp| sp.dispose unless sp.disposed? }
        @swirl = []
        @swirl_t0 = nil
        @cover_vp.dispose unless @cover_vp.disposed?
        @cover_vp = @cover = nil
      end

      def frame
        Yami::Recorder.on_update(true)
        Yami.tick
        Graphics.yami_update
      end

      def state; @state; end
      def cover; @cover; end

      # the battle's first few seconds (its own opening animation)
      def opening?
        (@state == :lift || @state == :battle) && @first_frame && now - @first_frame < 4.0
      rescue StandardError
        false
      end

      # a picture of what is under the cover (the recorder's film strip)
      def without_cover
        v = @cover_vp
        was = v && !v.disposed? && v.visible
        v.visible = false if was
        yield
      ensure
        v.visible = true if was
      end

      def flash(vp, times = 2)
        w = Sprite.new(vp)
        w.bitmap = Bitmap.new(8, 8)
        w.bitmap.fill_rect(0, 0, 8, 8, Color.new(255, 255, 255))
        w.zoom_x = screen_w / 8.0 + 1; w.zoom_y = screen_h / 8.0 + 1
        w.z = 50
        n = frames(0.06)
        times.times do
          n.times { |i| w.opacity = 255 * (1 - i.to_f / n); frame }
          n.times { |i| w.opacity = 0; frame } if times > 1
        end
        w.bitmap.dispose; w.dispose
      end

      def black(vp, z = 0)
        b = Sprite.new(vp)
        b.bitmap = Bitmap.new(8, 8)
        b.bitmap.fill_rect(0, 0, 8, 8, Color.new(0, 0, 0))
        b.zoom_x = screen_w / 8.0 + 1; b.zoom_y = screen_h / 8.0 + 1
        b.z = z
        b
      end

      def ease(t); t * t * (3 - 2 * t); end

      # ---- intros -----------------------------------------------------------------
      def play_intro
        snap = @snap
        return unless snap
        style = Yami.cfg("battle_intro_style", "swirl")
        style = "swirl" unless STYLES.include?(style)
        vp = stage
        bg = black(vp, 0)
        pic = Sprite.new(vp); pic.bitmap = snap; pic.z = 10
        pic.zoom_x = screen_w.to_f / snap.width; pic.zoom_y = screen_h.to_f / snap.height
        flash(vp, 1)
        send("intro_#{style}", vp, snap, pic)
        pic.dispose; bg.bitmap.dispose; bg.dispose
        vp.dispose
      rescue StandardError => e
        Yami.log_once("intro_play", "battle intro: #{e.class}: #{e.message} at #{e.backtrace&.first}")
      end

      # The map is pulled into a whirlpool: its tiles circle the middle,
      # faster near it, shrinking and fading, while the swirl of light grows
      # out of the centre - the same swirl that then keeps turning while the
      # battle loads, and opens up to show it
      def intro_swirl(vp, snap, pic)
        @swirl_t0 = now
        cols = 16; rows = 9
        tw = (snap.width.to_f / cols).ceil; th = (snap.height.to_f / rows).ceil
        sx = screen_w.to_f / snap.width; sy = screen_h.to_f / snap.height
        cx = screen_w / 2.0; cy = screen_h / 2.0
        tiles = []
        rows.times do |r|
          cols.times do |c|
            t = Sprite.new(vp)
            t.bitmap = snap
            t.src_rect.set(c * tw, r * th, tw, th)
            t.ox = tw / 2; t.oy = th / 2
            x0 = (c * tw + tw / 2.0) * sx; y0 = (r * th + th / 2.0) * sy
            r0 = Math.hypot(x0 - cx, y0 - cy)
            tiles << [t, r0, Math.atan2(y0 - cy, x0 - cx), 1 + 140.0 / (r0 + 70)]
            t.zoom_x = sx; t.zoom_y = sy; t.z = 20
            t.x = x0; t.y = y0
          end
        end
        pic.visible = false
        sw = swirl_sprites(vp, 30)
        n = frames(0.75)
        n.times do |i|
          t = (i + 1).to_f / n
          k = t**1.7
          tiles.each do |s, r0, a0, spin|
            a = a0 + k * Math::PI * 2.4 * spin
            r = r0 * (1 - k)
            s.x = cx + r * Math.cos(a)
            s.y = cy + r * Math.sin(a)
            s.angle = -k * 300 * spin
            s.zoom_x = sx * (1 - 0.75 * k); s.zoom_y = sy * (1 - 0.75 * k)
            s.opacity = 255 * (1 - k**1.5)
          end
          turn_swirl(sw, 0.25 + 0.75 * t, t)
          frame
        end
        tiles.each { |s, *| s.dispose }
        sw.each(&:dispose)
      end

      # the map breaks into tiles that fly apart, spin and fall away
      def intro_shatter(vp, snap, pic)
        cols = 12; rows = 7
        tw = (snap.width.to_f / cols).ceil; th = (snap.height.to_f / rows).ceil
        sx = screen_w.to_f / snap.width; sy = screen_h.to_f / snap.height
        cx = snap.width / 2.0; cy = snap.height / 2.0
        tiles = []
        rows.times do |r|
          cols.times do |c|
            t = Sprite.new(vp)
            t.bitmap = snap
            t.src_rect.set(c * tw, r * th, tw, th)
            t.ox = tw / 2; t.oy = th / 2
            x0 = c * tw + tw / 2.0; y0 = r * th + th / 2.0
            dx = x0 - cx; dy = y0 - cy
            d = Math.hypot(dx, dy).nonzero? || 1
            sp = 9 + rand * 8
            tiles << [t, x0, y0, dx / d * sp, dy / d * sp - 4, (rand - 0.5) * 30, rand * 0.18]
            t.zoom_x = sx; t.zoom_y = sy; t.z = 20
            t.x = x0 * sx; t.y = y0 * sy
          end
        end
        pic.visible = false
        n = frames(0.5)
        n.times do |i|
          t = i.to_f / n
          tiles.each do |s, x0, y0, vx, vy, spin, delay|
            k = [(t - delay) / (1 - delay), 0].max
            s.x = (x0 + vx * k * 40) * sx
            s.y = (y0 + vy * k * 40 + 260 * k * k) * sy
            s.angle = spin * k * 10
            s.zoom_x = sx * (1 - 0.6 * k); s.zoom_y = sy * (1 - 0.6 * k)
            s.opacity = 255 * (1 - k)
          end
          frame
        end
        tiles.each { |s, *| s.dispose }
      end

      # bands slide off to alternating sides, a light streak on each edge
      def intro_slice(vp, snap, pic)
        bands = 10
        bh = (snap.height.to_f / bands).ceil
        sx = screen_w.to_f / snap.width; sy = screen_h.to_f / snap.height
        strips = (0...bands).map do |i|
          s = Sprite.new(vp)
          s.bitmap = snap
          s.src_rect.set(0, i * bh, snap.width, bh)
          s.y = i * bh * sy; s.zoom_x = sx; s.zoom_y = sy; s.z = 20
          s
        end
        pic.visible = false
        n = frames(0.7)
        n.times do |f|
          t = f.to_f / n
          strips.each_with_index do |s, i|
            k = ease([[(t - i * 0.03) / 0.7, 0].max, 1].min)
            s.x = (i.even? ? -1 : 1) * k * screen_w * 1.05
            s.opacity = 255 * (1 - k * 0.3)
          end
          frame
        end
        strips.each(&:dispose)
      end

      # the map spins away into the middle, faster and faster
      def intro_vortex(vp, snap, pic)
        pic.ox = snap.width / 2; pic.oy = snap.height / 2
        pic.x = screen_w / 2; pic.y = screen_h / 2
        sx = screen_w.to_f / snap.width; sy = screen_h.to_f / snap.height
        n = frames(0.8)
        n.times do |f|
          t = f.to_f / n
          k = t * t
          pic.angle = 540 * k
          pic.zoom_x = sx * (1 - k) + 0.001; pic.zoom_y = sy * (1 - k) + 0.001
          pic.opacity = 255 * (1 - k * 0.5)
          pic.tone.set(255 * k, 255 * k, 255 * k, 0) rescue nil
          frame
        end
      end

      # the map breaks down into bigger and bigger pixels, then goes dark
      def intro_pixels(vp, snap, pic)
        sx = screen_w.to_f / snap.width; sy = screen_h.to_f / snap.height
        small = nil
        [2, 4, 8, 16, 32, 48].each_with_index do |k, i|
          small&.dispose
          small = Bitmap.new([snap.width / k, 1].max, [snap.height / k, 1].max)
          small.stretch_blt(small.rect, snap, snap.rect)
          pic.bitmap = small
          pic.zoom_x = sx * snap.width / small.width; pic.zoom_y = sy * snap.height / small.height
          frames(0.07).times { frame }
        end
        n = frames(0.3)
        n.times { |f| pic.opacity = 255 * (1 - f.to_f / n); frame }
        pic.bitmap = snap
        small&.dispose
      end

      # a circle of light closes in on the player
      def intro_iris(vp, snap, pic)
        mask = Sprite.new(vp); mask.z = 30
        w = screen_w; h = screen_h
        mask.bitmap = Bitmap.new(w / 2, h / 2) # drawn at half size, shown at full
        mask.zoom_x = 2; mask.zoom_y = 2
        cx = w / 4.0; cy = h / 4.0
        rmax = Math.hypot(cx, cy) + 2
        n = frames(0.75)
        ink = Color.new(0, 0, 0)
        n.times do |f|
          r = rmax * (1 - ease(f.to_f / n))
          b = mask.bitmap
          b.clear
          (0...b.height).each do |y|
            dy = y - cy
            if dy.abs >= r
              b.fill_rect(0, y, b.width, 1, ink)
            else
              half = Math.sqrt(r * r - dy * dy)
              l = (cx - half).floor; rr = (cx + half).ceil
              b.fill_rect(0, y, l, 1, ink) if l > 0
              b.fill_rect(rr, y, b.width - rr, 1, ink) if rr < b.width
            end
          end
          frame
        end
        mask.bitmap.dispose; mask.dispose
      end

      # ---- the way back: the map revealed from black ----------------------------
      def play_outro(shot)
        vp = stage
        bg = black(vp, 0)
        pic = Sprite.new(vp); pic.bitmap = shot; pic.z = 10
        pic.zoom_x = screen_w.to_f / shot.width; pic.zoom_y = screen_h.to_f / shot.height
        # two black bars open from the middle, the map brightening behind them
        top = black(vp, 20); bot = black(vp, 20)
        top.zoom_y = bot.zoom_y = screen_h / 16.0 + 1
        n = frames(0.35)
        n.times do |f|
          k = ease(f.to_f / n)
          top.y = -screen_h / 2.0 * k
          bot.y = screen_h / 2.0 + screen_h / 2.0 * k
          pic.tone.set(-255 * (1 - k), -255 * (1 - k), -255 * (1 - k), 0) rescue nil
          frame
        end
        [top, bot, bg].each { |s| s.bitmap.dispose; s.dispose }
        pic.dispose
        vp.dispose
      rescue StandardError => e
        Yami.log_once("outro_play", "battle outro: #{e.class}: #{e.message}")
      end
    end
  end
end
Yami.on_tick { Yami::Intro.wrap! }
# Graphics.transition, instant while the game's own battle transition is
# hidden. Hooked the way games themselves hook it (alias + redefine in the
# singleton class), never with prepend: older Essentials aliases and
# redefines transition after Yami loads, and a prepended module would sit in
# front of the game's version - the game's alias would call Yami's, Yami's
# super the game's, forever (Anil froze on its title screen).
# The game's clocks, moved on by hidden skipped frames (see intercept_update).
# Hooked like the game would hook them (alias + redefine), never prepended.
class << Time
  alias_method :yami_real_now, :now
  def now(*a, **kw)
    t = yami_real_now(*a, **kw)
    w = Yami::Intro.warp
    w > 0 ? t + w : t
  end
end
module Process
  class << self
    alias_method :yami_real_clock, :clock_gettime
    def clock_gettime(id, *unit)
      t = yami_real_clock(id, *unit)
      w = Yami::Intro.warp
      return t unless w > 0 && t.is_a?(Float) && unit.empty?
      t + w
    end
  end
end
if defined?(System) && System.respond_to?(:uptime)
  class << System
    alias_method :yami_real_uptime, :uptime
    def uptime(*a)
      t = yami_real_uptime(*a)
      w = Yami::Intro.warp
      w > 0 && t.is_a?(Numeric) ? t + w : t
    end
  end
end

if Graphics.respond_to?(:transition)
  class << Graphics
    alias_method :yami_native_transition, :transition
    def transition(*a)
      return yami_native_transition(0) if Yami::Intro.hiding?
      # A new scene fades in here before its first Graphics.update: set the
      # 16:9 layout for it now, or a map shows clipped to 4:3 (as the
      # load screen before it was) until the fade is over
      if defined?(Yami::Wide::Layers) && Yami::Wide.on?
        (Yami::Wide::Curtains.sync rescue nil)
        (Yami::Wide::Layers.sync rescue nil)
      end
      yami_native_transition(*a)
    end
  end
end

# =============================================================================
#  Battle recorder: what happens on screen, frame by frame, at a battle start
# =============================================================================
# Every battle start is timed in a short timeline (cheap: one row per game
# frame). With "Record next battle" from the in-game menu, Yami also keeps a
# film strip: a small picture every few frames - taken with Yami's black
# cover lifted, so it shows what the game is drawing underneath - and puts
# both into the next problem report: the timeline as text, the strip as a
# second picture.
module Yami
  module Recorder
    MAX_ROWS = 1200
    MAX_SHOTS = 42
    @on = false
    @armed = false

    class << self
      attr_reader :on

      def request(v)
        return if v.to_s.empty? || v == @seq
        @seq = v
        @armed = true
        Yami.status("state_msg", "#{v}|Recording the next battle start")
      end

      def dir
        d = File.join(Yami.cfg("save_dir").to_s, ".reports")
        Dir.mkdir(d) unless File.directory?(d)
        d
      end

      def sheet_path; @sheet; end
      def timeline_text; @text; end

      def now; Yami::Intro.now; end
      def ms; ((now - @t0) * 1000).round; end

      def start(own)
        @on = true
        @film = @armed
        @armed = false
        @t0 = now
        @rows = []
        @shots = []
        @n = 0
        @after = nil
        @hidden_rows = 0
        @hidden_shots = 0
        mark(own ? "battle start (Battle transitions: Yami's)" : "battle start (Battle transitions: the game's own)")
      rescue StandardError
        @on = false
      end

      def mark(what)
        return unless @on
        @rows << [ms, "## #{what}  (game clocks +#{Yami::Intro.warp.round(2)} s)"]
      end

      # where the game's code is: the first frame outside Yami
      # where the game's code is: its first frames outside Yami, past the
      # plugins that wrap Graphics.update (each shows up as an "update")
      def game_spot
        out = []
        locs = caller_locations(3, 30) || []
        locs.each_with_index do |l, i|
          p = l.path.to_s
          next if p.include?("yami_") || p.start_with?("<")
          # a Graphics.update wrapper: called from another update - skip it
          nxt = locs[i + 1]
          next if out.empty? && l.label.to_s =~ /update\z/i && nxt && nxt.label.to_s =~ /update\z/i
          out << "#{File.basename(p)}:#{l.lineno} #{l.label}"
          break if out.size >= 3
        end
        out.empty? ? "?" : out.join(" < ")
      rescue StandardError
        "?"
      end

      def on_update(drawn)
        return unless @on
        @n += 1
        st = Yami::Intro.state
        # the game's hidden frames: one row in 25 (there can be thousands)
        if (st == :hidden || st == :exit_hidden) && !drawn
          @hidden_rows = (@hidden_rows || 0) + 1
          return unless @hidden_rows % 25 == 1
        end
        ext = defined?(Yami::Wide::Spread) ? Yami::Wide::Spread.extended_count : 0
        cov = Yami::Intro.cover
        @rows << [ms, st.inspect, drawn ? "drawn" : "skipped", Graphics.frame_count.to_i, ext,
                  cov && !cov.disposed? ? cov.opacity.to_i : "-", game_spot] if @rows.size < MAX_ROWS
        hid = st == :hidden || st == :exit_hidden
        shoot(st) if @film && @n % 4 == 1 && @shots.size < MAX_SHOTS &&
                     (!hid || (@hidden_shots = (@hidden_shots || 0) + 1) <= 8)
        if st == :battle || st.nil?
          @after ||= @n
          stop if @n - @after > 75
        end
        stop if @rows.size >= MAX_ROWS
      rescue StandardError => e
        Yami.log_once("rec", "recorder: #{e.class}: #{e.message}")
        @on = false
      end

      def shoot(st)
        pic = nil
        Yami::Intro.without_cover do
          pic = Graphics.respond_to?(:yami_native_snap) ? Graphics.yami_native_snap : Graphics.snap_to_bitmap
        end
        tw = 228
        th = (tw * pic.height.to_f / pic.width).round
        small = Bitmap.new(tw, th)
        small.stretch_blt(small.rect, pic, pic.rect)
        pic.dispose
        @shots << [small, ms, st.inspect]
      rescue StandardError => e
        Yami.log_once("rec_shot", "recorder: no picture (#{e.class}: #{e.message})")
        @film = false
      end

      # the battle is over before the recorder had enough: keep what it has
      def finish
        stop if @on
      end

      def stop
        @on = false
        mark_text = []
        @rows.each do |r|
          mark_text << (r.size == 2 ? format("%6d ms  %s", *r) :
                        format("%6d ms  %-12s %-8s fc=%-6d sides=%d cover=%-4s %s", *r))
        end
        @text = mark_text.join("\n")
        IO.write(File.join(dir, "last-battle-start.txt"), @text) rescue nil
        Yami.log("battle recorder: #{@rows.size} rows#{@shots.empty? ? "" : ", #{@shots.size} pictures"}")
        write_sheet unless @shots.empty?
      rescue StandardError => e
        Yami.log("recorder: #{e.class}: #{e.message}")
      end

      def write_sheet
        cols = 6
        tw = @shots[0][0].width; th = @shots[0][0].height
        rows = (@shots.size + cols - 1) / cols
        pad = 4; lab = 16
        sheet = Bitmap.new(cols * (tw + pad) + pad, rows * (th + lab + pad) + pad)
        sheet.fill_rect(sheet.rect, Color.new(20, 20, 28))
        sheet.font.size = 12
        @shots.each_with_index do |(b, t, st), i|
          x = pad + (i % cols) * (tw + pad)
          y = pad + (i / cols) * (th + lab + pad)
          sheet.blt(x, y + lab, b, b.rect)
          sheet.font.color = Color.new(230, 230, 240)
          sheet.draw_text(x + 2, y, tw - 4, lab, "#{t} ms  #{st}")
          b.dispose
        end
        @shots.clear
        @sheet = File.join(dir, "battle-start-#{Time.now.strftime("%H%M%S")}.png")
        sheet.to_file(@sheet) if sheet.respond_to?(:to_file)
        sheet.dispose
        Yami.status("state_msg", "#{Time.now.to_i}|Battle start recorded - send it with Report a problem")
      rescue StandardError => e
        Yami.log("recorder: film strip failed: #{e.class}: #{e.message}")
      end
    end
  end
end

