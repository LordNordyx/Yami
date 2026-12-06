# 16:9 menus: the game's UI parts are moved sideways (drawn shifted by the
# engine) - a battle laid out for 640x480 on a 852x480 screen.
require_relative "es_stubs"
require "tmpdir"
SCRIPTS = File.expand_path("../../app/src/main/assets/yami/scripts", __dir__)
$fails = 0
def check(name, cond); puts "#{cond ? 'PASS' : 'FAIL'} #{name}"; $fails += 1 unless cond; end
work = Dir.mktmpdir("yami-wui")
File.write(File.join(work, "y.cfg"), "mode=play\nrgss=1\nwidescreen=panoramic\nratio=#{16.0 / 9}\nsave_dir=#{work}\n")
ENV["YAMI_CFG"] = File.join(work, "y.cfg")
Dir.chdir(work)
%w[yami_runtime.rb yami_ruby18.rb yami_win32.rb].each { |f| load File.join(SCRIPTS, f) }
class Scene_Battle; def main; end; end
$scene = Scene_Battle.new
3.times { Graphics.update }
check "panoramic UI box", Graphics.ui_clip == [106, 0, 640, 480]

sprite = lambda do |vp, x, y, w, h|
  sp = Sprite.new(vp); sp.bitmap = Bitmap.new(w, h); sp.src_rect = Rect.new(0, 0, w, h); sp.x = x; sp.y = y; sp.opacity = 255; sp
end
bvp = Viewport.new(0, 0, 640, 480)
bg = sprite.(bvp, 0, 0, 640, 480)
ally = sprite.(bvp, 96, 250, 128, 128)
foe = sprite.(bvp, 420, 60, 128, 128)
mid = sprite.(bvp, 300, 200, 40, 40)
box = sprite.(bvp, 370, 300, 260, 80)
hp = sprite.(bvp, 500, 340, 96, 6)
sw_class = Class.new(Window) { def initialize(vp, parts); super(vp); @sprites = parts; end }
frame = sprite.(bvp, 400, 380, 16, 16)
text = sprite.(bvp, 420, 390, 180, 60)
cmd = sw_class.new(bvp, { "corner" => frame, "contents" => text })
cmd.x = 400; cmd.y = 380; cmd.width = 240; cmd.height = 100
msg = Window.new(bvp); msg.x = 0; msg.y = 380; msg.width = 640; msg.height = 100
list_vp = Viewport.new(40, 40, 200, 300)
2.times { Graphics.update }
sh = ->(o) { o.yami_shift || 0 }
check "full-screen background stays centred", sh.(bg) == 0
check "full-width text box stays centred", sh.(msg) == 0
check "left battler to the left edge, right one to the right", sh.(ally) == -106 && sh.(foe) == 106
check "the middle stays put", sh.(mid).abs < 20
check "HP bar moves with its databox", sh.(hp) == sh.(box) && sh.(box) > 0
check "an Essentials window moves as one", sh.(frame) == sh.(text) && sh.(text) == sh.(cmd) && sh.(cmd) > 0
check "a smaller viewport moves as one", sh.(list_vp) < 0
check "blurred sides painted behind the UI", Graphics.ambient && Graphics.ambient[3] == true
# the battle background carries on into the sides: its edges, mirrored
field = Sprite.new(bvp); field.bitmap = Bitmap.new("Graphics/Battlebacks/field"); field.src_rect = Rect.new(0, 0, 640, 480)
field.opacity = 255; field.z = 0
Graphics.update
left, right = Yami::Wide::Spread.instance_variable_get(:@ext)[field]&.sort_by { |o| o.yami_shift || 0 }
check "background extended into both sides", left && right && left.bitmap.equal?(field.bitmap) && right.bitmap.equal?(field.bitmap)
check "  left: the background's left edge, mirrored, drawn in the left side",
      left && left.mirror && left.src_rect.x == 0 && left.src_rect.width == 106 && left.x == 0 && left.yami_shift == -106
check "  right: its right edge, mirrored, drawn in the right side",
      right && right.mirror && right.src_rect.x == 640 - 106 && right.x == 640 - 106 && right.yami_shift == 106
