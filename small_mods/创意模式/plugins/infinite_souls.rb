# encoding: utf-8
# 插件：无限魂
AdminMenu.register_toggle(proc {
  "Infinite Souls         [#{AdminMenu.infinite_souls ? 'ON ' : 'off'}]"
}, proc {
  AdminMenu.infinite_souls = !AdminMenu.infinite_souls
  AdminMenu.note("InfSouls: #{AdminMenu.infinite_souls}")
  AdminMenu.refresh_scene
})

AdminMenu.register_plugin("无限魂", :infinite_souls)
