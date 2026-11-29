class Scene_Map
  def main
    loop do
      Graphics.update
      update
      break if $scene != self
      break if $game_temp_odd_flag   # <- the culprit
    end
  end
  def update
    $frames = ($frames || 0) + 1
    $game_temp_odd_flag = true if $frames == 3
  end
end
def mainFunctionDebug
  $scene = Scene_Map.new
  $scene.main
  $done = true
end
