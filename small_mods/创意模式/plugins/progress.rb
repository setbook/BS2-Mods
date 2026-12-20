# encoding: utf-8
# =============================================================================
# 创意模式插件：進行度（火把进度）设置
# =============================================================================
AdminMenu.register_action(proc {
  "[progress] Set 進行度 (torches) -- now #{AdminMenu.progress_value}"
}, proc {
  begin
    scene = SceneManager.scene
    if scene.respond_to?(:prompt_number)
      scene.prompt_number("進行度 0..10 (var #{AdminMenu.progress_var_id})", scene.current_pane,
        :initial => AdminMenu.progress_value, :min => 0, :max => 99, :digits => 2) { |v|
        AdminMenu.set_progress(v)
        AdminMenu.refresh_scene
      }
    end
  rescue Exception => e
    AdminMenu.note("Progress ERR: #{e.class}: #{e.message}")
  end
})

AdminMenu.register_action(proc { "[progress] +1 torch" }, proc {
  begin
    AdminMenu.set_progress(AdminMenu.progress_value + 1)
    AdminMenu.refresh_scene
  rescue Exception => e
    AdminMenu.note("Progress ERR: #{e.class}: #{e.message}")
  end
})

AdminMenu.register_action(proc { "[progress] -1 torch" }, proc {
  begin
    AdminMenu.set_progress(AdminMenu.progress_value - 1)
    AdminMenu.refresh_scene
  rescue Exception => e
    AdminMenu.note("Progress ERR: #{e.class}: #{e.message}")
  end
})