check "  under the background and its battlers", left && left.z < field.z && (field.yami_shift || 0) == 0
# a battle camera: the background twice the size, zoomed, panned right
field.src_rect = Rect.new(0, 0, 800, 480); field.zoom_x = 2.0; field.zoom_y = 2.0; field.ox = 100; field.x = 0
Graphics.update
# screen x 0 shows picture x 100, screen x 640 shows picture x 420
check "zoomed, panning background: the strips at the screen edges",
      left.src_rect.x == 100 && left.src_rect.width == 53 && left.zoom_x == 2.0 &&
      right.src_rect.x == 420 - 53 && right.x == 640 - 106
field.src_rect = Rect.new(0, 0, 640, 480); field.zoom_x = 1.0; field.zoom_y = 1.0; field.ox = 0
field.opacity = 30
Graphics.update
check "background fading in: its sides follow from the first frame", left.visible && left.opacity == 30
field.opacity = 255
# Essentials v20/21: the battle's backdrop slides in from the right as it opens
field.x = 320
Graphics.update
check "a background off to the side outside a battle's opening: not extended", !left.visible && !right.visible
module Yami::Intro; class << self; alias_method :yami_t_opening, :opening?; def opening?; true; end; end; end
Graphics.update
check "battle opening, backdrop sliding in: mirrored from its own left edge out to the side",
      left.visible && left.src_rect.x == 0 && left.src_rect.width == 320 + 106 && left.x == 0 && left.yami_shift == -106
check "  the right side still from the screen's edge", right.visible && right.src_rect.x == 320 - 106 && right.x == 640 - 106
field.x = 0
Graphics.update
check "slide done: back to the plain edges", left.src_rect.width == 106 && left.x == 0
module Yami::Intro; class << self; alias_method :opening?, :yami_t_opening; end; end
Yami::Features::STATE["wide_bg"] = false
Graphics.update
check "extended backgrounds off: the sides hidden", !left.visible && !right.visible
Yami::Features::STATE["wide_bg"] = true
field.dispose
Graphics.update
check "background gone: its sides gone too", left.disposed? && right.disposed?
# Elite Battle System (Xenoverse): the battle in a viewport shorter than the
# screen, its background a drawn canvas, zoomed and panned by the camera
ebs_vp = Viewport.new(0, 0, 640, 360)
ebs_bg = sprite.(ebs_vp, 0, 0, 900, 400); ebs_bg.zoom_x = 1.2; ebs_bg.zoom_y = 1.2; ebs_bg.ox = 80
ebs_foe = sprite.(ebs_vp, 440, 80, 96, 96)
Graphics.update
check "EBS: battlers in a shorter battle viewport still spread", (ebs_foe.yami_shift || 0) > 0
check "EBS: its drawn, zoomed, panned background extended",
      Yami::Wide::Spread.instance_variable_get(:@ext)[ebs_bg]&.all?(&:visible)
[ebs_bg, ebs_foe].each(&:dispose); ebs_vp.dispose
# drawn layers: a battle intro's solid black bar is extended, a see-through text canvas is not
class Bitmap
  def get_pixel(x, y); Color.new(0, 0, 0, @solid ? 255 : 0); end
  attr_accessor :solid
end
bar = sprite.(bvp, 0, 0, 640, 200); bar.bitmap.solid = true; bar.z = 50
txt = sprite.(bvp, 0, 0, 640, 480); txt.z = 60
Graphics.update
exts = ->(o) { Yami::Wide::Spread.instance_variable_get(:@ext)[o] }
check "solid drawn bar (battle intro) extended into the sides", exts.(bar)&.all?(&:visible)
check "see-through text canvas not extended", exts.(txt).nil?
bar.dispose; txt.dispose
# battle transitions: the game's pbBattleAnimation (a UI-side section)
# snapshots the screen and animates it; the battle runs inside its block
eval(<<~RB, TOPLEVEL_BINDING, "100:PField_Field")
  def pbBattleAnimation(bgm = nil)
    $t_width = Graphics.width
    $t_vp = Viewport.new(0, 0, Graphics.width, Graphics.height)
    $t_snap = Graphics.snap_to_bitmap
    yield if block_given?
    $t_after = Graphics.width
  end
  def pbWildBattle
    pbBattleAnimation { $b_width = Graphics.width; $b_vp = Viewport.new(0, 0, Graphics.width, Graphics.height) }
  end
