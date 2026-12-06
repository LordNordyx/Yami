# =============================================================================
#  Yami Ruby 1.8 compatibility
#
#  RPG Maker XP shipped Ruby 1.8; the engine runs Ruby 3.1. Two parts:
#
#  1. Yami.fix_script(source, name, message) — called by the engine only when
#     a game script fails to compile. It rewrites the 1.8 constructs that are
#     syntax errors today and returns the result if it compiles (otherwise nil,
#     and the original error is shown). Scripts that compile are never touched.
#
#  2. Methods 1.8 had and modern Ruby removed, added only when missing.
#
#  NOTE: never use print/p here (RGSS shows a message box).
# =============================================================================

module Yami
  module Ruby18
    module_function

    def log(msg)
      if Yami.respond_to?(:log) then Yami.log(msg)
      else (STDERR.write("[yami] #{msg}\n") rescue nil)
      end
    end

    # --- \xHH escapes ≥ 0x80 inside regexp literals --------------------------
    # 1.8 regexps were byte-based; in a UTF-8 regexp "\x9f" is an invalid
    # multibyte escape. Use the code point instead (what the authors meant for
    # control/Latin-1 ranges); a range ending at \xff means "any non-ASCII".
    HIGH_ESC = /\\x([89a-fA-F][0-9a-fA-F])/

    def fix_regexp_body(body)
      body = body.gsub(/\\x([0-7][0-9a-fA-F])-\\x[fF][fF]/) { "\\x#{$1}-\\u{10FFFF}" }
      body = body.gsub(/\\x([89a-fA-F][0-9a-fA-F])-\\x[fF][fF]/) { "\\u00#{$1.upcase}-\\u{10FFFF}" }
      body.gsub(HIGH_ESC) { "\\u00#{$1.upcase}" }
    end

    # Regexp literal: a '/' where an operand is expected (after an operator,
    # '(' ',' or a keyword), up to the next unescaped '/' on the same line.
    REGEXP_LITERAL = %r{
      (?<pre>(?:^|[=~(,!|&\{\[;?:]|\b(?:when|if|elsif|unless|while|until|and|or|not|return|split|scan|sub!?|gsub!?|match|index|slice!?|grep|=~))\s*)
      /(?<body>(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n\[])+)/(?<flags>[imxounse]*)
    }x

    def fix_regexps(src)
      src.gsub(REGEXP_LITERAL) do
        m = Regexp.last_match
        body = m[:body]
        if body =~ HIGH_ESC && !m[:flags].include?("n")
          "#{m[:pre]}/#{fix_regexp_body(body)}/#{m[:flags]}"
        else
          m[0]
        end
      end
    end

    # --- `when x: stmt` → `when x then stmt` ---------------------------------
    WHEN_COLON = /^(\s*when\s+(?:[^:'"\n#]|::|'[^'\n]*'|"[^"\n]*")+?)\s*:(?=\s|$)(?!:)/

    def fix_when_colon(src)
      src.gsub(WHEN_COLON) { "#{$1} then" }
    end

    # --- `if x: stmt` / `unless x: stmt` (1.8) → `then` ------------------------
    IF_COLON = /^(\s*(?:if|elsif|unless)\s+(?:[^:?'"\n#]|::|'[^'\n]*'|"[^"\n]*")+?)\s*:(?=\s+\S)(?!:)/

    def fix_if_colon(src)
      src.gsub(IF_COLON) { "#{$1} then" }
    end

    RULES = %i[fix_regexps fix_when_colon fix_if_colon].freeze

    def translate(src)
      RULES.reduce(src) { |s, rule| send(rule, s) }
    end

    def compiles?(src, name)
      RubyVM::InstructionSequence.compile(src, name.to_s)
      true
    rescue SyntaxError
      false
    end
  end

  def self.fix_script(src, name, message)
    first = message.to_s.lines.first.to_s.strip
    fixed = Ruby18.translate(src.dup.force_encoding(Encoding::UTF_8))
    if fixed == src
      Ruby18.log("script #{name}: no Ruby 1.8 fix for: #{first}")
      return nil
    end
    unless Ruby18.compiles?(fixed, name)
      Ruby18.log("script #{name}: Ruby 1.8 rewrite still doesn't compile (#{first})")
      return nil
    end
    Ruby18.log("script #{name}: applied Ruby 1.8 compatibility (#{first})")
    fixed
  rescue StandardError => e
    Ruby18.log("script #{name}: fix_script failed: #{e.class}: #{e.message}")
    nil
  end
end

# ---------------------------------------------------------------------------
#  Ruby 1.8 core methods that 1.9+ removed. RPG Maker XP and VX ran Ruby 1.8,
#  so every script in those games was written expecting them; restoring them
#  matches what the code was tested against. VX Ace (Ruby 1.9) is left alone.
#  Each is defined only if missing.
# ---------------------------------------------------------------------------
module Yami
  module Ruby18
    def self.rgss
      v = (defined?(Yami) && Yami.respond_to?(:cfg)) ? Yami.cfg("rgss").to_i : 0
      v = ENV["YAMI_RGSS"].to_i if v == 0
      v == 0 ? 1 : v
    end

    def self.define_missing(klass, name, &body)
      return if klass.method_defined?(name) || klass.private_method_defined?(name)
      klass.send(:define_method, name, &body)
    end

    def self.define_missing_singleton(klass, name, &body)
      return if klass.respond_to?(name, true)
      klass.define_singleton_method(name, &body)
    end

    def self.install_core_shims
      # Thread.critical= was 1.8's "don't switch threads" flag; with the GVL and a
      # single game thread a no-op is equivalent.
      define_missing_singleton(Thread, :critical) { @yami_critical || false }
      define_missing_singleton(Thread, :critical=) { |v| @yami_critical = v ? true : false }
      define_missing_singleton(Thread, :exclusive) { |&b| b.call }

      define_missing(Hash, :index) { |value| key(value) }
      define_missing(Hash, :indexes) { |*keys| values_at(*keys) }
      define_missing(Hash, :indices) { |*keys| values_at(*keys) }
      define_missing(Array, :nitems) { count { |x| !x.nil? } }
      define_missing(Array, :choice) { sample }
      define_missing(Array, :indexes) { |*i| values_at(*i) }
      define_missing(Array, :indices) { |*i| values_at(*i) }
      define_missing(String, :each) { |*a, &b| each_line(*a, &b) }
      define_missing(Object, :id) { object_id }
      define_missing(Object, :type) { self.class }
      define_missing(Object, :to_a) { [self] }
      install_proc18
      install_char_compare
      install_getc18
      install_text18
    end

    # More 1.8 habits older Essentials games (Insurgence, Uranium and other
    # v13-v17 games) rely on:
    #  - String#to_a was its lines;
    #  - Array#to_s joined the items ("12", not "[1, 2]") - text built as
    #    "#{list}" or list.to_s showed brackets and quotes. Only for the
    #    game's own code; Ruby's and Yami's keep the modern form;
    #  - Iconv (1.8's text-encoding library), used by some message and
    #    name-entry scripts: a small stand-in on top of String#encode.
    def self.install_text18
      unless String.instance_method(:to_a).owner == String
        String.send(:define_method, :to_a) { lines }
      end
      unless Array.ancestors.include?(ArrayToS18)
        Array.prepend(ArrayToS18)
      end
      unless defined?(::Iconv)
        iconv = Class.new do
          class << self
            def conv(to, from, str)
              str.to_s.dup.force_encoding(norm(from)).encode(norm(to), invalid: :replace, undef: :replace, replace: "?")
            end
            def iconv(to, from, *strs); strs.map { |x| conv(to, from, x) }; end
            def norm(e); e.to_s.sub(/\/\/.*\z/, "").sub(/\Autf8\z/i, "UTF-8"); end
          end
          def initialize(to, from); @to = to; @from = from; end
          def iconv(str); str.nil? ? "" : self.class.conv(@to, @from, str); end
          def close; end
        end
        Object.const_set(:Iconv, iconv)
        Object.const_set(:IconvIllegalSequence, Class.new(StandardError)) unless defined?(::IconvIllegalSequence)
      end
    end

    module ArrayToS18
      def to_s
        loc = caller_locations(1, 1)&.first
        Yami::Ruby18.game_caller?(loc) ? join : super
      end
    end

    # Ruby 1.8's getc returned the byte as an Integer; since 1.9 it is a
    # one-character String. Essentials reads its binary data (Pokédex: growth
    # rate, types, base stats ...) through getc - File#getc, and its own
    # StringInput class, whose getc is `@string[@pos]` (also an Integer in
    # 1.8). Read as Strings, a Pokémon's growth rate becomes "\x01" and
    # creating one fails (Xenoverse starter: comparison of String with 6 /
    # no implicit conversion). For the game's own code, getc gives the byte
    # again, as it did under 1.8.
    def self.game_caller?(loc)
      path = loc&.path.to_s
      !path.empty? && !path.start_with?("/", "<") && path !~ /\A[A-Za-z]:|yami_/
    end

    module Getc18IO
      def getc
        c = super
        c.is_a?(String) && Yami::Ruby18.game_caller?(caller_locations(1, 1)&.first) ? c.ord : c
      end
    end

    module Getc18Game
      def getc
        c = super
        c.is_a?(String) && c.length == 1 ? c.ord : c
      end
    end

    def self.install_getc18
      IO.prepend(Getc18IO) unless IO.ancestors.include?(Getc18IO)
      # the game's StringInput is defined later, as its scripts load
      @getc_tp ||= TracePoint.new(:class) do |tp|
        k = tp.self
        if k.is_a?(Class) && k.name == "StringInput" && !k.ancestors.include?(Getc18Game)
          k.prepend(Getc18Game)
          log("ruby 1.8: StringInput#getc returns bytes as numbers")
        end
      end
      @getc_tp.enable
      if defined?(::StringInput) && !::StringInput.ancestors.include?(Getc18Game)
        ::StringInput.prepend(Getc18Game)
      end
    end

    # Ruby 1.8: `str[i]` and `?c` were Integers (character codes); since 1.9
    # they are one-character Strings. Game code comparing them with numbers
    # (`text[i] < 6`, `c >= 48`) now raises "comparison of String with 6
    # failed". Only a comparison that would raise anyway changes: a
    # one-character String against an Integer compares its character code,
    # which is what the same line did under 1.8.
    module CharCompare18
      %i[< > <= >=].each do |op|
        define_method(op) do |o|
          if o.is_a?(Integer) && length == 1
            Yami::Ruby18.note_char(op, o, caller_locations(1, 1)&.first)
            ord.send(op, o)
          else
            super(o)
          end
        end
      end
    end

    def self.install_char_compare
      String.prepend(CharCompare18) unless String.ancestors.include?(CharCompare18)
    end

    def self.note_char(op, o, loc)
      @char_noted ||= {}
      where = loc ? "#{File.basename(loc.path.to_s)}:#{loc.lineno}" : "?"
      return if @char_noted[where]
      @char_noted[where] = true
      log("ruby 1.8: character compared with a number (#{op} #{o}) at #{where}: used its code")
    end

    # Ruby 1.8's Kernel#proc made a lambda: `return` inside it returned from the
    # proc. Since 1.9 it is a plain Proc, whose `return` tries to leave the
    # method that created it; if that method has finished (handlers defined at
    # script load and called later, as custom pause menus do), Ruby raises
    # LocalJumpError "unexpected return". This turns that case back into the
    # 1.8 result: the proc returns the value. Arity/parameters are preserved
    # (Essentials' events dispatch on callback.arity); lambda and Proc.new
    # are untouched.
    RET_CACHE = {}
    # does the block (or a block inside it) contain a `return`?
    # Only the game's own scripts (loaded under relative names: "Main",
    # "048_Scene_Map.rb"), never Ruby's library or Yami; and not when the block
    # uses `yield` (a method can't reach the original block).
    def self.returns?(body)
      key = body.source_location
      return RET_CACHE[key] if key && RET_CACHE.key?(key)
      file = key ? key[0].to_s : ""
      found = if file.start_with?("/", "<") || file.include?("yami_") || file =~ /\A[A-Za-z]:[\\\/]/
                false
              else
                begin
                  code = RubyVM::InstructionSequence.of(body).to_a
                  has = lambda { |t, op| t.is_a?(Array) && ((t[0] == op && (op != :throw || t[1] == 1)) || t.any? { |x| has.(x, op) }) }
                  has.(code, :throw) && !has.(code, :invokeblock)
                rescue StandardError
                  false
                end
              end
      RET_CACHE[key] = found if key
      found
    end

    @n = 0
    # the block as a method of the same object (same self, same closure):
    # `return` then leaves just this method
    def self.as_method(body)
      recv = body.binding.receiver
      name = :"__yami_proc18_#{@n += 1}"
      recv.singleton_class.send(:define_method, name, &body)
      recv.singleton_class.send(:private, name)
      recv.method(name)
    rescue StandardError, TypeError
      nil
    end

    # a plain proc's lenient arguments, for a method's strict ones:
    # one array spread over several parameters, extras dropped, missing = nil
    def self.proc_args(params, a)
      lead = params.count { |t, _| t == :req || t == :opt }
      req = params.count { |t, _| t == :req }
      rest = params.any? { |t, _| t == :rest }
      a = a[0].to_ary if a.size == 1 && (lead > 1 || (lead >= 1 && rest)) && a[0].respond_to?(:to_ary)
      a = a.first(lead) unless rest
      a += [nil] * (req - a.size) if a.size < req
      a
    end

    def self.install_proc18
      return if Kernel.private_method_defined?(:yami_proc19)
      Kernel.module_eval do
        alias_method :yami_proc19, :proc
        private :yami_proc19
        def proc(&body)
          return yami_proc19 unless body # raises as Ruby 3 does without a block
          return body if body.lambda?
          # A `return` in it would leave the method the block was written in;
          # for scripts loaded inside a still-running method (Xenoverse: the
          # whole game runs inside load_scripts_from_folder) that silently
          # ends the game. Ruby 1.8 returned from the proc: make it a method.
          if ::Yami::Ruby18.returns?(body) && (m = ::Yami::Ruby18.as_method(body))
            arity = body.arity
            params = body.parameters
            shape = m.parameters   # the method's (strict) view: required vs optional
            wrapped = ::Proc.new { |*a, &blk| m.call(*::Yami::Ruby18.proc_args(shape, a), &blk) }
            wrapped.define_singleton_method(:arity) { arity }
            wrapped.define_singleton_method(:parameters) { params }
            wrapped.define_singleton_method(:source_location) { body.source_location }
            return wrapped
          end
          wrapped = ::Proc.new do |*a, &blk|
            begin
              body.call(*a, &blk)
            rescue LocalJumpError => e
              raise unless e.reason == :return
              e.exit_value
            end
          end
          wrapped.define_singleton_method(:arity) { body.arity }
          wrapped.define_singleton_method(:parameters) { body.parameters }
          wrapped.define_singleton_method(:source_location) { body.source_location }
          wrapped
        end
        private :proc
      end
    end
  end
end

# Only for games written for RPG Maker's Ruby 1.8: Essentials v19+, the
# Reborn family and Infinite Fusion are written for modern Ruby (they ship
# for mkxp-z), and some of these shims would change what they expect.
module Yami
  module Ruby18
    def self.legacy?
      r = (defined?(Yami) && Yami.respond_to?(:cfg)) ? Yami.cfg("ruby").to_s : ""
      r != "modern"
    end
  end
end
if Yami::Ruby18.rgss <= 2 && Yami::Ruby18.legacy?
  Yami::Ruby18.install_core_shims
elsif Yami::Ruby18.rgss <= 2
  Yami::Ruby18.log("modern-Ruby game (ships for mkxp-z): Ruby 1.8 compatibility layer off")
end

unless defined?(Fixnum)
  Fixnum = Integer
  Bignum = Integer
end
