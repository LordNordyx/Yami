# Battle intros: Yami's own replace the game's (hidden, fast-forwarded);
# the battle itself draws normally; the way back is Yami's too.
require_relative "es_stubs"
require "tmpdir"
SCRIPTS = File.expand_path("../../app/src/main/assets/yami/scripts", __dir__)
$fails = 0
def check(name, cond); puts "#{cond ? 'PASS' : 'FAIL'} #{name}"; $fails += 1 unless cond; end
work = Dir.mktmpdir("yami-intro")
File.write(File.join(work, "y.cfg"), "mode=play\nrgss=1\nwidescreen=off\nsave_dir=#{work}\n")
ENV["YAMI_CFG"] = File.join(work, "y.cfg")
Dir.chdir(work)
%w[yami_runtime.rb yami_ruby18.rb yami_win32.rb].each { |f| load File.join(SCRIPTS, f) }
class Tone; def set(*); end; end
class Sprite; def tone; @tone ||= Tone.new; end; end unless Sprite.method_defined?(:tone)
module Graphics
  class << self
    alias_method :stub_draw, :yami_update
    def yami_update(*); $draws += 1; self.frame_count = frame_count.to_i + 1; stub_draw; end
    def yami_native_snap(*); Bitmap.new(640, 480); end
  end
end
$draws = 0
module Graphics; class << self; def yami_native_transition(d = 8, *); $transitions << d; end; def freeze; end; end; end
$transitions = []
eval(<<~RB, TOPLEVEL_BINDING, "100:PField_Field")
  def pbBattleAnimation(bgm = nil)
    $log << :bgm
    40.times { Graphics.update }          # the game's own intro: 40 frames
    start = Graphics.frame_count          # ...and a wait timed on the frame counter (Anil)
    $waited = 0
    until Graphics.frame_count - start >= 60
      Graphics.update
      $waited += 1
      break if $waited > 5000
    end
    t0 = Time.now; m0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)   # ...and one on the clock (Anil)
    $clock_waited = 0
    until Time.now - t0 >= 0.5 && Process.clock_gettime(Process::CLOCK_MONOTONIC) - m0 >= 0.5
      Graphics.update
      $clock_waited += 1
      break if $clock_waited > 100_000
    end
    Graphics.freeze; Graphics.transition(20)
    yield if block_given?
    30.times { Graphics.update }          # its way back: 30 frames
    $log << :back
  end
RB
# the battle's scene: an opening animation (backdrop and bases sliding in,
# the black fading off), then its first message
eval(<<~RB, TOPLEVEL_BINDING, "200:PokeBattle_Scene")
  class PokeBattle_Scene
    def pbStartBattle
      30.times { Graphics.update }        # the opening slide: 30 frames
      pbDisplayMessage("A wild Pidgey appeared!")
    end
    def pbDisplayMessage(t); $said = t; end
  end
RB
def battle
  $log = []
  pbBattleAnimation do
    $log << :battle
    $cover_at_start = !Yami::Intro.instance_variable_get(:@cover_vp).nil?
    before = $draws
    PokeBattle_Scene.new.pbStartBattle
    $opening_draws = $draws - before
    $cover_after_opening = !Yami::Intro.instance_variable_get(:@cover_vp).nil?
    before = $draws
    30.times { Graphics.update }
    $battle_draws = $draws - before
    $cover_in_battle = Yami::Intro.instance_variable_get(:@cover_vp)
  end
end
61.times { Graphics.update }   # scripts loaded: the transition gets wrapped
$scene = Object.new
Yami::Intro.wrap!
Yami::Intro::STYLES.each do |style|
  Yami::CFG["battle_intro_style"] = style
  $draws = 0
  battle
  check "#{style}: the game's own steps still happen (music, battle, return)", $log == %i[bgm battle back]
  check "#{style}: the battle's opening runs hidden and fast, until it first speaks",
        $cover_at_start && $cover_after_opening && $opening_draws <= 2 && $said
  check "#{style}: then the battle draws every frame, the cover gone within 30 frames (the swirl opens out)",
        $battle_draws == 30 && $cover_in_battle.nil?
  check "#{style}: Yami's intro and outro were drawn", $draws > 20
  check "#{style}: the game's hidden frames were mostly skipped", $draws - 30 < 40 + 30 + 40 + 20
  check "#{style}: nothing left on screen", Yami::Intro.instance_variable_get(:@cover_vp).nil? &&
        Yami::Intro.instance_variable_get(:@state).nil?
end
check "while hidden, the game's own Graphics.transition finishes at once", $transitions.include?(0)
check "a wait timed on Graphics.frame_count takes its own number of updates while hidden", $waited <= 61
check "a wait timed on the clock (Time.now, monotonic) passes in a frame per update while hidden", $clock_waited.between?(1, 40)
check "Time.now still takes its keyword", (Time.now(in: "+01:00") rescue nil).is_a?(Time)
$transitions.clear
# the battle recorder: armed from the in-game menu, it times and films the next battle start
Yami::CFG["battle_intro_style"] = "shatter"
Yami::Recorder.request("1-1")
battle
tl = Yami::Recorder.timeline_text.to_s
check "recorder: the battle start timed frame by frame, with its phases",
      tl.include?("## Yami's intro starts") && tl.include?("## the battle begins") &&
      tl.include?("## cover gone") && tl.lines.count { |l| l.include?("fc=") } > 20
check "recorder: each row says where the game's code is", tl.include?("PField_Field") || tl.include?("100")
check "recorder: the timeline goes into the next report", Yami::Inspector.report.include?("== Last battle start")
Yami::CFG["battle_intro"] = "game"
$transitions.clear
$draws = 0
battle
check "Battle intro: game's own - every frame of it drawn, its transition as written",
      $log == %i[bgm battle back] && $draws >= 40 + 60 + 30 + 30 + 30 && $clock_waited == $draws - 190 && $transitions == [20]
# older Essentials aliases and redefines Graphics.transition after Yami
# loads (Anil froze on its title screen when Yami's hook recursed with it)
eval(<<~RB, TOPLEVEL_BINDING, "030:Transitions")
  module Graphics
    class << self
      alias_method :transition_KGC, :transition
      def transition(duration = 8, filename = "", vague = 20)
        $game_transition = duration
        transition_KGC(duration, filename, vague)
      end
    end
  end
RB
ok = begin
  Graphics.transition(12)
  true
rescue SystemStackError
  false
end
check "a game redefining Graphics.transition on top of Yami's: no endless loop", ok && $game_transition == 12
exit($fails.zero? ? 0 : 1)