RB
module Graphics; class << self; def yami_native_snap(*); Bitmap.new(852, 480); end; end; end
61.times { Graphics.update }
eval("pbWildBattle", TOPLEVEL_BINDING, "101:Battle_Start")
check "transition sees the whole screen width", $t_width == 852 && $t_after == 852
check "transition viewport spans the whole screen", $t_vp.rect.width == 852 && $t_vp.yami_unclipped
check "transition snapshot is the whole screen", $t_snap.width == 852
check "the battle inside it keeps the game's width (wide menus lay it out)", $b_width == 640 && $b_vp.rect.width == 640
eval(<<~RB, TOPLEVEL_BINDING, "053_Transitions.rb")
  def yami_test_transition; $tr_width = Graphics.width; end
RB
eval("yami_test_transition", TOPLEVEL_BINDING, "120:Scene_Something")
check "screen transitions section draws at full width", $tr_width == 852
# a battler sliding in across the screen never jumps
xs = (0..20).map { |i| foe.x = 640 - i * 30; Graphics.update; foe.x + sh.(foe) }
check "a part sliding across moves smoothly", xs.each_cons(2).all? { |a, b| (a - b).abs <= 30 + 30 }
# Essentials v21 party panel: one sprite keeping its background, HP bar and
# icon as sprites of its own - they move together
panel_class = Class.new(Sprite) do
  def initialize(vp, mk)
    super(vp)
    self.bitmap = Bitmap.new(256, 96); self.src_rect = Rect.new(0, 0, 256, 96); self.x = 0; self.y = 100; self.opacity = 255
    @bg = mk.(vp, 0, 100, 256, 96)
    @hpbar = mk.(vp, 120, 140, 96, 8)
    @parts = { "icon" => mk.(vp, 10, 110, 64, 64) }
  end
  attr_reader :bg, :hpbar, :parts
end
pn = panel_class.new(bvp, sprite)
Graphics.update
check "a panel's own sprites (background, HP bar, icon) move with it",
      sh.(pn) != 0 && [pn.bg, pn.hpbar, pn.parts["icon"]].all? { |x| sh.(x) == sh.(pn) }
pn.bg.dispose; pn.hpbar.dispose; pn.parts["icon"].dispose; pn.dispose
# a menu painted as one picture: the boxes in the background art, the text
# on a full-screen canvas - nothing moves out of its box
bg.bitmap.solid = true
art = Sprite.new(bvp); art.bitmap = Bitmap.new("Graphics/Pictures/trainercard"); art.src_rect = Rect.new(0, 0, 640, 480); art.opacity = 255
canvas = sprite.(bvp, 0, 0, 640, 480)
Graphics.update
check "painted menu (picture + text canvas): its parts stay in their boxes",
      [ally, foe, box, hp, frame, cmd].all? { |o| sh.(o) == 0 } && sh.(list_vp) == 0
canvas.dispose
Graphics.update
check "  without the text canvas the parts spread again", sh.(ally) < 0
art.dispose
# the battle's own bag / party / summary: 4:3 while it is up
eval("class PokemonParty_Scene; def pbStartScene(*); end; def pbEndScene; end; end", TOPLEVEL_BINDING, "300:UI_Party")
Yami::Intro.hook_menus!
2.times { Graphics.update }
spread_before = sh.(foe)
party = PokemonParty_Scene.new
party.pbStartScene
2.times { Graphics.update }
check "a menu opened in a battle (party): stays 4:3, the battle's spreading steps aside", spread_before != 0 && sh.(foe) == 0
party.pbEndScene
2.times { Graphics.update }
check "  closed: the battle spreads out again", sh.(foe) == spread_before
# other menus stay 4:3: nothing spread, nothing mirrored
$scene = Object.new
2.times { Graphics.update }
check "outside battles: menus stay 4:3 (no spreading)", [ally, foe, box, cmd].all? { |o| sh.(o) == 0 }
$scene = Scene_Battle.new
Yami::Features::STATE["wide_ui"] = false
2.times { Graphics.update }
check "wide menus off (live): everything back in place", [bg, ally, foe, box, hp, frame, text, cmd, list_vp].all? { |o| sh.(o) == 0 }
check "sides painted over the box again (no spread)", Graphics.ambient.nil? || Graphics.ambient[3] != true
exit($fails.zero? ? 0 : 1)
