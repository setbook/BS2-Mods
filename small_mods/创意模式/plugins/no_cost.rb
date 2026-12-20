# encoding: utf-8
# 插件：技能无冷却 / 无消耗
AdminMenu.register_toggle(proc {
  "No CD / No Cost        [#{AdminMenu.no_cost_cd ? 'ON ' : 'off'}]"
}, proc {
  AdminMenu.no_cost_cd = !AdminMenu.no_cost_cd
  AdminMenu.note("NoCostCD: #{AdminMenu.no_cost_cd}")
  AdminMenu.refresh_scene
})

AdminMenu.register_plugin("无CD无消耗", :no_cost_cd)
