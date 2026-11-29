require_relative "es_stubs"
require "tmpdir"
w = Dir.mktmpdir
File.write(File.join(w, "y.cfg"), "mode=play\nrgss=1\nwidescreen=off\nsave_dir=#{w}\n")
ENV["YAMI_CFG"] = File.join(w, "y.cfg"); Dir.chdir(w)
%w[yami_runtime.rb yami_ruby18.rb yami_win32.rb].each { |f| load File.join(File.expand_path("../../app/src/main/assets/yami/scripts", __dir__), f) }
# Essentials 16/17 WeakRef (BitmapCache), as shipped
class WeakRef
  class RefError < StandardError; end
  @@id_map = {}; @@id_rev_map = {}
  def initialize(orig, id = nil)
    @__id = id || orig.__id__
    @@id_map[@__id] = [self.__id__]; @@id_rev_map[self.__id__] = @__id
  end
  def __getobj__
    raise RefError, "Illegal Reference - probably recycled" unless @@id_map.key?(@__id)
    begin
      ObjectSpace._id2ref(@__id)
    rescue RangeError
      raise RefError, "Illegal Reference - probably recycled"
    end
  end
  def weakref_alive?; @@id_rev_map[self.__id__] == @__id; end
end
live = "bitmap"
a = WeakRef.new(live)
dead = WeakRef.new(nil, 80_000_000)   # freed, finalizer not run yet
Yami.tick rescue (Graphics.update rescue nil)
Yami.instance_variable_get(:@once_hooks).each { |c, b| b.call if c.call } if Yami.instance_variable_get(:@once_hooks)
ok = a.weakref_alive? && a.__getobj__ == "bitmap" && !dead.weakref_alive? && dead.__getobj__.nil?
puts "#{ok ? "PASS" : "FAIL"} Essentials WeakRef: freed bitmap reads as gone, live one still works"
exit(1) unless ok
