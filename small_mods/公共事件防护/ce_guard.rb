# 防御补丁：公共事件缺失时不再崩溃，只记录并跳过
if defined?(Game_Interpreter)
  class Game_Interpreter
    unless method_defined?(:conapro_ce_guard)
      alias conapro_ce_guard setup_reserved_common_event
    end
    def setup_reserved_common_event
      begin
        id = $game_temp ? $game_temp.reserved_common_event : 0
        if id.to_i > 0 && ($data_common_events.nil? || $data_common_events[id].nil?)
          begin
            File.open("conapro_ce_guard.log", "a") do |f|
              f.puts "[#{Time.now}] 跳过缺失的公共事件 #{id}"
            end
          rescue
          end
          $game_temp.clear_common_event rescue nil
          return false
        end
      rescue
      end
      conapro_ce_guard
    end
  end
end
